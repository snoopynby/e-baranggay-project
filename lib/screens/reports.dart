import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pdf;
import 'package:printing/printing.dart';
import 'package:web/web.dart' as web;
import 'package:e_barangay/services/firebase_portal.dart';
import 'package:e_barangay/widgets/portal_widgets.dart';

class Reports extends StatelessWidget {
  const Reports({super.key});

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: () => openFilters(context),
    child: const Text('Request reports'),
  );

  Future<void> openFilters(BuildContext context) async {
    final filters = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const ReportFilters(),
    );
    if (filters == null || !context.mounted) return;
    await feedback(context, () async {
      final result = await call('report', filters);
      final counts = Map<String, dynamic>.from(result['counts'] as Map);
      if (!context.mounted) return;
      details(context, 'Document request summary', [
        for (final row in counts.entries)
          ListTile(
            title: Text(readable(row.key)),
            trailing: Text('${row.value}'),
          ),
        Wrap(
          children: [
            TextButton(
              onPressed: () {
                final reportRows = counts.entries.map(
                  (row) => '${row.key},${row.value}',
                );
                final csv = 'Status,Count\r\n${reportRows.join('\r\n')}';
                final anchor = web.HTMLAnchorElement()
                  ..href = Uri.dataFromString(
                    csv,
                    mimeType: 'text/csv',
                    encoding: utf8,
                  ).toString()
                  ..download = 'request-summary.csv';
                anchor.click();
              },
              child: const Text('Download CSV'),
            ),
            TextButton(
              onPressed: () => feedback(context, () async {
                final document = pdf.Document();
                document.addPage(
                  pdf.Page(
                    build: (_) => pdf.Column(
                      children: [
                        pdf.Text(
                          'Barangay 76-A Bucana - Document request summary',
                        ),
                        for (final row in counts.entries)
                          pdf.Text('${readable(row.key)}: ${row.value}'),
                      ],
                    ),
                  ),
                );
                await Printing.layoutPdf(onLayout: (_) => document.save());
              }),
              child: const Text('Print or save PDF'),
            ),
          ],
        ),
      ]);
    });
  }
}

class ReportFilters extends StatefulWidget {
  const ReportFilters({super.key});

  @override
  State<ReportFilters> createState() => _ReportFiltersState();
}

class _ReportFiltersState extends State<ReportFilters> {
  final from = TextEditingController();
  final through = TextEditingController();
  String? status;
  String? serviceId;

  @override
  void dispose() {
    from.dispose();
    through.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Report filters'),
    content: SizedBox(
      width: 400,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            input('From · YYYY-MM-DD (optional)', from),
            input('Through · YYYY-MM-DD (optional)', through),
            const Text(
              'Dates use Philippine time. Residency counts are current totals.',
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
            Records(
              query: db
                  .collection('documentServices')
                  .where('active', isEqualTo: true),
              builder: (snapshot) => DropdownButton<String>(
                value: snapshot.docs.any((doc) => doc.id == serviceId)
                    ? serviceId
                    : null,
                hint: const Text('All services'),
                isExpanded: true,
                items: [
                  const DropdownMenuItem<String>(
                    value: null,
                    child: Text('All services'),
                  ),
                  for (final doc in snapshot.docs)
                    DropdownMenuItem(
                      value: doc.id,
                      child: Text(doc['name'] as String),
                    ),
                ],
                onChanged: (value) => setState(() => serviceId = value),
              ),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, {
          'from': from.text.trim(),
          'through': through.text.trim(),
          'status': status,
          'serviceId': serviceId,
        }),
        child: const Text('Generate'),
      ),
    ],
  );
}
