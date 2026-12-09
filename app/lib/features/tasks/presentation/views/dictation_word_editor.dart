import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/learning/data/services/audio_playback.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_audio.dart';
import 'package:ai_tutor/features/practice_sets/data/models/practice_set_models.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';
import '../view_models/task_view_models.dart';
import 'word_list_input.dart';

class DictationWordEditor extends StatefulWidget {
  const DictationWordEditor({
    super.key,
    required this.task,
    required this.commands,
    required this.subject,
    required this.words,
    required this.busy,
    required this.onChanged,
    required this.importWords,
    required this.retry,
  });

  final HouseholdTask task;
  final TaskCommands commands;
  final String subject;
  final List<String> words;
  final bool busy;
  final ValueChanged<List<String>> onChanged;
  final ValueChanged<ImageSource> importWords;
  final ValueChanged<AudioIssue> retry;

  @override
  State<DictationWordEditor> createState() => _DictationWordEditorState();
}

class _DictationWordEditorState extends State<DictationWordEditor> {
  final _audio = AudioPlayback();
  final _scroll = ScrollController();
  final _wordFocus = FocusNode();
  final _text = TextEditingController();
  static const _actionWidth = 48.0;
  late List<({Key key, String word})> _rows = _records(widget.words);
  bool _editAsText = false;
  Key? _editing;
  String? _original;
  AudioIssue? _playing;
  Object? _playRequest;

  List<({Key key, String word})> _records(List<String> words) => [
    for (final word in words) (key: UniqueKey(), word: word),
  ];

  @override
  void didUpdateWidget(DictationWordEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(widget.words, [for (final row in _rows) row.word])) {
      _rows = _records(widget.words);
      if (_editAsText) _text.text = widget.words.join('\n');
      _editing = null;
      _stop();
    }
    if (oldWidget.subject != widget.subject ||
        oldWidget.task.version != widget.task.version) {
      _stop();
    }
  }

  @override
  void dispose() {
    _stop();
    _scroll.dispose();
    _wordFocus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _change(VoidCallback edit) {
    setState(edit);
    widget.onChanged([for (final row in _rows) row.word]);
  }

  void _toggleEditor() {
    setState(() {
      _stop();
      _editing = null;
      _editAsText = !_editAsText;
      if (_editAsText) {
        _text.text = [for (final row in _rows) row.word].join('\n');
      }
    });
  }

  void _add() {
    final key = UniqueKey();
    _change(() {
      _stop();
      _rows.add((key: key, word: ''));
      _editing = key;
      _original = '';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
        if (_editing == key) _wordFocus.requestFocus();
      }
    });
  }

  void _edit(Key key, String word) {
    setState(() {
      _stop();
      _editing = key;
      _original = word;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editing == key) _wordFocus.requestFocus();
    });
  }

  void _finishEdit() => setState(() => _editing = null);

  void _discardUnchanged(Key key) {
    if (_editing != key) return;
    final row = _rows.firstWhere((row) => row.key == key);
    if (row.word != _original) return;
    if (row.word.isEmpty) {
      _change(() {
        _rows.remove(row);
        _editing = null;
      });
    } else {
      _finishEdit();
    }
  }

  Future<void> _delete(Key key, String word) async {
    final c = context.copy;
    final confirmed = await showConfirmationDialog(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(c.dictationDeleteWord),
        content: word.trim().isEmpty ? null : Text(word),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(MaterialLocalizations.of(context).deleteButtonTooltip),
          ),
        ],
      ),
    );
    if (!mounted || widget.busy || confirmed != true) return;
    _change(() {
      _stop();
      _rows.removeWhere((row) => row.key == key);
      if (_editing == key) _editing = null;
    });
  }

  void _stop() {
    _playRequest = null;
    _playing = null;
    _audio.stop();
  }

  Future<void> _play(AudioIssue clip) async {
    final wasPlaying = _playing == clip;
    setState(_stop);
    if (wasPlaying) return;
    final request = Object();
    setState(() {
      _playing = clip;
      _playRequest = request;
    });
    try {
      final bytes = await widget.commands.previewDictationAudio(
        widget.task,
        clip,
      );
      if (mounted && identical(_playRequest, request)) {
        await _audio.play(bytes, rate: .8);
      }
    } on Object {
      if (mounted && identical(_playRequest, request)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.copy.progressAudioUnavailable)),
        );
      }
    } finally {
      if (mounted && identical(_playRequest, request)) setState(_stop);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final chinese = widget.subject == 'chinese';
    final positions = {
      if (widget.subject == widget.task.subject)
        for (final (index, word) in widget.task.words.indexed) word: index,
    };
    final existing = _rows
        .map((row) => positions[row.word.trim()])
        .whereType<int>()
        .toSet();
    final ready = widget.task.audioClips
        .where((clip) => existing.contains(clip.position))
        .toSet();
    final issues = widget.task.audioIssues
        .where((clip) => existing.contains(clip.position))
        .toList();
    final status = _rows.isEmpty
        ? null
        : existing.length < _rows.length
        ? c.dictationAudioAfterSave
        : issues.isNotEmpty
        ? c.dictationAudioRetry
        : ready.length < existing.length * 2
        ? c.dictationAudioPending
        : null;
    final hasFailure = issues.isNotEmpty && existing.length == _rows.length;
    final voices = chinese
        ? [('yue', '粵'), ('cmn', '普')]
        : [('en', 'US'), ('uk', 'UK')];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(c.dictationWords, style: context.type.titleMedium),
                  TextButton(
                    onPressed: widget.busy ? null : _toggleEditor,
                    child: Text(
                      _editAsText
                          ? c.dictationEditAsList
                          : c.dictationEditAsText,
                    ),
                  ),
                  if (status != null)
                    Badge(
                      label: Text(
                        status,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      backgroundColor: hasFailure
                          ? context.color.errorContainer
                          : context.color.secondaryContainer,
                      textColor: hasFailure
                          ? context.color.onErrorContainer
                          : context.color.onSecondaryContainer,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                    ),
                ],
              ),
            ),
            if (!_editAsText) ...[
              for (final (voice, caption) in voices)
                SizedBox(
                  width: _actionWidth,
                  child: Tooltip(
                    message: practiceVoiceLabel(context, voice),
                    child: Text(
                      caption,
                      textAlign: TextAlign.center,
                      style: context.type.labelLarge,
                    ),
                  ),
                ),
              SizedBox(
                width: _actionWidth,
                child: Center(child: _addMenu()),
              ),
            ],
          ],
        ),
        if (_editAsText)
          TextField(
            key: const ValueKey('dictation-word-list-text'),
            controller: _text,
            enabled: !widget.busy,
            keyboardType: TextInputType.multiline,
            minLines: 4,
            maxLines: 12,
            style: chinese
                ? chineseDictationStyle(context.type.bodyLarge)
                : null,
            decoration: InputDecoration(
              labelText: c.dictationWords,
              helperText: c.dictationWordsAutoHint,
              helperMaxLines: 3,
            ),
            onChanged: (text) =>
                _change(() => _rows = _records(wordLines(text))),
          )
        else if (_rows.isNotEmpty)
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: (MediaQuery.sizeOf(context).height * .55)
                  .clamp(180, 560)
                  .toDouble(),
            ),
            child: ReorderableListView.builder(
              scrollController: _scroll,
              shrinkWrap: true,
              primary: false,
              buildDefaultDragHandles: false,
              itemCount: _rows.length,
              onReorderItem: (oldIndex, newIndex) {
                if (!widget.busy) {
                  _change(
                    () => _rows.insert(newIndex, _rows.removeAt(oldIndex)),
                  );
                }
              },
              itemBuilder: (context, index) {
                final row = _rows[index];
                final position = positions[row.word.trim()];
                final style = chinese
                    ? chineseDictationStyle(context.type.bodyLarge)
                    : context.type.bodyLarge;
                return Column(
                  key: row.key,
                  children: [
                    const Divider(height: 1),
                    Row(
                      children: [
                        ReorderableDragStartListener(
                          index: index,
                          enabled: !widget.busy,
                          child: Tooltip(
                            message: c.dictationReorderWord,
                            child: const Padding(
                              padding: EdgeInsets.all(10),
                              child: Icon(Icons.drag_handle),
                            ),
                          ),
                        ),
                        Expanded(
                          child: _editing == row.key
                              ? Padding(
                                  padding: const EdgeInsetsDirectional.fromSTEB(
                                    0,
                                    5,
                                    3,
                                    5,
                                  ),
                                  child: TextFormField(
                                    initialValue: row.word,
                                    focusNode: _wordFocus,
                                    groupId: row.key,
                                    minLines: 1,
                                    maxLines: chinese ? 1 : 3,
                                    textInputAction: TextInputAction.done,
                                    enabled: !widget.busy,
                                    style: style,
                                    decoration: InputDecoration(
                                      isDense: true,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 6,
                                          ),
                                      hintText: c.dictationWord,
                                      suffixIconConstraints:
                                          const BoxConstraints(
                                            minWidth: 40,
                                            minHeight: 36,
                                          ),
                                      suffixIcon: IconButton(
                                        tooltip: c.exerciseDone,
                                        onPressed: widget.busy
                                            ? null
                                            : _finishEdit,
                                        padding: const EdgeInsets.all(6),
                                        constraints: const BoxConstraints(
                                          minWidth: 40,
                                          minHeight: 36,
                                        ),
                                        icon: const Icon(Icons.check, size: 20),
                                      ),
                                    ),
                                    onChanged: (word) => _change(
                                      () => _rows[index] = (
                                        key: row.key,
                                        word: word,
                                      ),
                                    ),
                                    onTapOutside: (_) =>
                                        _discardUnchanged(row.key),
                                    onFieldSubmitted: (_) => _finishEdit(),
                                  ),
                                )
                              : InkWell(
                                  onTap: widget.busy
                                      ? null
                                      : () => _edit(row.key, row.word),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                    child: Text(
                                      row.word.isEmpty
                                          ? c.dictationWord
                                          : row.word,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: style,
                                    ),
                                  ),
                                ),
                        ),
                        if (_editing != row.key) ...[
                          for (final (voice, _) in voices)
                            SizedBox(
                              width: _actionWidth,
                              child: _voiceButton(
                                AudioIssue(
                                  position: position ?? -1,
                                  voice: voice,
                                ),
                                ready,
                                issues,
                              ),
                            ),
                          SizedBox(
                            width: _actionWidth,
                            child: IconButton(
                              tooltip: c.dictationDeleteWord,
                              onPressed: widget.busy
                                  ? null
                                  : () => _delete(row.key, row.word),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _addMenu() {
    final c = context.copy;
    final camera =
        kIsWeb ||
        const [
          TargetPlatform.iOS,
          TargetPlatform.android,
        ].contains(defaultTargetPlatform);
    final enabled = !widget.busy && _rows.length < maxExerciseQuestions;
    return MenuAnchor(
      useRootOverlay: true,
      consumeOutsideTap: true,
      style: const MenuStyle(alignment: AlignmentDirectional.bottomEnd),
      menuChildren: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _addMethod(c.dictationAddWord, Icons.edit_outlined, _add),
            if (camera)
              _addMethod(
                c.dictationTakePhoto,
                Icons.photo_camera_outlined,
                () => widget.importWords(ImageSource.camera),
              ),
            _addMethod(
              c.dictationUploadImage,
              Icons.upload_outlined,
              () => widget.importWords(ImageSource.gallery),
            ),
          ],
        ),
      ],
      builder: (context, menu, _) => FloatingActionButton.small(
        heroTag: null,
        tooltip: c.dictationAddMethods,
        elevation: 1,
        onPressed: !enabled
            ? null
            : () => menu.isOpen ? menu.close() : menu.open(),
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _addMethod(String label, IconData icon, VoidCallback select) =>
      Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: SizedBox.square(
          dimension: _actionWidth,
          child: MenuItemButton(
            semanticsLabel: label,
            style: MenuItemButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: select,
            child: Icon(icon),
          ),
        ),
      );

  Widget _voiceButton(
    AudioIssue clip,
    Set<AudioIssue> ready,
    List<AudioIssue> issues,
  ) {
    final c = context.copy;
    final label = practiceVoiceLabel(context, clip.voice);
    final failed = issues.contains(clip);
    final playing = _playing == clip;
    return IconButton(
      tooltip: failed
          ? '${c.retry} · $label'
          : playing
          ? c.practiceStopAudio
          : c.dictationPlayReading(label),
      onPressed: widget.busy
          ? null
          : failed && widget.task.enabled
          ? () => widget.retry(clip)
          : ready.contains(clip)
          ? () => _play(clip)
          : null,
      icon: Icon(
        failed
            ? Icons.refresh
            : playing
            ? Icons.stop
            : Icons.volume_up_outlined,
        size: 19,
      ),
    );
  }
}
