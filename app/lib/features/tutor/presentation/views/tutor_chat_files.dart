import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/materials/data/models/material_contract.dart';
import 'package:ai_tutor/features/tutor/data/models/tutor_contract.dart';

IconData tutorFileIcon(String mime) => mime.startsWith('image/')
    ? Icons.image_outlined
    : Icons.description_outlined;

class TutorFileTile extends StatelessWidget {
  const TutorFileTile({
    super.key,
    required this.name,
    required this.mime,
    this.bytes,
    this.status,
    this.onOpen,
    this.onRemove,
  });

  final String name, mime;
  final Uint8List? bytes;
  final String? status;
  final VoidCallback? onOpen, onRemove;

  @override
  Widget build(BuildContext context) => Material(
    color: context.color.surfaceContainerHigh,
    borderRadius: BorderRadius.circular(8),
    child: Row(
      children: [
        Expanded(
          child: ListTile(
            onTap: onOpen,
            visualDensity: VisualDensity.compact,
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            horizontalTitleGap: 8,
            minTileHeight: 52,
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: bytes == null
                  ? IconTile(tutorFileIcon(mime), size: 34)
                  : Image.memory(
                      bytes!,
                      width: 34,
                      height: 34,
                      fit: BoxFit.cover,
                      cacheWidth: 100,
                      excludeFromSemantics: true,
                      errorBuilder: (_, _, _) => Icon(tutorFileIcon(mime)),
                    ),
            ),
            title: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.type.labelLarge,
              semanticsLabel: mime.startsWith('image/')
                  ? '$name, ${context.copy.tutorChatPendingDraft}'
                  : '$name, ${context.copy.tutorChatPendingFile}',
            ),
            subtitle: status == null
                ? null
                : Text(status!, style: context.type.bodySmall),
          ),
        ),
        if (onRemove != null)
          IconButton(
            tooltip: context.copy.tutorChatRemove,
            onPressed: onRemove,
            icon: const Icon(Icons.close, size: 18),
          ),
      ],
    ),
  );
}

class TutorSavedFile extends StatefulWidget {
  const TutorSavedFile({super.key, required this.file, required this.load});
  final TutorAttachment file;
  final Future<Uint8List> Function(int) load;

  @override
  State<TutorSavedFile> createState() => _TutorSavedFileState();
}

class _TutorSavedFileState extends State<TutorSavedFile> {
  late final _image =
      widget.file.mime.startsWith('image/') && widget.file.pages > 0
      ? widget.load(1)
      : null;

  @override
  Widget build(BuildContext context) {
    final file = widget.file;
    return FutureBuilder(
      future: _image,
      builder: (_, preview) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          if (preview.data case final bytes?)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(7),
                child: Image.memory(
                  bytes,
                  height: 110,
                  fit: BoxFit.contain,
                  excludeFromSemantics: true,
                ),
              ),
            ),
          TutorFileTile(
            name: file.name,
            mime: file.mime,
            onOpen: file.pages < 1
                ? null
                : () => showTutorFile(
                    context,
                    name: file.name,
                    pages: file.pages,
                    image: preview.data,
                    load: widget.load,
                  ),
          ),
        ],
      ),
    );
  }
}

void showTutorFile(
  BuildContext context, {
  required String name,
  required int pages,
  Uint8List? image,
  Future<Uint8List> Function(int)? load,
}) => showWorkspaceDialog<void>(
  context: context,
  expanded: true,
  builder: (_) =>
      _TutorFilePreview(name: name, pages: pages, image: image, load: load),
);

class _TutorFilePreview extends StatefulWidget {
  const _TutorFilePreview({
    required this.name,
    required this.pages,
    this.image,
    this.load,
  });
  final String name;
  final int pages;
  final Uint8List? image;
  final Future<Uint8List> Function(int)? load;

  @override
  State<_TutorFilePreview> createState() => _TutorFilePreviewState();
}

class _TutorFilePreviewState extends State<_TutorFilePreview> {
  int _page = 1;
  late Future<Uint8List>? _preview = widget.load?.call(1);

  void _shift(int offset) => setState(() {
    _page += offset;
    _preview = widget.load?.call(_page);
  });

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    Widget image(Uint8List bytes) => InteractiveViewer(
      key: ValueKey(_page),
      maxScale: 5,
      child: Center(
        child: Image.memory(
          bytes,
          fit: BoxFit.contain,
          semanticLabel: widget.name,
          errorBuilder: (_, _, _) => Text(c.tutorChatFileFailed),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          CloseSheetTitle(widget.name),
          Expanded(
            child: widget.image != null
                ? image(widget.image!)
                : FutureBuilder(
                    future: _preview,
                    builder: (_, value) {
                      if (value.connectionState == ConnectionState.waiting) {
                        return const Center(child: LoadingSkeleton.media());
                      }
                      if (!value.hasData) {
                        return Center(child: Text(c.tutorChatFileFailed));
                      }
                      return image(value.data!);
                    },
                  ),
          ),
          if (widget.pages > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: c.tutorChatPreviousPage,
                  onPressed: _page > 1 ? () => _shift(-1) : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Text('$_page / ${widget.pages}'),
                IconButton(
                  tooltip: c.tutorChatNextPage,
                  onPressed: _page < widget.pages ? () => _shift(1) : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class TutorQuestionPicker extends StatefulWidget {
  const TutorQuestionPicker({
    super.key,
    required this.review,
    required this.note,
    required this.load,
    required this.confirm,
  });
  final SchoolReview review;
  final String note;
  final Future<Uint8List> Function(int) load;
  final void Function(int page, String question) confirm;

  @override
  State<TutorQuestionPicker> createState() => _TutorQuestionPickerState();
}

class _TutorQuestionPickerState extends State<TutorQuestionPicker> {
  late int _index = widget.review.material.confirmed == null
      ? 0
      : widget.review.pages
            .indexWhere((page) => page.text.isNotEmpty)
            .clamp(0, widget.review.pages.length - 1);
  late final _question = TextEditingController(text: _initialText());
  SchoolPage get _page => widget.review.pages[_index];

  String _initialText() {
    final text = String.fromCharCodes(_page.text.runes.take(1200));
    if (widget.note.isEmpty || widget.review.material.confirmed != null) {
      return text;
    }
    return [widget.note, if (text.isNotEmpty) text].join('\n');
  }

  void _shift(int offset) {
    setState(() => _index += offset);
    _question.text = _initialText();
  }

  @override
  void dispose() {
    _question.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    return SheetPanel(
      title: CloseSheetTitle(c.tutorChatOpenQuestion),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: c.tutorChatPreviousPage,
                onPressed: _index > 0 ? () => _shift(-1) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: TextButton.icon(
                  onPressed: () => showTutorFile(
                    context,
                    name: widget.review.material.name,
                    pages: 1,
                    load: (_) => widget.load(_page.number),
                  ),
                  icon: const Icon(Icons.visibility_outlined),
                  label: Text(c.srcPage(_page.number)),
                ),
              ),
              IconButton(
                tooltip: c.tutorChatNextPage,
                onPressed: _index < widget.review.pages.length - 1
                    ? () => _shift(1)
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          TextField(
            controller: _question,
            minLines: 2,
            maxLines: 5,
            maxLength: 1200,
            decoration: InputDecoration(labelText: c.exerciseQuestionText),
          ),
        ],
      ),
      actions: [
        ValueListenableBuilder(
          valueListenable: _question,
          builder: (_, value, _) => FilledButton(
            onPressed:
                value.text.trim().isEmpty ||
                    value.text.trim().runes.length > 1200
                ? null
                : () {
                    widget.confirm(_page.number, value.text.trim());
                    Navigator.pop(context);
                  },
            child: Text(c.tutorChatUseQuestion),
          ),
        ),
      ],
    );
  }
}
