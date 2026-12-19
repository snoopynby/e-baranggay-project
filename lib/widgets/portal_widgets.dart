import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:e_barangay/services/firebase_portal.dart';

class Records extends ConsumerWidget {
  const Records({super.key, required this.query, required this.builder});
  final Query<Map<String, dynamic>> query;
  final Widget Function(QuerySnapshot<Map<String, dynamic>>) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(rows(query))
      .when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Column(
          children: [
            Text(
              error is FirebaseException
                  ? 'Could not load records (${error.code}).'
                  : 'Could not load records.',
            ),
            TextButton(
              onPressed: () => ref.invalidate(rows(query)),
              child: const Text('Retry'),
            ),
          ],
        ),
        data: builder,
      );
}

Widget input(
  String label,
  TextEditingController controller, {
  bool obscure = false,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 12),
  child: TextField(
    controller: controller,
    obscureText: obscure,
    decoration: InputDecoration(labelText: label),
  ),
);

Future<void> feedback(
  BuildContext context,
  Future<void> Function() operation,
) async {
  try {
    await operation();
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Done')));
    }
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(errorText(error))));
    }
  }
}

String readable(Object? status) => status.toString().replaceAll('_', ' ');

void details(BuildContext context, String title, List<Widget> children) {
  showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(child: Column(children: children)),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

class CollectionPanel extends StatefulWidget {
  const CollectionPanel({
    super.key,
    required this.title,
    required this.query,
    required this.item,
  });
  final String title;
  final Query<Map<String, dynamic>> query;
  final Widget Function(QueryDocumentSnapshot<Map<String, dynamic>>) item;
  @override
  State<CollectionPanel> createState() => _CollectionPanelState();
}

class _CollectionPanelState extends State<CollectionPanel> {
  final cursors = <DocumentSnapshot<Map<String, dynamic>>>[];

  @override
  Widget build(BuildContext context) {
    final query = cursors.isEmpty
        ? widget.query
        : widget.query.startAfterDocument(cursors.last);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 18),
        Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
        Records(
          query: query.limit(20),
          builder: (snapshot) => Column(
            children: [
              if (snapshot.docs.isEmpty)
                const ListTile(title: Text('No records on this page.')),
              for (final doc in snapshot.docs) widget.item(doc),
              Wrap(
                children: [
                  if (cursors.isNotEmpty)
                    TextButton(
                      onPressed: () => setState(() => cursors.removeLast()),
                      child: const Text('Previous'),
                    ),
                  if (snapshot.docs.length == 20)
                    TextButton(
                      onPressed: () =>
                          setState(() => cursors.add(snapshot.docs.last)),
                      child: const Text('Next'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
