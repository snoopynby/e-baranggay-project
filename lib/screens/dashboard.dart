import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:file_picker/file_picker.dart';
import 'package:e_barangay/services/firebase_portal.dart';
import 'package:e_barangay/widgets/portal_widgets.dart';
import 'package:e_barangay/widgets/operation_dialog.dart';
import 'package:e_barangay/screens/catalog.dart';
import 'package:e_barangay/screens/reports.dart';
import 'package:e_barangay/theme.dart';

class Dashboard extends ConsumerWidget {
  const Dashboard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(session)
      .when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => const Center(child: Text('Session unavailable.')),
        data: (user) {
          if (user == null) {
            return Center(
              child: FilledButton(
                onPressed: () => context.go('/login'),
                child: const Text('Sign in'),
              ),
            );
          }
          final personnelRole = ref.watch(authorization(user));
          return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: db.collection('users').doc(user.uid).snapshots(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(child: Text('Profile unavailable.'));
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final profile = snapshot.data!.data();

              if (profile == null) {
                return SizedBox(
                  height: MediaQuery.of(context).size.height * 0.6,
                  child: Center(
                    child: Operation(
                      label: 'Finish registration',
                      action: 'initialize',
                      fields: const ['name'],
                      confirmation:
                          'I consent to the barangay processing my information for residency verification and services.',
                      fixed: const {'consent': true},
                    ),
                  ),
                );
              }

              if (profile['active'] != true) {
                return const Center(child: Text('Account suspended.'));
              }

              if (profile['role'] != 'resident') {
                return personnelRole.when(
                  loading: () => const Center(child: CircularProgressIndicator()),
                  error: (_, __) => const Center(
                    child: Text('Could not verify access. Sign in again.'),
                  ),
                  data: (role) {
                    if (role != profile['role']) {
                      return Center(
                        child: TextButton(
                          onPressed: () => feedback(context, () async {
                            await user.getIdToken(true);
                            ref.invalidate(authorization(user));
                          }),
                          child: const Text(
                            'Personnel access requires a matching role. Refresh access',
                          ),
                        ),
                      );
                    }
                    return Workspace(uid: user.uid, profile: profile);
                  },
                );
              }

              return Workspace(uid: user.uid, profile: profile);
            },
          );
        },
      );
}

const staffTransitions = {
  'pending': ['under_review'],
  'under_review': ['approved', 'rejected', 'needs_correction'],
  'approved': ['processing'],
  'processing': ['ready_for_claiming'],
  'ready_for_claiming': ['completed'],
};

class Workspace extends StatefulWidget {
  const Workspace({super.key, required this.uid, required this.profile});
  final String uid;
  final Map<String, dynamic> profile;

  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  String page = 'Overview';

  Future<void> _uploadAvatar(BuildContext context) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png'],
        withData: true,
      );
      if (result == null) return;

      final file = result.files.single;
      if (file.bytes == null) {
        throw Exception('Could not read file data.');
      }

      if (file.size > 3 * 1024 * 1024) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Image must be smaller than 3MB'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }

      if (context.mounted) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (_) => const Center(child: CircularProgressIndicator()),
        );
      }

      final base64Str = base64Encode(file.bytes!);
      await call('uploadAvatar', {'base64': base64Str, 'filename': file.name});

      if (context.mounted) Navigator.of(context, rootNavigator: true).pop();

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Profile picture updated!'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tab = GoRouterState.of(context).uri.queryParameters['tab'];
    if (tab != null && tab != page) {
      setState(() {
        page = tab;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final uid = widget.uid;
    final role = profile['role'];
    final admin = role == 'admin';
    final approver = admin || role == 'approver';
    final staff = approver || role == 'staff';
    final resident = role == 'resident';

    final tabs = [
      'Overview',
      if (resident || staff) 'Requests',
      if (resident) ...['Inbox', 'Profile'],
      if (staff) ...['Verification', 'Appointments', 'Announcements'],
      if (admin) 'Administration',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. WELCOME MESSAGE (Sign out moved to top navigation bar)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Welcome back, ${profile['name']?.split(' ')[0] ?? 'User'}!',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: navy,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              'Here is what is happening with your account today.',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 16),
            ),
          ],
        ),
        const SizedBox(height: 32),

        // 2. PROFILE CARD & NAVIGATION
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: Colors.grey.shade300),
          ),
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              children: [
                Row(
                  children: [
                    Stack(
                      children: [
                        ClipOval(
                          child: Container(
                            width: 80,
                            height: 80,
                            color: primaryBlue.withValues(alpha: 0.1),
                            child: (profile['photoUrl'] != null &&
                                    profile['photoUrl'] is String)
                                ? Image.network(
                                    profile['photoUrl'],
                                    fit: BoxFit.cover,
                                    errorBuilder: (context, error, stackTrace) =>
                                        Center(
                                      child: Text(
                                        profile['name']?[0].toUpperCase() ?? 'U',
                                        style: const TextStyle(
                                          fontSize: 32,
                                          color: primaryBlue,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  )
                                : Center(
                                    child: Text(
                                      profile['name']?[0].toUpperCase() ?? 'U',
                                      style: const TextStyle(
                                        fontSize: 32,
                                        color: primaryBlue,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                        Positioned(
                          bottom: 0,
                          right: 0,
                          child: InkWell(
                            onTap: () => _uploadAvatar(context),
                            child: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: primaryBlue,
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 2),
                              ),
                              child: const Icon(
                                Icons.camera_alt,
                                size: 16,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            profile['name'] ?? 'User',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 22,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: role == 'resident'
                                  ? Colors.blue.shade50
                                  : Colors.purple.shade50,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              role.toUpperCase(),
                              style: TextStyle(
                                color: role == 'resident'
                                    ? Colors.blue.shade700
                                    : Colors.purple.shade700,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                const Divider(),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: tabs.map((tab) {
                    final isSelected = page == tab;
                    return InkWell(
                      onTap: () => setState(() => page = tab),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected ? primaryBlue : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: isSelected
                                ? primaryBlue
                                : Colors.grey.shade300,
                          ),
                        ),
                        child: Text(
                          tab,
                          style: TextStyle(
                            color: isSelected ? Colors.white : Colors.black87,
                            fontWeight: isSelected
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 32),

        // 3. DYNAMIC CONTENT AREA
        if (page == 'Overview') ...[
          if (resident) ...[
            const Text(
              'Request Summary',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: navy,
              ),
            ),
            const SizedBox(height: 16),
            RequestSummary(uid: uid),
            const SizedBox(height: 32),
          ],
          const PublicCatalog(services: false),
        ],

        if (page == 'Profile') ...[
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: Colors.grey.shade300),
            ),
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Account Details',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const Divider(),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.badge),
                    title: const Text('Full Name'),
                    subtitle: Text(profile['name'] ?? ''),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.email_outlined),
                    title: const Text('Email'),
                    subtitle: Text(profile['email'] ?? ''),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.phone_outlined),
                    title: const Text('Contact Number'),
                    subtitle: Text(
                      (profile['contactNumber']?.toString().isNotEmpty == true)
                          ? profile['contactNumber']
                          : 'Not set',
                    ),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.verified_user),
                    title: const Text('Residency Status'),
                    subtitle: Text(readable(profile['verification'])),
                  ),
                  const SizedBox(height: 16),
                  Operation(
                    label: 'Edit personal details',
                    action: 'profile',
                    fields: const ['name', 'contactNumber'],
                    initial: profile,
                  ),
                  if (['unsubmitted', 'rejected']
                      .contains(profile['verification'])) ...[
                    const SizedBox(height: 16),
                    const Operation(
                      label: 'Submit residency verification',
                      action: 'verify',
                      fields: ['address', 'idType'],
                      file: true,
                      requireFile: true,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],

        if (page == 'Requests') ...[
          if (resident && profile['verification'] != 'verified')
            Card(
              margin: const EdgeInsets.only(bottom: 24),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    const Icon(
                      Icons.verified_user_outlined,
                      size: 48,
                      color: primaryBlue,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Residency verification is required before requesting documents.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => feedback(context, () async {
                        await call('autoVerify', {
                          'address': 'Demo address, Barangay 76-A',
                          'idType': 'Demo ID',
                        });
                      }),
                      icon: const Icon(Icons.verified),
                      label: const Text('Auto-verify residency (demo)'),
                    ),
                  ],
                ),
              ),
            ),

          if (resident && profile['verification'] == 'verified') ...[
            const Text(
              'Available Services',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: navy,
              ),
            ),
            const SizedBox(height: 16),
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: db
                  .collection('documentServices')
                  .where('active', isEqualTo: true)
                  .snapshots(),
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final services = snapshot.data!.docs;
                if (services.isEmpty) {
                  return const Text('No services available at the moment.');
                }

                return Column(
                  children: services.map((doc) {
                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: Colors.grey.shade300),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: primaryBlue.withValues(alpha: 0.1),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.description,
                                color: primaryBlue,
                                size: 28,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    doc['name'],
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 18,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    doc['description'] ?? '',
                                    style: TextStyle(color: Colors.grey.shade700),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Fee: ₱${((doc['feeCentavos'] ?? 0) / 100).toStringAsFixed(2)}  •  Requirements: ${doc['requirements'] ?? 'None'}',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: Colors.grey.shade600,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 16),
                            Operation(
                              label: 'Request',
                              action: 'submit',
                              fields: const [
                                'purpose',
                                'copies',
                                'preferredClaimDate'
                              ],
                              serviceName: doc['name'] as String,
                              fixed: {'serviceId': doc.id},
                              file: true,
                              multipleFiles: true,
                              requireFile: doc.data()['requiresFile'] == true,
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
            const SizedBox(height: 40),
            const Divider(),
            const SizedBox(height: 24),
          ],

          Text(
            staff ? 'All Resident Requests' : 'My Request History',
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: navy,
            ),
          ),
          const SizedBox(height: 8),
          RequestDirectory(uid: uid, staff: staff, approver: approver),
        ],

        if (page == 'Inbox') ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Inbox',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: navy,
                ),
              ),
              FilledButton.icon(
                onPressed: () => feedback(context, () async {
                  await call('testNotification', {
                    'message': 'Test notification from e-Barangay demo',
                  });
                }),
                icon: const Icon(Icons.notifications_active_outlined),
                label: const Text('Send test notification'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Records(
            query: db
                .collection('notifications')
                .where('ownerId', isEqualTo: uid)
                .where('read', isEqualTo: false),
            builder: (snapshot) => Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${snapshot.size} unread notifications',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                TextButton(
                  onPressed: snapshot.size == 0
                      ? null
                      : () => feedback(context, () async {
                            await call('readAllNotifications');
                          }),
                  child: const Text('Mark all as read'),
                ),
              ],
            ),
          ),
          CollectionPanel(
            title: '',
            query: db.collection('notifications').where('ownerId', isEqualTo: uid),
            item: (doc) {
              if (doc.data()['dismissedAt'] != null) {
                return const SizedBox.shrink();
              }
              return Card(
                child: ListTile(
                  leading: Icon(
                    doc['read'] == true
                        ? Icons.mark_email_read
                        : Icons.mark_email_unread,
                    color: doc['read'] == true ? Colors.grey : primaryBlue,
                  ),
                  title: Text(doc['message']),
                  trailing: PopupMenuButton<String>(
                    onSelected: (action) => feedback(context, () async {
                      await call(action, {'id': doc.id});
                    }),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'readNotification',
                        child: Text('Mark as read'),
                      ),
                      PopupMenuItem(
                        value: 'dismissNotification',
                        child: Text('Dismiss'),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],

        if (staff && page == 'Verification')
          CollectionPanel(
            title: 'Pending Residency Verification',
            query: db
                .collection('verificationApplications')
                .where('status', isEqualTo: 'pending'),
            item: (doc) => Card(
              child: ListTile(
                title: Text(doc['name']),
                subtitle: Text(doc['address']),
                onTap: () => details(context, 'Review residency', [
                  fileButton(context, doc['fileId']),
                  if (approver)
                    for (final approve in [true, false])
                      Operation(
                        label: approve ? 'Approve' : 'Reject',
                        action: 'reviewVerification',
                        fields: const ['remarks'],
                        fixed: {'id': doc.id, 'approve': approve},
                      ),
                ]),
              ),
            ),
          ),

        if (staff && page == 'Announcements') ...[
          const Operation(
            label: 'Create announcement',
            action: 'announcement',
            fields: ['title', 'description', 'category', 'published'],
          ),
          CollectionPanel(
            title: 'Manage announcements',
            query: db.collection('announcements'),
            item: (doc) => Card(
              child: ListTile(
                title: Text(doc['title']),
                trailing: Operation(
                  label: 'Edit',
                  action: 'announcement',
                  fields: const [
                    'title',
                    'description',
                    'category',
                    'published'
                  ],
                  fixed: {'id': doc.id},
                  initial: doc.data(),
                ),
              ),
            ),
          ),
        ],

        if (!resident && page == 'Overview') const Reports(),
        if (admin && page == 'Administration') const Reports(),
      ],
    );
  }
}

class RequestSummary extends ConsumerWidget {
  const RequestSummary({super.key, this.uid});
  final String? uid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final collection = db.collection('documentRequests');
    final base =
        uid == null ? collection : collection.where('ownerId', isEqualTo: uid);

    return ref.watch(requestCounts(base)).when(
          loading: () => const LinearProgressIndicator(),
          error: (_, __) => TextButton(
            onPressed: () => ref.invalidate(requestCounts(base)),
            child: const Text('Retry request counts'),
          ),
          data: (counts) {
            final total = counts.values.fold<int>(0, (acc, item) => acc + item);

            return Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                _buildStatCard('Total', total, Icons.folder, primaryBlue),
                _buildStatCard(
                    'Pending', counts['pending'] ?? 0, Icons.hourglass_empty, Colors.orange),
                _buildStatCard(
                    'Processing', counts['processing'] ?? 0, Icons.sync, Colors.blue),
                _buildStatCard('Ready', counts['ready_for_claiming'] ?? 0,
                    Icons.inventory, Colors.green),
                _buildStatCard(
                    'Completed', counts['completed'] ?? 0, Icons.check_circle, Colors.teal),
                _buildStatCard(
                    'Rejected', counts['rejected'] ?? 0, Icons.cancel, Colors.red),
              ],
            );
          },
        );
  }

  Widget _buildStatCard(String title, int count, IconData icon, Color color) {
    return Container(
      width: 160,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, color: color, size: 24),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            title,
            style: TextStyle(
              color: Colors.grey.shade600,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

Widget fileButton(BuildContext context, String fileId) => TextButton.icon(
      icon: const Icon(Icons.download),
      onPressed: () => feedback(context, () async {
        final response = await call('download', {'id': fileId});
        if (!await launchUrl(
          Uri.parse(response['url'] as String),
          webOnlyWindowName: '_self',
        )) {
          throw StateError('Document could not open.');
        }
      }),
      label: const Text('Download supporting file'),
    );

void requestDetails(
  BuildContext context,
  QueryDocumentSnapshot<Map<String, dynamic>> doc,
  bool staff,
  bool approver,
) {
  final status = doc['status'] as String;
  final assetIds = doc.data()['attachmentIds'] as List<dynamic>? ??
      [if (doc.data()['fileId'] is String) doc['fileId']];

  details(context, doc['reference'], [
    ListTile(
      title: Text(doc['serviceName']),
      subtitle: Text(
        [
          doc['purpose'],
          if (doc.data()['copies'] != null) 'Copies: ${doc['copies']}',
          if (doc.data()['preferredClaimDate'] is String)
            'Preferred claim date: ${doc['preferredClaimDate']}',
          readable(status),
          doc.data()['remarks'],
        ].whereType<String>().join('\n'),
      ),
    ),
    for (final id in assetIds.whereType<String>()) fileButton(context, id),
    if (staff)
      Wrap(
        spacing: 8,
        children: [
          for (final next in staffTransitions[status] ?? <String>[])
            if (approver || !['approved', 'rejected'].contains(next))
              Operation(
                label: readable(next),
                action: 'transition',
                fields: const ['remarks'],
                fixed: {'id': doc.id, 'status': next},
                confirmation: next == 'completed'
                    ? 'I confirm this document was released.'
                    : null,
              ),
        ],
      ),
    if (!staff && status == 'pending')
      Operation(
        label: 'Cancel request',
        action: 'transition',
        fixed: {'id': doc.id, 'status': 'cancelled'},
        confirmation: 'Cancel this document request?',
      ),
    if (!staff && status == 'needs_correction')
      Operation(
        label: 'Correct and resubmit',
        action: 'transition',
        fixed: {'id': doc.id, 'status': 'pending'},
        fields: const ['purpose'],
        initial: doc.data(),
        file: true,
        multipleFiles: true,
      ),
    StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: db.collection('appointments').doc(doc.id).snapshots(),
      builder: (_, snapshot) {
        final appointment = snapshot.data?.data();
        if (appointment == null || appointment['status'] != 'booked') {
          return const SizedBox.shrink();
        }
        final time = (appointment['startsAt'] as Timestamp).toDate().toLocal();
        return ListTile(
          title: Text('Appointment · $time'),
          trailing: Operation(
            label: 'Cancel booking',
            action: 'appointment',
            fixed: {'id': doc.id},
          ),
        );
      },
    ),
    if (status == 'ready_for_claiming')
      CollectionPanel(
        title: 'Book or reschedule a claim appointment',
        query: db
            .collection('appointmentSlots')
            .where('available', isEqualTo: true),
        item: (slot) {
          final time = (slot['startsAt'] as Timestamp).toDate().toLocal();
          if (time.isBefore(DateTime.now())) return const SizedBox.shrink();
          return ListTile(
            title: Text('$time'),
            trailing: Operation(
              label: 'Book',
              action: 'appointment',
              fixed: {'id': doc.id, 'slotId': slot.id},
            ),
          );
        },
      ),
    CollectionPanel(
      title: 'Status history',
      query: doc.reference
          .collection('statusHistory')
          .orderBy('createdAt', descending: true),
      item: (entry) => ListTile(
        title: Text(readable(entry['to'])),
        subtitle: Text(
          '${(entry['createdAt'] as Timestamp?)?.toDate().toLocal() ?? ''} · ${entry['remarks']}',
        ),
      ),
    ),
  ]);
}

class RequestDirectory extends StatefulWidget {
  const RequestDirectory({
    super.key,
    required this.uid,
    required this.staff,
    required this.approver,
  });
  final String uid;
  final bool staff;
  final bool approver;

  @override
  State<RequestDirectory> createState() => _RequestDirectoryState();
}

class _RequestDirectoryState extends State<RequestDirectory> {
  String? status;
  String reference = '';

  @override
  Widget build(BuildContext context) {
    Query<Map<String, dynamic>> query = db.collection('documentRequests');
    if (!widget.staff) query = query.where('ownerId', isEqualTo: widget.uid);
    if (status != null) query = query.where('status', isEqualTo: status);
    if (reference.isNotEmpty) {
      final isReference = reference.toUpperCase().startsWith('B76-');
      query = query.where(
        isReference ? 'reference' : 'serviceName',
        isEqualTo: isReference ? reference.toUpperCase() : reference,
      );
    }
    if (status == null && reference.isEmpty) {
      query = query.orderBy('createdAt', descending: true);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 24),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          children: [
            SizedBox(
              width: 300,
              child: TextField(
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  labelText: 'Reference or exact document name',
                  hintText: 'Press Enter to search',
                ),
                onSubmitted: (value) =>
                    setState(() => reference = value.trim()),
              ),
            ),
            DropdownButton<String>(
              value: status,
              hint: const Text('All statuses'),
              items: [
                const DropdownMenuItem<String>(
                  value: null,
                  child: Text('All statuses'),
                ),
                for (final value in reportStatuses)
                  DropdownMenuItem(value: value, child: Text(readable(value))),
              ],
              onChanged: (value) => setState(() => status = value),
            ),
          ],
        ),
        CollectionPanel(
          key: ValueKey((widget.uid, widget.staff, status, reference)),
          title: 'Document requests',
          query: query,
          item: (doc) {
            final docStatus = doc['status'] as String? ?? 'pending';
            final color = statusColor(docStatus);

            return Card(
              child: ListTile(
                title: Text(doc['serviceName'] ?? 'Service'),
                subtitle: Row(
                  children: [
                    Text('${doc['reference'] ?? ''} · '),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        readable(docStatus),
                        style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
                onTap: () =>
                    requestDetails(context, doc, widget.staff, widget.approver),
              ),
            );
          },
        ),
      ],
    );
  }
}

class OperationsSummary extends ConsumerWidget {
  const OperationsSummary({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(verificationCounts).when(
          loading: () => const LinearProgressIndicator(),
          error: (_, __) => TextButton(
            onPressed: () => ref.invalidate(verificationCounts),
            child: const Text('Retry residency counts'),
          ),
          data: (counts) => Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final count in counts.entries)
                Chip(
                  label: Text('${count.key}: ${count.value}'),
                  backgroundColor: statusColor(count.key),
                ),
            ],
          ),
        );
  }
}

Color statusColor(String status) {
  switch (status) {
    case 'completed':
      return Colors.green;
    case 'rejected':
    case 'cancelled':
      return Colors.red;
    case 'pending':
    case 'under_review':
      return Colors.orange;
    case 'approved':
    case 'processing':
    case 'ready_for_claiming':
      return Colors.blue;
    default:
      return Colors.grey;
  }
}