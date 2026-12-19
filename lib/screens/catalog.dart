import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'; // Added for Riverpod
import 'package:go_router/go_router.dart';
import 'package:e_barangay/services/firebase_portal.dart';
import 'package:e_barangay/widgets/portal_widgets.dart';
import 'package:e_barangay/theme.dart';

// Changed to ConsumerWidget so we can check if the user is logged in
class Home extends ConsumerWidget {
  const Home({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionAsync = ref.watch(session);
    final isLoading = sessionAsync.isLoading;
    final isLoggedIn = sessionAsync.valueOrNull != null;

    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 60, horizontal: 24),
          decoration: BoxDecoration(
            color: primaryBlue,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              Image.asset(
                'assets/logos/barangay_logo.webp',
                height: 100,
                errorBuilder: (c, e, s) => const Icon(Icons.image, color: Colors.white, size: 100),
              ),
              const SizedBox(height: 24),
              const Text(
                'Barangay 76-A, Bucana',
                style: TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              const Text(
                'Request barangay documents online, track your requests, and stay updated with local announcements.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 18),
              ),
              const SizedBox(height: 32),
              Wrap(
                spacing: 16,
                runSpacing: 16,
                alignment: WrapAlignment.center,
                children: [
                  if (isLoading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: SizedBox(
                        height: 24,
                        width: 24,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                      ),
                    )
                  else if (isLoggedIn)
                    FilledButton.icon(
                      onPressed: () => context.go('/dashboard'),
                      icon: const Icon(Icons.dashboard),
                      label: const Text('Go to Dashboard'),
                      style: FilledButton.styleFrom(
                        backgroundColor: goldenYellow,
                        foregroundColor: navy,
                        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20),
                        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    )
                  else ...[
                    FilledButton(
                      onPressed: () => context.go('/register'),
                      style: FilledButton.styleFrom(
                        backgroundColor: goldenYellow,
                        foregroundColor: navy,
                        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20),
                        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      child: const Text('Register Now'),
                    ),
                    OutlinedButton(
                      onPressed: () => context.go('/login'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white),
                        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20),
                        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      child: const Text('Sign In'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 48),
        Row(
          children: [
            Expanded(
              child: Card(
                elevation: 0,
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: Colors.grey.shade300),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => context.go('/services'),
                  child: const Padding(
                    padding: EdgeInsets.all(32.0),
                    child: Column(
                      children: [
                        Icon(Icons.description, size: 48, color: primaryBlue),
                        SizedBox(height: 16),
                        Text('Request Documents', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                        SizedBox(height: 8),
                        Text('Easily request clearances and certificates from the comfort of your home.', textAlign: TextAlign.center),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 24),
            Expanded(
              child: Card(
                elevation: 0,
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: Colors.grey.shade300),
                ),
                child: const Padding(
                  padding: EdgeInsets.all(32.0),
                  child: Column(
                    children: [
                      Icon(Icons.location_on, size: 48, color: maroon),
                      SizedBox(height: 16),
                      Text('Visit the Office', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                      SizedBox(height: 8),
                      Text('Barangay 76-A, Bucana, Davao City. Open Monday to Friday.', textAlign: TextAlign.center),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// KEEP YOUR PUBLIC CATALOG EXACTLY AS IT WAS
class PublicCatalog extends ConsumerWidget {
  const PublicCatalog({super.key, required this.services});
  final bool services;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Check if user is logged in
    final isLoggedIn = ref.watch(session).valueOrNull != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 20),
        Text(
          services ? 'Document services' : 'Announcements',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        Records(
          query: db
              .collection(services ? 'documentServices' : 'announcements')
              .where(services ? 'active' : 'published', isEqualTo: true)
              .limit(30),
          builder: (snapshot) => snapshot.docs.isEmpty
              ? Text(
                  services
                      ? 'No services published yet.'
                      : 'No announcements published yet.',
                )
              : Column(
                  children: [
                    for (final doc in snapshot.docs)
                      Card(
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(color: Colors.grey.shade300),
                        ),
                        // MAKE THE CARD CLICKABLE
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () {
                            if (services) {
                              // Redirect to Dashboard -> Requests tab
                              if (isLoggedIn) {
                                context.go('/dashboard?tab=Requests');
                              } else {
                                context.go('/login');
                              }
                            }
                          },
                          child: ListTile(
                            leading: Icon(
                              services ? Icons.description : Icons.campaign,
                              color: maroon,
                              size: 32,
                            ),
                            title: Text(
                              '${doc.data()[services ? 'name' : 'title']}',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                            ),
                            subtitle: Text(
                              [
                                doc['description'],
                                if (services) 'Requirements: ${doc['requirements']}',
                                if (services) doc['instructions'],
                                if (services && doc['feeCentavos'] != null)
                                  'Fee: ₱${(doc['feeCentavos'] / 100).toStringAsFixed(2)}',
                                if (!services) doc['category'],
                                if (!services && doc.data()['publishedAt'] is Timestamp)
                                  MaterialLocalizations.of(context).formatMediumDate(
                                    (doc['publishedAt'] as Timestamp).toDate().toLocal(),
                                  ),
                              ].where((item) => item.toString().isNotEmpty).join('\n'),
                              style: TextStyle(color: Colors.grey.shade700, height: 1.5),
                            ),
                            trailing: services ? const Icon(Icons.arrow_forward_ios, size: 16) : null,
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}