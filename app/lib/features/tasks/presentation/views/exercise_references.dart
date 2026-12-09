import 'dart:convert';

import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/materials/data/services/material_file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';
import '../view_models/task_view_models.dart';

enum ExerciseReferenceSource { file, photo, camera }

class ExerciseReferences extends StatelessWidget {
  const ExerciseReferences({
    super.key,
    required this.files,
    required this.enabled,
    required this.choose,
    required this.open,
    required this.remove,
  });

  final List<MaterialFile> files;
  final bool enabled;
  final ValueChanged<ExerciseReferenceSource> choose;
  final ValueChanged<int> open, remove;

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final photoLibrary = MaterialFilePicker.hasPhotoLibrary;
    final canAdd = enabled && files.length < 6;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (files.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final (index, file) in files.indexed)
                InputChip(
                  avatar: Icon(_fileIcon(file.mime), size: 18),
                  label: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 156),
                    child: Text(file.name, overflow: TextOverflow.ellipsis),
                  ),
                  tooltip: file.name,
                  deleteButtonTooltipMessage: c.exerciseRemoveAttachment(
                    file.name,
                  ),
                  onPressed: enabled ? () => open(index) : null,
                  onDeleted: enabled ? () => remove(index) : null,
                ),
            ],
          ),
        Wrap(
          spacing: 8,
          children: [
            IconButton(
              tooltip: c.exerciseAttach,
              onPressed: canAdd
                  ? () => choose(ExerciseReferenceSource.file)
                  : null,
              icon: const Icon(Icons.attach_file),
            ),
            if (photoLibrary)
              IconButton(
                tooltip: c.dictationUploadImage,
                onPressed: canAdd
                    ? () => choose(ExerciseReferenceSource.photo)
                    : null,
                icon: const Icon(Icons.image_outlined),
              ),
            if (kIsWeb || photoLibrary)
              IconButton(
                tooltip: c.dictationTakePhoto,
                onPressed: canAdd
                    ? () => choose(ExerciseReferenceSource.camera)
                    : null,
                icon: const Icon(Icons.photo_camera_outlined),
              ),
          ],
        ),
      ],
    );
  }

  IconData _fileIcon(String mime) => switch (mime) {
    'application/pdf' => Icons.picture_as_pdf_outlined,
    'text/plain' => Icons.description_outlined,
    _ => Icons.image_outlined,
  };
}

class ExerciseAttachmentPreview extends StatefulWidget {
  const ExerciseAttachmentPreview({
    super.key,
    required this.file,
    required this.commands,
  });

  final MaterialFile file;
  final TaskCommands commands;

  @override
  State<ExerciseAttachmentPreview> createState() =>
      _ExerciseAttachmentPreviewState();
}

class _ExerciseAttachmentPreviewState extends State<ExerciseAttachmentPreview> {
  int _page = 1;
  ExercisePdfPreview? _pdf;
  bool _loading = false, _failed = false;

  @override
  void initState() {
    super.initState();
    if (widget.file.mime == 'application/pdf') _load(1);
  }

  Future<void> _load(int page) async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final preview = await widget.commands.previewPdf(page, widget.file.bytes);
      if (!mounted) return;
      setState(() {
        _pdf = preview;
        _page = page;
      });
    } on Object {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final file = widget.file;
    final pdf = _pdf;
    Widget photo(Uint8List bytes) => InteractiveViewer(
      maxScale: 5,
      child: Image.memory(
        bytes,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => Text(c.exerciseAttachmentInvalid),
      ),
    );
    return SheetPanel(
      title: Text(file.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      content: SizedBox(
        width: 620,
        height: MediaQuery.sizeOf(context).height * .56,
        child: switch (file.mime) {
          'application/pdf' => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_failed) Text(c.exerciseAttachmentInvalid),
              if (_loading && pdf == null)
                const Center(child: LoadingSkeleton.media()),
              if (pdf != null)
                Expanded(
                  child: KeyedSubtree(
                    key: ValueKey(_page),
                    child: photo(base64Decode(pdf.image)),
                  ),
                ),
            ],
          ),
          'text/plain' => SingleChildScrollView(
            child: SelectableText(
              utf8.decode(file.bytes, allowMalformed: true),
            ),
          ),
          _ => photo(file.bytes),
        },
      ),
      actions: [
        if (pdf != null) ...[
          IconButton(
            tooltip: c.exercisePreviousPage,
            onPressed: !_loading && _page > 1 ? () => _load(_page - 1) : null,
            icon: const Icon(Icons.chevron_left),
          ),
          ActionLabel('$_page / ${pdf.pages}', busy: _loading),
          IconButton(
            tooltip: c.exerciseNextPage,
            onPressed: !_loading && _page < pdf.pages
                ? () => _load(_page + 1)
                : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(MaterialLocalizations.of(context).closeButtonLabel),
        ),
      ],
    );
  }
}
