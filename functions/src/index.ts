import { initializeApp } from 'firebase-admin/app';
import { getFirestore, FieldValue, Timestamp, Query, Transaction, DocumentSnapshot } from 'firebase-admin/firestore';
import { getAuth } from 'firebase-admin/auth';
import { onCall, HttpsError, FunctionsErrorCode } from 'firebase-functions/v2/https';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import { defineSecret } from 'firebase-functions/params';
import { createHash, randomUUID } from 'node:crypto';
import { v2 as cloud } from 'cloudinary';
import { canMove } from './workflow';

initializeApp();
const db = getFirestore();

const secret = defineSecret('CLOUDINARY_URL');

function configureCloudinary() {
  const url = new URL(secret.value());
  cloud.config({
    cloud_name: url.hostname,
    api_key: decodeURIComponent(url.username),
    api_secret: decodeURIComponent(url.password),
    secure: true,
  });
}

const now = () => FieldValue.serverTimestamp();
const ref = (collection: string, id: string) => db.collection(collection).doc(id);

function requireThat(
  condition: unknown,
  message: string,
  code: FunctionsErrorCode = 'failed-precondition'
): asserts condition {
  if (!condition) throw new HttpsError(code, message);
}

function string(value: unknown, max = 500, optional = false) {
  requireThat(
    typeof value === 'string' && value.trim().length <= max && (optional || value.trim()),
    'Check the input fields.',
    'invalid-argument'
  );
  return value.trim();
}

function id(value: unknown) {
  requireThat(
    typeof value === 'string' && /^[a-zA-Z0-9_-]{1,128}$/.test(value),
    'Invalid record ID.',
    'invalid-argument'
  );
  return value;
}

function record(snapshot: DocumentSnapshot) {
  const data = snapshot.data();
  requireThat(data, 'Record unavailable.', 'not-found');
  return data;
}

function event(tx: Transaction, actor: string, action: string, target: string, actorRole = 'resident') {
  tx.create(db.collection('auditLogs').doc(), {
    actor,
    actorRole,
    action,
    target,
    createdAt: now(),
  });
}

function notify(tx: Transaction, ownerId: string, message: string, requestId: string | null = null) {
  tx.create(db.collection('notifications').doc(), {
    ownerId,
    requestId,
    message,
    read: false,
    createdAt: now(),
  });
}

async function attachment(tx: Transaction, uid: string, value: unknown, required = false) {
  if (!value && !required) return null;
  const file = ref('fileAssets', id(value));
  const data = record(await tx.get(file));
  requireThat(
    data.ownerId === uid &&
      data.linked === false &&
      data.deleting !== true &&
      (data.uploadStatus === undefined || data.uploadStatus === 'ready'),
    'Attachment unavailable.'
  );
  return file;
}

async function attachments(
  tx: Transaction,
  uid: string,
  values: unknown,
  previousValue: unknown,
  required: boolean
) {
  const keys = values ?? (previousValue ? [previousValue] : []);
  requireThat(
    Array.isArray(keys) && keys.length <= 5 && new Set(keys).size === keys.length,
    'Choose up to five different supporting files.',
    'invalid-argument'
  );
  requireThat(!required || keys.length > 0, 'Attach the required supporting files.');
  return Promise.all(
    keys.map(async (key) => {
      const file = await attachment(tx, uid, key, true);
      requireThat(file, 'Attachment unavailable.');
      return file;
    })
  );
}

export const portal = onCall(
  { secrets: [secret], enforceAppCheck: process.env.ENFORCE_APP_CHECK === 'true' },
  async ({ auth, data: d }) => {
    requireThat(auth, 'Sign in first.', 'unauthenticated');
    requireThat(d && typeof d.action === 'string', 'Invalid operation.', 'invalid-argument');
    const uid = auth.uid;
    const userRef = ref('users', uid);

    // --- AVATAR UPLOAD (works even before profile exists) ---
    if (d.action === 'uploadAvatar') {
      try {
        const encoded = string(d.base64, 4200000);
        requireThat(/^[A-Za-z0-9+/]+={0,2}$/.test(encoded), 'Invalid file encoding.');
        const bytes = Buffer.from(encoded, 'base64');
        requireThat(bytes.length <= 3 * 1024 * 1024, 'File must be 3 MB or smaller.');
        const hex = bytes.subarray(0, 8).toString('hex');
        const format = hex.startsWith('ffd8ff') ? 'jpg' : hex === '89504e470d0a1a0a' ? 'png' : null;
        requireThat(format, 'Select a JPG or PNG.');

        configureCloudinary();
        const publicId = 'e-barangay-avatars/' + uid;
        const mime = 'image/' + (format === 'jpg' ? 'jpeg' : format);

        const asset = await cloud.uploader.upload('data:' + mime + ';base64,' + encoded, {
          type: 'upload',
          resource_type: 'image',
          public_id: publicId,
          overwrite: true,
          invalidate: true,
          allowed_formats: [format],
        });

        await userRef.set({ photoUrl: asset.secure_url, updatedAt: now() }, { merge: true });
        return { url: asset.secure_url };
      } catch (error: any) {
        console.error('Cloudinary Avatar Upload Error:', error);
        throw new HttpsError('internal', 'Avatar upload failed: ' + error.message);
      }
    }

    // --- INITIALIZE PROFILE ---
    if (d.action === 'initialize') {
      try {
        await db.runTransaction(async (tx) => {
          if ((await tx.get(userRef)).exists) return;
          requireThat(d.consent === true, 'Privacy consent is required.');
          tx.create(userRef, {
            name: string(d.name, 120),
            email: auth.token.email ?? '',
            role: 'resident',
            active: true,
            verification: 'unsubmitted',
            consentAt: now(),
            privacyPolicyVersion: '1',
            createdAt: now(),
            updatedAt: now(),
          });
        });
        return { ok: true };
      } catch (e: any) {
        console.error('INITIALIZE ERROR:', e);
        throw new HttpsError('internal', 'Database error: ' + e.message);
      }
    }

    const profile = record(await userRef.get());
    requireThat(profile.active, 'Account suspended.', 'permission-denied');

    const admin = profile.role === 'admin' && auth.token.role === 'admin';
    const approver = admin || (profile.role === 'approver' && auth.token.role === 'approver');
    const staff = approver || (profile.role === 'staff' && auth.token.role === 'staff');

    function permit(value: unknown) {
      requireThat(value, 'Permission denied.', 'permission-denied');
    }

    // --- NOTIFICATIONS MARK ALL READ ---
    if (d.action === 'readAllNotifications') {
      const unread = await db
        .collection('notifications')
        .where('ownerId', '==', uid)
        .where('read', '==', false)
        .select()
        .get();
      const writer = db.bulkWriter();
      const writes = unread.docs.map((doc) => writer.update(doc.ref, { read: true, readAt: now() }));
      await Promise.all([writer.close(), ...writes]);
      return { ok: true };
    }

    // --- TEST NOTIFICATION ---
    if (d.action === 'testNotification') {
      await db.collection('notifications').add({
        ownerId: uid,
        requestId: null,
        message: string(d.message ?? 'Test notification from e-Barangay demo', 200, true),
        read: false,
        createdAt: now(),
      });
      return { ok: true };
    }

    // --- REPORTS ---
    if (d.action === 'report') {
      permit(staff || (profile.role === 'official' && auth.token.role === 'official'));
      function dateBoundary(value: unknown) {
        if (!value) return null;
        requireThat(typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value), 'Use YYYY-MM-DD.');
        const date = new Date(value + 'T00:00:00+08:00');
        requireThat(
          Number.isFinite(date.getTime()) &&
            new Date(date.getTime() + 28800000).toISOString().slice(0, 10) === value,
          'Invalid date.'
        );
        return date;
      }
      const from = dateBoundary(d.from);
      const through = dateBoundary(d.through);
      requireThat(!from || !through || from <= through, 'Start date must precede the end date.');
      let requests: Query = db.collection('documentRequests');
      if (d.serviceId) requests = requests.where('serviceId', '==', id(d.serviceId));
      if (from) requests = requests.where('createdAt', '>=', Timestamp.fromDate(from));
      if (through)
        requests = requests.where(
          'createdAt',
          '<',
          Timestamp.fromMillis(through.getTime() + 86400000)
        );
      const statuses = [
        'pending',
        'under_review',
        'needs_correction',
        'approved',
        'processing',
        'ready_for_claiming',
        'completed',
        'rejected',
        'cancelled',
      ];
      requireThat(!d.status || statuses.includes(d.status), 'Unknown status.');
      const selected = d.status ? [d.status] : statuses;
      const totals: [string, Query][] = selected.map((status) => [
        status,
        requests.where('status', '==', status),
      ]);
      const users = db.collection('users');
      totals.push(['registered_residents', users.where('role', '==', 'resident')]);
      for (const status of ['pending', 'verified', 'rejected', 'suspended']) {
        totals.push([
          'residency_' + status,
          users.where('role', '==', 'resident').where('verification', '==', status),
        ]);
      }
      const counts = await Promise.all(
        totals.map(async ([key, query]) => [key, (await query.count().get()).data().count])
      );
      await db.collection('auditLogs').add({
        actor: uid,
        actorRole: profile.role,
        action: 'report',
        target: 'documentRequests',
        createdAt: now(),
      });
      return { counts: Object.fromEntries(counts) };
    }

    // --- ACCOUNT MANAGEMENT ---
    if (d.action === 'account') {
      permit(admin && uid !== d.id && ['resident', 'staff', 'approver', 'official'].includes(d.role));
      const target = ref('users', id(d.id));
      requireThat(typeof d.active === 'boolean', 'Choose an account state.');
      await db.runTransaction(async (tx) => {
        permit(record(await tx.get(target)).role !== 'admin');
        tx.update(target, { role: d.role, active: d.active, updatedAt: now() });
        event(tx, uid, 'account', target.id, 'admin');
      });
      const user = await getAuth().getUser(target.id);
      const claims = { ...user.customClaims };
      if (d.role === 'resident') delete claims.role;
      else claims.role = d.role;
      await getAuth().setCustomUserClaims(target.id, claims);
      return { ok: true };
    }

    // --- FILE UPLOAD / DOWNLOAD / DELETE ---
    if (['upload', 'download', 'deleteUpload'].includes(d.action)) {
      if (d.action === 'deleteUpload') {
        const fileRef = ref('fileAssets', id(d.id));
        const asset = await db.runTransaction(async (tx) => {
          const data = (await tx.get(fileRef)).data();
          if (!data) return null;
          permit(data.ownerId === uid && data.linked === false);
          tx.update(fileRef, { deleting: true });
          return data;
        });
        if (asset) {
          configureCloudinary();
          await cloud.uploader.destroy(asset.publicId, {
            type: 'authenticated',
            invalidate: true,
          });
          await fileRef.delete();
        }
        return { ok: true };
      }

      if (d.action === 'download') {
        const file = record(await ref('fileAssets', id(d.id)).get());
        permit(
          !file.deleting &&
            file.uploadStatus !== 'uploading' &&
            (file.ownerId === uid || (staff && file.linked))
        );
        configureCloudinary();
        const link = cloud.utils.private_download_url(file.publicId, file.format, {
          resource_type: 'image',
          type: 'authenticated',
          expires_at: Math.floor(Date.now() / 1000) + 90,
        });
        return { url: link };
      }

      const encoded = string(d.base64, 4200000);
      requireThat(/^[A-Za-z0-9+/]+={0,2}$/.test(encoded), 'Invalid file encoding.');
      const bytes = Buffer.from(encoded, 'base64');
      requireThat(bytes.length <= 3 * 1024 * 1024, 'File must be 3 MB or smaller.');
      const hex = bytes.subarray(0, 8).toString('hex');
      const format = hex.startsWith('ffd8ff')
        ? 'jpg'
        : hex === '89504e470d0a1a0a'
        ? 'png'
        : hex.startsWith('255044462d')
        ? 'pdf'
        : null;
      requireThat(format, 'Select a JPG, PNG or PDF.');
      const fileId = randomUUID();
      const publicId = 'e-barangay/' + fileId;
      const fileRef = ref('fileAssets', fileId);
      const filename = string(d.filename ?? 'attachment.' + format, 180);
      configureCloudinary();
      await fileRef.create({
        ownerId: uid,
        publicId,
        format,
        originalFileName: filename,
        linked: false,
        uploadStatus: 'uploading',
        expiresAt: Timestamp.fromMillis(Date.now() + 86400000),
        createdAt: now(),
      });
      try {
        const mime =
          format === 'pdf' ? 'application/pdf' : 'image/' + (format === 'jpg' ? 'jpeg' : format);
        const asset = await cloud.uploader.upload('data:' + mime + ';base64,' + encoded, {
          type: 'authenticated',
          resource_type: 'image',
          public_id: publicId,
          allowed_formats: [format],
          overwrite: false,
        });
        requireThat(
          asset.public_id === publicId &&
            asset.type === 'authenticated' &&
            asset.format === format &&
            asset.bytes <= 3 * 1024 * 1024,
          'Unexpected file metadata.'
        );
        await fileRef.update({
          cloudinaryAssetId: asset.asset_id,
          mimeType: mime,
          sizeBytes: asset.bytes,
          resourceType: asset.resource_type,
          deliveryType: asset.type,
          uploadStatus: 'ready',
        });
      } catch (error) {
        await fileRef.update({ expiresAt: Timestamp.now() }).catch(() => undefined);
        throw new HttpsError('unavailable', 'Upload could not be completed.');
      }
      return { id: fileId };
    }

    // --- AUTO VERIFY RESIDENCY ---
    if (d.action === 'autoVerify') {
      await db.runTransaction(async (tx) => {
        const current = record(await tx.get(userRef));
        permit(current.role === 'resident');
        if (current.verification === 'verified') return;

        const application = ref('verificationApplications', uid);
        const previous = (await tx.get(application)).data();

        tx.set(
          application,
          {
            ownerId: uid,
            name: current.name,
            address: string(d.address ?? previous?.address ?? 'Auto-verified address', 240, true),
            idType: string(d.idType ?? previous?.idType ?? 'Auto', 80, true),
            fileId: previous?.fileId ?? null,
            status: 'verified',
            remarks: 'Auto-verified for project demo',
            reviewedAt: now(),
            reviewerId: 'auto',
            createdAt: previous?.createdAt ?? now(),
          },
          { merge: true }
        );

        tx.update(userRef, { verification: 'verified', updatedAt: now() });
      });
      return { ok: true };
    }

    // --- ALL OTHER TRANSACTIONAL ACTIONS ---
    return db.runTransaction(async (tx) => {
      const current = record(await tx.get(userRef));
      permit(current.active && profile.role === current.role);

      switch (d.action) {
        case 'profile':
          tx.update(userRef, {
            name: string(d.name, 120),
            contactNumber: string(d.contactNumber ?? '', 32, true),
            updatedAt: now(),
          });
          break;

        case 'verify': {
          permit(current.role === 'resident');
          if (current.verification === 'verified') return { ok: true };

          const application = ref('verificationApplications', uid);
          const previous = (await tx.get(application)).data();
          const file = await attachment(tx, uid, d.fileId, true);
          requireThat(file, 'Attach an identification document.');

          if (previous?.fileId && previous.fileId !== file.id) {
            tx.update(ref('fileAssets', id(previous.fileId)), {
              linked: false,
              expiresAt: Timestamp.fromMillis(Date.now() + 86400000),
            });
          }

          tx.update(file, { linked: true, expiresAt: FieldValue.delete() });
          tx.set(application, {
            ownerId: uid,
            name: current.name,
            address: string(d.address),
            idType: string(d.idType, 80),
            fileId: file.id,
            status: 'verified',
            remarks: 'Auto-verified for project demo',
            reviewedAt: now(),
            reviewerId: 'auto',
            createdAt: previous?.createdAt ?? now(),
          });

          tx.update(userRef, { verification: 'verified', updatedAt: now() });
          break;
        }

        case 'reviewVerification': {
          permit(approver);
          const application = ref('verificationApplications', id(d.id));
          const item = record(await tx.get(application));
          requireThat(item.status === 'pending', 'Already reviewed.');
          requireThat(
            typeof d.approve === 'boolean',
            'Choose a verification decision.',
            'invalid-argument'
          );
          const status = d.approve ? 'verified' : 'rejected';
          const remarks = string(d.remarks ?? '', 500, status === 'verified');
          tx.update(application, { status, remarks, reviewedAt: now(), reviewerId: uid });
          tx.update(ref('users', item.ownerId), { verification: status });
          notify(tx, item.ownerId, 'Residency verification: ' + status + '. ' + remarks);
          break;
        }

        case 'service': {
          permit(admin);
          const service = ref('documentServices', d.id ? id(d.id) : randomUUID());
          const fee = d.feeCentavos;
          requireThat(fee === null || (Number.isSafeInteger(fee) && fee >= 0), 'Invalid fee.');
          tx.set(service, {
            name: string(d.name, 120),
            description: string(d.description, 2000),
            requirements: string(d.requirements ?? '', 2000, true),
            feeCentavos: fee,
            active: d.active === true,
            requiresFile: d.requiresFile === true,
            instructions: string(d.instructions ?? '', 1000, true),
            updatedAt: now(),
          });
          event(tx, uid, d.action, service.id, current.role);
          return { id: service.id, ok: true };
        }

        case 'archiveAnnouncement': {
          permit(staff);
          const post = ref('announcements', id(d.id));
          record(await tx.get(post));
          tx.update(post, { published: false, archivedAt: now(), updatedAt: now() });
          break;
        }

        case 'announcement': {
          permit(staff);
          const post = ref('announcements', d.id ? id(d.id) : randomUUID());
          tx.set(post, {
            title: string(d.title, 120),
            description: string(d.description, 3000),
            category: string(d.category, 80),
            published: d.published === true,
            publishedAt: d.published === true ? now() : null,
            updatedAt: now(),
          });
          event(tx, uid, d.action, post.id, current.role);
          return { id: post.id, ok: true };
        }

        case 'submitConcern': {
          permit(current.role === 'resident');
          const key = id(d.id);
          const concernId = createHash('sha256')
            .update(uid + ':concern:' + key)
            .digest('hex')
            .slice(0, 32);
          const concern = ref('concerns', concernId);
          if ((await tx.get(concern)).exists) return { id: concernId };
          const category = string(d.category, 80);
          requireThat(
            ['Sanitation', 'Roads and lighting', 'Public facilities', 'Other'].includes(category),
            'Select a concern category.',
            'invalid-argument'
          );
          const location = string(d.location ?? '', 240, true);
          const description = string(d.description, 1500);
          const file = await attachment(tx, uid, d.fileId);
          if (file) {
            requireThat(
              ['jpg', 'png'].includes(record(await tx.get(file)).format),
              'Concern attachments must be JPG or PNG.',
              'invalid-argument'
            );
            tx.update(file, { linked: true, expiresAt: FieldValue.delete() });
          }
          tx.create(concern, {
            ownerId: uid,
            residentName: current.name,
            reference: 'C76-' + concernId.slice(0, 16).toUpperCase(),
            category,
            location,
            description,
            fileId: file?.id ?? null,
            status: 'pending',
            remarks: '',
            createdAt: now(),
            updatedAt: now(),
          });
          tx.create(concern.collection('history').doc(), {
            status: 'pending',
            remarks: '',
            createdAt: now(),
          });
          event(tx, uid, d.action, concernId, current.role);
          return { id: concernId };
        }

        case 'reviewConcern': {
          permit(staff);
          const concern = ref('concerns', id(d.id));
          const item = record(await tx.get(concern));
          const allowed: Record<string, string[]> = {
            pending: ['under_review'],
            under_review: ['resolved', 'closed'],
          };
          requireThat(
            allowed[item.status]?.includes(d.status),
            'This status change is unavailable.'
          );
          const remarks = string(d.remarks, 500);
          tx.update(concern, { status: d.status, remarks, updatedAt: now() });
          tx.create(concern.collection('history').doc(), {
            status: d.status,
            remarks,
            createdAt: now(),
          });
          notify(
            tx,
            item.ownerId,
            'Concern ' + item.reference + ': ' + d.status.replaceAll('_', ' ')
          );
          break;
        }

        case 'submit': {
          permit(current.role === 'resident' && current.verification === 'verified');
          const requestKey = id(d.id);
          const requestId = createHash('sha256')
            .update(uid + ':' + requestKey)
            .digest('hex')
            .slice(0, 32);
          const request = ref('documentRequests', requestId);
          const existing = await tx.get(request);
          if (existing.exists) {
            permit(record(existing).ownerId === uid);
            return { id: request.id };
          }
          const service = record(await tx.get(ref('documentServices', id(d.serviceId))));
          requireThat(service.active, 'This service is unavailable.');
          const files = await attachments(
            tx,
            uid,
            d.attachmentIds,
            d.fileId,
            service.requiresFile
          );
          const purpose = string(d.purpose, 1000);
          const copies = d.copies ?? 1;
          requireThat(
            Number.isInteger(copies) && copies >= 1 && copies <= 20,
            'Enter 1–20 copies.',
            'invalid-argument'
          );
          const preferredClaimDate =
            d.preferredClaimDate == null ? null : string(d.preferredClaimDate, 10);
          if (preferredClaimDate !== null) {
            const date = new Date(preferredClaimDate + 'T00:00:00Z');
            const today = new Date(Date.now() + 8 * 60 * 60 * 1000).toISOString().slice(0, 10);
            requireThat(
              /^\d{4}-\d{2}-\d{2}$/.test(preferredClaimDate) &&
                !Number.isNaN(date.getTime()) &&
                date.toISOString().slice(0, 10) === preferredClaimDate &&
                preferredClaimDate >= today,
              'Enter a valid preferred claim date today or later.',
              'invalid-argument'
            );
          }
          for (const file of files)
            tx.update(file, { linked: true, expiresAt: FieldValue.delete() });
          tx.create(request, {
            ownerId: uid,
            residentName: current.name,
            serviceId: d.serviceId,
            serviceName: service.name,
            requirementsSnapshot: service.requirements,
            feeCentavosSnapshot: service.feeCentavos,
            requiresFile: service.requiresFile,
            purpose,
            copies,
            preferredClaimDate,
            attachmentIds: files.map((file) => file.id),
            fileId: files[0]?.id ?? null,
            reference: 'B76-' + request.id.slice(0, 16).toUpperCase(),
            status: 'pending',
            createdAt: now(),
            updatedAt: now(),
          });
          tx.create(request.collection('statusHistory').doc(), {
            from: null,
            to: 'pending',
            actor: uid,
            remarks: '',
            createdAt: now(),
          });
          event(tx, uid, d.action, request.id, current.role);
          return { id: request.id };
        }

        case 'transition': {
          const request = ref('documentRequests', id(d.id));
          const item = record(await tx.get(request));
          permit(staff || item.ownerId === uid);
          if (['approved', 'rejected'].includes(d.status)) permit(approver);
          requireThat(canMove(item.status, d.status, staff), 'This status change is unavailable.');
          const remarks = string(
            d.remarks ?? '',
            500,
            !['rejected', 'needs_correction', 'ready_for_claiming'].includes(d.status)
          );

          const changes: Record<string, any> = {
            status: d.status,
            updatedAt: now(),
            remarks,
          };

          if (d.status === 'completed') changes.completedAt = now();

          if (!staff && d.status === 'pending') {
            permit(current.verification === 'verified');
            const previousIds = item.attachmentIds ?? (item.fileId ? [item.fileId] : []);
            const files = await attachments(
              tx,
              uid,
              d.attachmentIds,
              d.fileId,
              item.requiresFile && previousIds.length === 0
            );
            changes.purpose = string(d.purpose, 1000);
            if (files.length > 0) {
              for (const previousId of previousIds) {
                tx.update(ref('fileAssets', id(previousId)), {
                  linked: false,
                  expiresAt: Timestamp.fromMillis(Date.now() + 86400000),
                });
              }
              changes.attachmentIds = files.map((file) => file.id);
              changes.fileId = files[0].id;
              for (const file of files)
                tx.update(file, { linked: true, expiresAt: FieldValue.delete() });
            }
          }

          tx.update(request, changes);
          tx.create(request.collection('statusHistory').doc(), {
            from: item.status,
            to: d.status,
            actor: uid,
            remarks,
            createdAt: now(),
          });
          notify(tx, item.ownerId, item.reference + ' · ' + d.status + ' · ' + remarks, request.id);
          break;
        }

        case 'slot': {
          permit(staff);
          const time = new Date(string(d.startsAt, 60));
          requireThat(
            Number.isFinite(time.getTime()) && time.getTime() > Date.now(),
            'Select a future date.'
          );
          const startsAt = Timestamp.fromDate(time);
          const slot = ref('appointmentSlots', 's' + time.getTime());
          tx.create(slot, { startsAt, available: true });
          break;
        }

        case 'appointment': {
          const request = ref('documentRequests', id(d.id));
          const item = record(await tx.get(request));
          permit(staff || item.ownerId === uid);
          const booking = ref('appointments', request.id);
          const prior = await tx.get(booking);
          const oldSlot =
            prior.exists && record(prior).slotId
              ? ref('appointmentSlots', record(prior).slotId)
              : null;
          const newSlot = d.slotId ? ref('appointmentSlots', id(d.slotId)) : null;
          const previous = oldSlot ? record(await tx.get(oldSlot)) : null;
          const selected = newSlot ? record(await tx.get(newSlot)) : null;

          if (newSlot) {
            requireThat(
              item.status === 'ready_for_claiming' &&
                selected &&
                selected.available &&
                selected.startsAt.toMillis() > Date.now(),
              'This appointment slot is unavailable.'
            );
          } else {
            requireThat(previous, 'No booking to cancel.');
          }

          if (!newSlot)
            requireThat(
              previous && previous.startsAt.toMillis() > Date.now(),
              'Only future bookings can be cancelled.'
            );

          if (oldSlot) tx.update(oldSlot, { available: true });
          if (newSlot) tx.update(newSlot, { available: false });

          tx.set(booking, {
            ownerId: item.ownerId,
            requestId: request.id,
            slotId: newSlot?.id ?? null,
            startsAt: selected?.startsAt ?? null,
            status: newSlot ? 'booked' : 'cancelled',
            updatedAt: now(),
          });
          notify(tx, item.ownerId, 'Appointment ' + (newSlot ? 'booked' : 'cancelled'), request.id);
          break;
        }

        case 'readNotification':
        case 'dismissNotification': {
          const notification = ref('notifications', id(d.id));
          permit(record(await tx.get(notification)).ownerId === uid);
          tx.update(notification, {
            read: true,
            readAt: now(),
            ...(d.action === 'dismissNotification' ? { dismissedAt: now() } : {}),
          });
          return { ok: true };
        }

        default:
          throw new HttpsError('invalid-argument', 'Unknown action.');
      }

      event(tx, uid, d.action, d.id ?? uid, current.role);
      return { ok: true };
    });
  }
);

export const expireUploads = onSchedule(
  { schedule: 'every 24 hours', secrets: [secret] },
  async () => {
    configureCloudinary();
    const expired = await db
      .collection('fileAssets')
      .where('expiresAt', '<=', Timestamp.now())
      .limit(200)
      .get();
    for (const candidate of expired.docs) {
      const asset = await db.runTransaction(async (tx) => {
        const current = (await tx.get(candidate.ref)).data();
        if (!current || current.linked) return null;
        tx.update(candidate.ref, { deleting: true });
        return current;
      });
      if (!asset) continue;
      try {
        await cloud.uploader.destroy(asset.publicId, {
          type: 'authenticated',
          invalidate: true,
        });
        await candidate.ref.delete();
      } catch {
        continue;
      }
    }
  }
);