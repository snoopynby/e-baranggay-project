const { test } = require('node:test');
const assert = require('node:assert/strict');
const { initializeApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore } = require('firebase-admin/firestore');

const projectId = 'demo-e-barangay';
const firestoreHost = process.env.FIRESTORE_EMULATOR_HOST;
const authHost = process.env.FIREBASE_AUTH_EMULATOR_HOST;
if (!firestoreHost || !authHost) throw new Error('Start the Firebase emulators before running these tests.');
const testApp = initializeApp({ projectId }, 'test');
process.env.GCLOUD_PROJECT = projectId;
const db = getFirestore(testApp);
const auth = getAuth(testApp);

async function account(label, role, verification, claim = role) {
  const email = `${label}-${Date.now()}@example.test`;
  const password = 'Synthetic-Emulator-Password';
  const user = await auth.createUser({ email, password, emailVerified: true });
  await db.collection('users').doc(user.uid).set({
    name: label, role, verification, active: true,
  });
  if (claim !== 'resident') await auth.setCustomUserClaims(user.uid, { role: claim });
  const response = await fetch(`http://${authHost}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password, returnSecureToken: true }),
  });
  const body = await response.json();
  assert.equal(response.status, 200);
  return { uid: user.uid, token: body.idToken };
}

async function call(actor, action, fields = {}) {
  if (process.env.CALLABLE_HANDLER_ONLY === 'true') {
    const { portal } = require('../lib/index.js');
    const token = await auth.verifyIdToken(actor.token);
    try {
      const result = await portal.run({ auth: { uid: actor.uid, token }, data: { action, ...fields } });
      return { status: 200, body: { result } };
    } catch (error) {
      return { status: error.httpErrorCode?.status ?? 500, body: { error: error.message } };
    }
  }
  const response = await fetch(`http://127.0.0.1:5001/${projectId}/us-central1/portal`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${actor.token}` },
    body: JSON.stringify({ data: { action, ...fields } }),
  });
  return { status: response.status, body: await response.json() };
}

function direct(actor, path, method = 'GET', fields = undefined) {
  return fetch(`http://${firestoreHost}/v1/projects/${projectId}/databases/(default)/documents/${path}`, {
    method,
    headers: { Authorization: `Bearer ${actor.token}`, 'Content-Type': 'application/json' },
    body: fields && JSON.stringify({ fields }),
  });
}

test('Firestore rules enforce ownership and matching staff claims', async () => {
  const [resident, other, staff, claimless] = await Promise.all([
    account('rules-resident', 'resident', 'verified'),
    account('rules-other', 'resident', 'pending'),
    account('rules-staff', 'staff', 'verified'),
    account('rules-claimless', 'staff', 'verified', 'resident'),
  ]);
  const record = await db.collection('documentRequests').add({ownerId: resident.uid});
  const path = 'documentRequests/' + record.id;
  assert.equal((await direct(resident, path)).status, 200);
  assert.equal((await direct(staff, path)).status, 200);
  assert.equal((await direct(other, path)).status, 403);
  assert.equal((await direct(claimless, path)).status, 403);
  assert.equal((await direct(resident, 'users/' + resident.uid, 'PATCH', {
    role: { stringValue: 'admin' },
  })).status, 403);
});

test('verified request submission deduplicates and rules enforce ownership and roles', {
  skip: process.env.RULES_ONLY === 'true',
}, async () => {
  const [resident, other, staff, claimless] = await Promise.all([
    account('resident', 'resident', 'verified'),
    account('other', 'resident', 'pending'),
    account('staff', 'staff', 'verified'),
    account('claimless', 'staff', 'verified', 'resident'),
  ]);
  const service = await db.collection('documentServices').add({
    name: 'Synthetic clearance', active: true, requiresFile: false,
    requirements: '', feeCentavos: null,
  });
  const fields = { id: 'test-key', serviceId: service.id, purpose: 'Synthetic workflow test' };
  assert.equal((await call(other, 'submit', fields)).status, 403);
  const first = await call(resident, 'submit', fields);
  assert.equal(first.status, 200, JSON.stringify(first.body));
  assert.deepEqual((await call(resident, 'submit', fields)).body, first.body);
  const id = first.body.result.id;
  const requestPath = 'documentRequests/' + id;
  assert.equal((await direct(resident, requestPath)).status, 200);
  assert.equal((await direct(other, requestPath)).status, 403);
  assert.equal((await direct(claimless, requestPath)).status, 403);
  assert.equal((await direct(resident, 'users/' + resident.uid, 'PATCH', {
    role: { stringValue: 'admin' },
  })).status, 403);
  assert.equal((await call(resident, 'transition', { id, status: 'approved' })).status, 403);
  assert.equal((await call(staff, 'transition', { id, status: 'under_review' })).status, 200);
  assert.equal((await call(staff, 'transition', { id, status: 'approved' })).status, 403);
  const history = await db.collection(requestPath + '/statusHistory').get();
  assert.equal(history.size, 2);
});

test('residency review requires an approver and rejection remarks, then opens submission on approval', {
  skip: process.env.RULES_ONLY === 'true',
}, async () => {
  const [resident, staff, other] = await Promise.all([
    account('application', 'resident', 'unsubmitted'),
    account('reviewer', 'approver', 'verified'),
    account('outsider', 'resident', 'verified'),
  ]);
  const asset = await db.collection('fileAssets').add({
    ownerId: resident.uid, linked: false, publicId: 'synthetic', format: 'png', uploadStatus: 'ready',
  });
  const application = await call(resident, 'verify', {
    address: 'Synthetic Zone', idType: 'Synthetic test ID', fileId: asset.id,
  });
  assert.equal(application.status, 200, JSON.stringify(application.body));
  assert.equal((await call(other, 'download', { id: asset.id })).status, 403);
  assert.equal((await call(resident, 'deleteUpload', { id: asset.id })).status, 403);
  assert.equal((await call(other, 'reviewVerification', { id: resident.uid, approve: true })).status, 403);
  assert.equal((await call(staff, 'reviewVerification', { id: resident.uid, approve: false })).status, 400);
  assert.equal((await call(staff, 'reviewVerification', { id: resident.uid, approve: true })).status, 200);
  assert.equal((await db.collection('users').doc(resident.uid).get()).get('verification'), 'verified');
});

test('required attachments bind atomically, and reports use permitted filters', {
  skip: process.env.RULES_ONLY === 'true',
}, async () => {
  const [resident, staff, outsider] = await Promise.all([
    account('attachments-owner', 'resident', 'verified'),
    account('report-staff', 'staff', 'verified'),
    account('wrong-owner', 'resident', 'verified'),
  ]);
  const service = await db.collection('documentServices').add({
    name: 'Synthetic residency', active: true, requiresFile: true,
    requirements: 'Two synthetic files', feeCentavos: null,
  });
  const upload = ownerId => db.collection('fileAssets').add({
    ownerId, linked: false, uploadStatus: 'ready',
  });
  const [first, second, foreign] = await Promise.all([
    upload(resident.uid), upload(resident.uid), upload(outsider.uid),
  ]);
  const base = { id: 'file-request', serviceId: service.id, purpose: 'Synthetic purpose' };
  assert.equal((await call(resident, 'submit', base)).status, 400);
  assert.equal((await call(resident, 'submit', { ...base, attachmentIds: [first.id, foreign.id] })).status, 400);
  assert.equal((await first.get()).get('linked'), false);
  assert.equal((await call(resident, 'submit', { ...base, copies: 0,
    attachmentIds: [first.id, second.id] })).status, 400);
  assert.equal((await call(resident, 'submit', { ...base, preferredClaimDate: '2099-02-30',
    attachmentIds: [first.id, second.id] })).status, 400);
  const result = await call(resident, 'submit', { ...base, copies: 2,
    preferredClaimDate: '2099-03-01', attachmentIds: [first.id, second.id] });
  assert.equal(result.status, 200, JSON.stringify(result.body));
  assert.deepEqual((await db.collection('documentRequests').doc(result.body.result.id).get()).get('attachmentIds'),
    [first.id, second.id]);
  const request = (await db.collection('documentRequests').doc(result.body.result.id).get()).data();
  assert.equal(request.copies, 2);
  assert.equal(request.preferredClaimDate, '2099-03-01');
  assert.equal((await second.get()).get('linked'), true);
  assert.equal((await call(outsider, 'report')).status, 403);
  const report = await call(staff, 'report', {
    serviceId: service.id, status: 'pending', from: '2000-01-01', through: '2099-12-31',
  });
  assert.equal(report.status, 200, JSON.stringify(report.body));
  assert.equal(report.body.result.counts.pending, 1);
});

test('residents can report concerns and staff can respond without exposing records', {
  skip: process.env.RULES_ONLY === 'true',
}, async () => {
  const [resident, outsider, staff] = await Promise.all([
    account('concern-owner', 'resident', 'pending'),
    account('concern-outsider', 'resident', 'verified'),
    account('concern-staff', 'staff', 'verified'),
  ]);
  const input = { id: 'concern-retry-key', category: 'Sanitation', location: 'Demo street',
    description: 'Synthetic report for testing.' };
  const submission = await call(resident, 'submitConcern', input);
  assert.equal(submission.status, 200, JSON.stringify(submission.body));
  assert.deepEqual((await call(resident, 'submitConcern', input)).body, submission.body);
  const id = submission.body.result.id;
  assert.equal((await direct(resident, 'concerns/' + id)).status, 200);
  assert.equal((await direct(outsider, 'concerns/' + id)).status, 403);
  assert.equal((await call(resident, 'reviewConcern', { id, status: 'under_review', remarks: 'Test' })).status, 403);
  assert.equal((await call(staff, 'reviewConcern', { id, status: 'resolved', remarks: 'Too early' })).status, 400);
  assert.equal((await call(staff, 'reviewConcern', { id, status: 'under_review', remarks: 'Received' })).status, 200);
  assert.equal((await call(staff, 'reviewConcern', { id, status: 'resolved', remarks: 'Synthetic resolution' })).status, 200);
  const concern = db.collection('concerns').doc(id);
  assert.equal((await concern.get()).get('status'), 'resolved');
  assert.equal((await concern.collection('history').get()).size, 3);
  const inbox = db.collection('notifications').where('ownerId', '==', resident.uid);
  assert.equal((await inbox.get()).size, 2);
  assert.equal((await call(outsider, 'readAllNotifications')).status, 200);
  assert.equal((await inbox.where('read', '==', false).get()).size, 2);
  assert.equal((await call(resident, 'readAllNotifications')).status, 200);
  assert.equal((await inbox.where('read', '==', false).get()).size, 0);
});
