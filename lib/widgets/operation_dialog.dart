import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:uuid/uuid.dart';
import 'package:e_barangay/services/firebase_portal.dart';
import 'package:e_barangay/widgets/portal_widgets.dart';

class Operation extends StatelessWidget {
  const Operation({
    super.key,
    required this.label,
    required this.action,
    this.fields = const [],
    this.fixed = const {},
    this.file = false,
    this.confirmation,
    this.initial = const {},
    this.requireFile = false,
    this.multipleFiles = false,
    this.serviceName,
  });
  final String label;
  final String action;
  final List<String> fields;
  final Map<String, dynamic> fixed;
  final Map<String, dynamic> initial;
  final bool file;
  final bool requireFile;
  final bool multipleFiles;
  final String? serviceName;
  final String? confirmation;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: () => showDialog<void>(
      context: context,
      builder: (_) => OperationDialog(operation: this),
    ),
    child: Text(label),
  );
}

class OperationDialog extends StatefulWidget {
  const OperationDialog({super.key, required this.operation});
  final Operation operation;
  @override
  State<OperationDialog> createState() => _OperationDialogState();
}

class _OperationDialogState extends State<OperationDialog> {
  final controllers = <String, TextEditingController>{};
  late final Map<String, dynamic> payload;
  late final Map<String, bool> toggles;
  List<PlatformFile> selected = [];
  final fileIds = <String>[];
  String? message;
  bool busy = false;
  bool confirmed = false;
  bool reviewing = false;

  bool get isRequest => widget.operation.action == 'submit';

  void review() {
    final purpose = controllers['purpose']!.text.trim();
    final copies = int.tryParse(controllers['copies']!.text.trim());
    final date = controllers['preferredClaimDate']!.text.trim();
    final parsed = DateTime.tryParse(date);
    final today = DateUtils.dateOnly(DateTime.now());
    String? error;
    if (purpose.isEmpty || purpose.length > 1000) {
      error = 'Enter a purpose up to 1,000 characters.';
    } else if (copies == null || copies < 1 || copies > 20) {
      error = 'Enter 1–20 copies.';
    } else if (parsed == null ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
        parsed.toIso8601String().substring(0, 10) != date ||
        parsed.isBefore(today)) {
      error = 'Enter a preferred claim date today or later (YYYY-MM-DD).';
    } else if (widget.operation.requireFile && selected.isEmpty) {
      error = 'Attach a supporting file.';
    }
    setState(() {
      message = error;
      reviewing = error == null;
    });
  }

  @override
  void initState() {
    super.initState();
    final operation = widget.operation;
    payload = {...operation.fixed};
    if (['submit', 'submitConcern'].contains(operation.action)) {
      payload['id'] = const Uuid().v4();
    }
    toggles = {
      for (final key in operation.fields)
        if (booleanFields.contains(key)) key: operation.initial[key] == true,
    };
    for (final key in operation.fields.where(
      (key) => !booleanFields.contains(key),
    )) {
      controllers[key] = TextEditingController(
        text: operation.initial[key]?.toString() ?? '',
      );
    }
  }

  static const booleanFields = {'active', 'published', 'requiresFile'};

  @override
  void dispose() {
    for (final controller in controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> pick() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: widget.operation.multipleFiles,
        withData: true,
        type: FileType.custom,
        allowedExtensions: [
          'jpg',
          'jpeg',
          'png',
          if (widget.operation.action != 'submitConcern') 'pdf',
        ],
      );
      if (result == null || !mounted) return;
      if (result.files.length > 5 ||
          result.files.any(
            (file) => file.size > 3 * 1024 * 1024 || file.bytes == null,
          )) {
        throw StateError(
          'Choose up to five JPG, PNG, or PDF files of 3 MiB each.',
        );
      }
      setState(() {
        selected = result.files;
        message = null;
      });
    } catch (error) {
      if (mounted) setState(() => message = errorText(error));
    }
  }

  Future<void> save() async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final data = {
        ...payload,
        ...toggles,
        for (final item in controllers.entries)
          item.key: item.value.text.trim(),
      };
      if (isRequest) data['copies'] = int.parse(data['copies'] as String);
      if (data.containsKey('feeCentavos')) {
        final text = data['feeCentavos'] as String;
        data['feeCentavos'] = text.isEmpty ? null : int.parse(text);
      }
      if (widget.operation.requireFile && selected.isEmpty) {
        throw StateError('Attach a supporting file.');
      }
      for (var index = fileIds.length; index < selected.length; index++) {
        final file = selected[index];
        setState(
          () => message =
              'Uploading ${index + 1} of ${selected.length} · ${file.name}',
        );
        final result = await call('upload', {
          'base64': base64Encode(file.bytes!),
          'filename': file.name,
        });
        fileIds.add(result['id'] as String);
      }
      if (widget.operation.multipleFiles) {
        data['attachmentIds'] = fileIds;
      } else if (fileIds.isNotEmpty) {
        data['fileId'] = fileIds.single;
      }
      await call(widget.operation.action, data);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          busy = false;
          message = errorText(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: Text(reviewing ? 'Review request' : widget.operation.label),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 430,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isRequest && widget.operation.serviceName != null)
                Text(widget.operation.serviceName!),
              for (final item in controllers.entries)
                if (reviewing)
                  ListTile(
                    title: Text(fieldLabel(item.key)),
                    subtitle: Text(item.value.text.trim()),
                  )
                else
                  input(fieldLabel(item.key), item.value),
              for (final item in toggles.entries)
                CheckboxListTile(
                  title: Text(fieldLabel(item.key)),
                  value: item.value,
                  onChanged: busy
                      ? null
                      : (value) =>
                            setState(() => toggles[item.key] = value ?? false),
                ),
              if (widget.operation.file && !reviewing)
                OutlinedButton(
                  onPressed: busy || fileIds.isNotEmpty ? null : pick,
                  child: Text(
                    widget.operation.action == 'submitConcern'
                        ? 'Attach JPG or PNG'
                        : 'Attach JPG, PNG or PDF',
                  ),
                ),
              for (final file in selected) Text(file.name),
              if (widget.operation.confirmation != null)
                CheckboxListTile(
                  title: Text(widget.operation.confirmation!),
                  value: confirmed,
                  onChanged: busy
                      ? null
                      : (value) => setState(() => confirmed = value ?? false),
                ),
              if (message != null) Text(message!),
              if (busy) const LinearProgressIndicator(),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy
              ? null
              : () async {
                  if (fileIds.isEmpty) {
                    Navigator.pop(context);
                    return;
                  }
                  setState(() => busy = true);
                  try {
                    await Future.wait(
                      fileIds.map((id) => call('deleteUpload', {'id': id})),
                    );
                    if (context.mounted) Navigator.pop(context);
                  } catch (error) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text(errorText(error))));
                      Navigator.pop(context);
                    }
                  }
                },
          child: const Text('Close'),
        ),
        if (reviewing)
          TextButton(
            onPressed: busy
                ? null
                : () => setState(() {
                    reviewing = false;
                    message = null;
                  }),
            child: const Text('Back to edit'),
          ),
        FilledButton(
          onPressed:
              busy || (widget.operation.confirmation != null && !confirmed)
              ? null
              : isRequest && !reviewing
              ? review
              : save,
          child: Text(
            isRequest
                ? (reviewing ? 'Submit request' : 'Review request')
                : 'Confirm',
          ),
        ),
      ],
    ),
  );

  String fieldLabel(String key) => switch (key) {
    'feeCentavos' => 'Approved fee in centavos (leave blank if unset)',
    'requiresFile' => 'Require a supporting file',
    'copies' => 'Number of copies',
    'preferredClaimDate' => 'Preferred claim date (YYYY-MM-DD)',
    'startsAt' => 'Slot date and time (e.g. 2027-01-20T10:00:00+08:00)',
    _ => key[0].toUpperCase() + key.substring(1),
  };
}
