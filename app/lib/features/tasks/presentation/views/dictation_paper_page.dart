import 'dart:typed_data';

import 'package:ai_tutor/core/navigation/workspace_actions.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/core/ui/save_download.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/services/dictation_paper.dart';
import 'custom_number_chip.dart';

class DictationPaperPage extends StatefulWidget {
  const DictationPaperPage({super.key, required this.words});

  final List<String> words;

  @override
  State<DictationPaperPage> createState() => _DictationPaperPageState();
}

class _DictationPaperPageState extends State<DictationPaperPage> {
  static const _formats = {
    'A4': PdfPageFormat.a4,
    'A5': PdfPageFormat.a5,
    'A3': PdfPageFormat.a3,
    'Letter': PdfPageFormat.letter,
  };
  static const _columnChoices = [6, 7, 8, 9];
  final _columnText = TextEditingController();
  final _columnFocus = FocusNode();
  String _format = 'A4';
  DictationGrid _grid = DictationGrid.square;
  int _columns = 8;
  int _gray = 2;
  int _index = 0;
  bool _custom = false;
  bool _exporting = false;
  bool _exportFailed = false;
  late DictationPaper _paper;
  Future<Uint8List>? _preview;

  bool get _columnsValid {
    final value = int.tryParse(_columnText.text);
    return !_custom || (value != null && value >= 4 && value <= 20);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _layout(reset: false);
  }

  @override
  void dispose() {
    _columnText.dispose();
    _columnFocus.dispose();
    super.dispose();
  }

  void _layout({bool reset = true}) {
    _gray = _gray.clamp(0, _columns - 1);
    _paper = DictationPaper(
      title: context.copy.dictationPaper,
      words: widget.words,
      columns: _columns,
      grayCount: _gray,
      format: _formats[_format]!,
      grid: _grid,
    );
    _page(
      reset
          ? 0
          : _index.clamp(0, (_paper.pageCount - 1).clamp(0, _paper.pageCount)),
    );
  }

  void _page(int index) {
    _index = index;
    _preview = _paper.pageCount == 0 ? null : _paper.renderPage(index);
  }

  Future<void> _export(BuildContext buttonContext) async {
    final box = buttonContext.findRenderObject();
    final origin = box is RenderBox
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
    final paper = _paper;
    setState(() {
      _exporting = true;
      _exportFailed = false;
    });
    try {
      final bytes = await paper.export();
      if (!mounted) return;
      const name = 'dictation-paper.pdf';
      const mime = 'application/pdf';
      if (canSaveDownload) {
        await saveDownload(name, bytes, mime);
      } else {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile.fromData(bytes, mimeType: mime)],
            fileNameOverrides: [name],
            sharePositionOrigin: origin,
          ),
        );
      }
    } on Object {
      if (mounted) setState(() => _exportFailed = true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _maximize(Uint8List data) {
    final c = context.copy;
    showWorkspaceDialog<void>(
      context: context,
      expanded: true,
      maxWidth: 1000,
      builder: (context) => Scaffold(
        appBar: AppBar(
          leading: const CloseButton(),
          title: Text(c.dictationPaper),
        ),
        body: SafeArea(
          child: Center(
            child: InteractiveViewer(
              trackpadScrollCausesScale: true,
              maxScale: 6,
              child: Image.memory(data, fit: BoxFit.contain),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    return FutureBuilder<Uint8List>(
      future: _preview,
      builder: (context, snapshot) {
        final data = snapshot.connectionState == ConnectionState.done
            ? snapshot.data
            : null;
        final preview = _previewCard(snapshot, data);
        return WorkspaceActions(
          actions: [
            Builder(
              builder: (context) => IconButton(
                tooltip: c.dictationPaperExport,
                onPressed: data != null && _columnsValid && !_exporting
                    ? () => _export(context)
                    : null,
                icon: _exporting
                    ? const ActionSpinner(size: 20)
                    : const Icon(Icons.download_outlined),
              ),
            ),
          ],
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1040),
              child: LayoutBuilder(
                builder: (context, area) {
                  final wide = area.maxWidth >= 700;
                  final settings = _settings();
                  return SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      spacing: 12,
                      children: [
                        if (_exportFailed)
                          Text(
                            c.dictationPaperError,
                            style: TextStyle(color: context.color.error),
                          ),
                        if (wide)
                          Row(
                            spacing: 16,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: SizedBox(
                                  height: (area.maxHeight - 32)
                                      .clamp(300, 760)
                                      .toDouble(),
                                  child: preview,
                                ),
                              ),
                              SizedBox(width: 308, child: settings),
                            ],
                          )
                        else ...[
                          SizedBox(
                            height: (area.maxHeight * .64)
                                .clamp(260, 540)
                                .toDouble(),
                            child: preview,
                          ),
                          settings,
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _previewCard(AsyncSnapshot<Uint8List> snapshot, Uint8List? data) {
    final c = context.copy;
    final pages = _paper.pageCount;
    final page = c.dictationPaperPage(_index + 1, pages);
    return Panel(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 2),
      child: Column(
        children: [
          Expanded(
            child: Center(
              child: switch (snapshot) {
                _ when pages == 0 => Text(c.dictationPaperEmpty),
                AsyncSnapshot(connectionState: ConnectionState.waiting) =>
                  const LoadingSkeleton.media(),
                AsyncSnapshot(hasError: true) => Text(c.dictationPaperError),
                _ when data != null => Tooltip(
                  message: c.dictationPaperMaximize,
                  child: InkWell(
                    onTap: () => _maximize(data),
                    child: Image.memory(
                      data,
                      fit: BoxFit.contain,
                      semanticLabel: page,
                    ),
                  ),
                ),
                _ => const SizedBox.shrink(),
              },
            ),
          ),
          if (pages > 0)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (pages > 1)
                  IconButton(
                    tooltip: c.dictationPaperPreviousPage,
                    onPressed: _index > 0 && !_exporting
                        ? () => setState(() => _page(_index - 1))
                        : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      '${c.dictationPaperWordCount(widget.words.length)} · $page',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                if (pages > 1)
                  IconButton(
                    tooltip: c.dictationPaperNextPage,
                    onPressed: _index + 1 < pages && !_exporting
                        ? () => setState(() => _page(_index + 1))
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _settings() {
    final c = context.copy;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          _setting(c.dictationPaperColumns, [
            for (final value in _columnChoices)
              _choice('$value', !_custom && value == _columns, () {
                _custom = false;
                _columns = value;
              }),
            CustomNumberChip(
              selected: _custom,
              enabled: !_exporting,
              label: c.dictationPaperColumns,
              controller: _columnText,
              focus: _columnFocus,
              onSelect: () {
                if (!_custom) {
                  setState(() {
                    _custom = true;
                    _columnText.text = '$_columns';
                  });
                }
                _columnFocus.requestFocus();
              },
              onChanged: (text) => setState(() {
                final value = int.tryParse(text);
                if (value != null && value >= 4 && value <= 20) {
                  _columns = value;
                  _layout();
                }
              }),
            ),
          ]),
          if (!_columnsValid)
            Text(
              c.dictationPaperColumnRange,
              style: TextStyle(color: context.color.error),
            ),
          _setting(c.dictationPaperSize, [
            for (final size in _formats.keys)
              _choice(size, _format == size, () => _format = size),
          ]),
          _setting(c.dictationPaperGrid, [
            for (final (grid, name) in [
              (DictationGrid.square, c.dictationGridSquare),
              (DictationGrid.rice, c.dictationGridRice),
              (DictationGrid.nine, c.dictationGridNine),
            ])
              _choice(name, _grid == grid, () => _grid = grid),
          ]),
          _setting(c.dictationPaperGrayCount, [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: c.dictationDecrease(c.dictationPaperGrayCount),
                  onPressed: _exporting || _gray == 0
                      ? null
                      : () => setState(() {
                          _gray--;
                          _layout();
                        }),
                  icon: const Icon(Icons.remove),
                ),
                Text('$_gray', style: context.type.titleSmall),
                IconButton(
                  tooltip: c.dictationIncrease(c.dictationPaperGrayCount),
                  onPressed: _exporting || _gray == _columns - 1
                      ? null
                      : () => setState(() {
                          _gray++;
                          _layout();
                        }),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
          ]),
        ],
      ),
    );
  }

  Widget _setting(String label, List<Widget> controls) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: context.type.titleSmall),
      Wrap(
        spacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: controls,
      ),
    ],
  );

  Widget _choice(String label, bool selected, VoidCallback change) =>
      ChoiceChip(
        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
        showCheckmark: false,
        label: Text(label),
        selected: selected,
        onSelected: _exporting
            ? null
            : (chosen) {
                if (chosen) {
                  setState(() {
                    change();
                    _layout();
                  });
                }
              },
      );
}
