import 'package:flutter/material.dart';
import 'package:e_barangay/services/firebase_portal.dart';
import 'package:e_barangay/widgets/portal_widgets.dart';
import 'package:e_barangay/widgets/operation_dialog.dart';

class Concerns extends StatelessWidget {
  const Concerns({
    super.key,
    required this.uid,
    required this.staff,
    required this.openFile,
  });

  final String uid;
  final bool staff;
  final Widget Function(BuildContext, String) openFile;
  static const categories = [
    'Sanitation',
    'Roads and lighting',
    'Public facilities',
    'Other',
  ];

  @override
  Widget build(BuildContext context) {
    final concerns = db.collection('concerns');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!staff) ...[
          const Text(
            'For emergencies, use the appropriate emergency response channel. Share only the information needed to describe the concern.',
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final category in categories)
                Operation(
                  label: category,
                  action: 'submitConcern',
                  fields: const ['location', 'description'],
                  file: true,
                  fixed: {'category': category},
                  confirmation: 'Submit this concern to barangay staff?',
                ),
            ],
          ),
        ],
        CollectionPanel(
          title: staff ? 'Concern queue' : 'My concerns',
          query: staff ? concerns : concerns.where('ownerId', isEqualTo: uid),
          item: (doc) {
            final item = doc.data();
            final status = item['status'];
            return Card(
              child: ListTile(
                title: Text('${item['category']} · ${readable(status)}'),
                subtitle: Text('${item['reference']}'),
                onTap: () => details(context, '${item['reference']}', [
                  ListTile(
                    title: Text('${item['description']}'),
                    subtitle: Text(
                      [
                            if (staff) item['residentName'],
                            item['location'],
                            item['remarks'],
                          ]
                          .whereType<String>()
                          .where((value) => value.isNotEmpty)
                          .join('\n'),
                    ),
                  ),
                  if (item['fileId'] case final String id)
                    openFile(context, id),
                  if (staff)
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final next in switch (status) {
                          'pending' => ['under_review'],
                          'under_review' => ['resolved', 'closed'],
                          _ => <String>[],
                        })
                          Operation(
                            label: readable(next),
                            action: 'reviewConcern',
                            fields: const ['remarks'],
                            fixed: {'id': doc.id, 'status': next},
                          ),
                      ],
                    ),
                  CollectionPanel(
                    title: 'Status history',
                    query: doc.reference
                        .collection('history')
                        .orderBy('createdAt', descending: true),
                    item: (entry) => ListTile(
                      title: Text(readable(entry['status'])),
                      subtitle: Text(entry['remarks']),
                    ),
                  ),
                ]),
              ),
            );
          },
        ),
      ],
    );
  }
}

class ConcernCount extends StatelessWidget {
  const ConcernCount({super.key});

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: db.collection('concerns').count().get(),
    builder: (context, result) => Chip(
      label: Text(
        result.hasError
            ? 'Concern count unavailable'
            : 'Concerns: ${result.data?.count ?? "…"}',
      ),
    ),
  );
}
