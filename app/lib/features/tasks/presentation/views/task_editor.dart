import 'package:ai_tutor/core/navigation/workspace_actions.dart';
import 'package:ai_tutor/core/navigation/workspace_screen.dart';
import 'package:go_router/go_router.dart';
import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/core/ui/question_labels.dart';
import 'package:ai_tutor/core/ui/question_navigator.dart';
import 'package:ai_tutor/core/ui/save_download.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_audio.dart';
import 'package:ai_tutor/features/practice_sets/data/models/practice_set_models.dart';
import 'package:ai_tutor/features/practice_sets/presentation/views/practice_set_error.dart';
import 'package:ai_tutor/features/practice_sets/presentation/views/question_fields.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/models/task_models.dart';
import '../../data/services/exercise_paper_pdf.dart';
import '../view_models/task_view_models.dart';
import 'dictation_word_editor.dart';
import 'exercise_browser_exit.dart';
import 'exercise_exit_guard.dart';
import 'exercise_preview.dart';
import 'word_list_input.dart';
import 'task_audio_status.dart';
import 'task_filters.dart';

IconData taskSubjectIcon(String subject) => switch (subject) {
  'chinese' => Icons.translate,
  'english' => Icons.abc,
  'math' => Icons.calculate_outlined,
  'science' => Icons.science_outlined,
  _ => Icons.public_outlined,
};

String taskType(BuildContext context, String kind) =>
    kind == 'dictation' ? context.copy.dictation : context.copy.practice;

IconData taskIcon(String kind) =>
    kind == 'dictation' ? Icons.hearing_outlined : Icons.edit_note_outlined;

class TaskEditor extends StatefulWidget {
  const TaskEditor({
    super.key,
    required this.commands,
    required this.task,
    required this.onSaved,
    this.onBusyChanged,
    this.exitGuard,
  });
  final TaskCommands commands;
  final HouseholdTask task;
  final ValueChanged<HouseholdTask> onSaved;
  final ValueChanged<bool>? onBusyChanged;
  final ExerciseExitGuard? exitGuard;
  @override
  State<TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends State<TaskEditor> {
  final _form = GlobalKey<FormState>();
  final _editorFocus = FocusNode(skipTraversal: true);
  final _questionAnchor = GlobalKey();
  late final HouseholdTask _initial = widget.task;
  late HouseholdTask _draft = _initial;
  List<String> get _wordValues => [
    for (final word in _draft.words)
      if (word.trim().isNotEmpty) word.trim(),
  ];
  late final List<PracticeQuestionDraft> _questions = [
    ...widget.task.questions,
  ];
  int _index = 0;
  bool _busy = false;
  bool _saving = false;
  bool _saved = false;
  int _questionVersion = 0;
  Future<bool>? _discardDialog;
  late final void Function() _stopBrowserWarning;
  Object? _error;

  @override
  void initState() {
    super.initState();
    widget.exitGuard?.confirm = _confirmLeaving;
    _stopBrowserWarning = warnBeforeBrowserExit(
      () => _hasChanges || (_busy && !_saved),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.isCurrentOf(context) != false) {
        _editorFocus.requestFocus();
      }
    });
  }

  bool get _hasChanges =>
      !_saved &&
      (_initial.id == null ||
          _draft != _initial ||
          !listEquals(_questions, _initial.questions));

  Future<bool> _confirmLeaving() async {
    if (_saved) return true;
    if (_busy) return false;
    if (!_hasChanges) return true;
    final c = context.copy;
    final pending = _discardDialog ??= showConfirmationDialog(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(c.exerciseUnsavedTitle),
        content: Text(c.exerciseUnsavedBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(c.exerciseKeepEditing),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(c.exerciseDiscard),
          ),
        ],
      ),
    ).then((answer) => answer == true);
    final discard = await pending;
    _discardDialog = null;
    return discard;
  }

  @override
  void dispose() {
    _stopBrowserWarning();
    _editorFocus.dispose();
    if (widget.exitGuard?.confirm == _confirmLeaving) {
      widget.exitGuard?.confirm = null;
    }
    super.dispose();
  }

  Future<void> _apply(
    Future<void> Function() work, {
    bool saving = false,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _saving = saving;
      _error = null;
    });
    widget.onBusyChanged?.call(true);
    try {
      await work();
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _saving = false;
        });
        widget.onBusyChanged?.call(false);
      }
    }
  }

  Future<void> _import(ImageSource source) => _apply(() async {
    final words = await readPhotoWords(
      context,
      widget.commands,
      source,
      words: _wordValues,
    );
    if (mounted && words != null) {
      _updateWords(words);
    }
  });

  void _updateWords(List<String> words) {
    final language = detectDictationLanguage(words);
    setState(() {
      _error = null;
      _draft =
          language != null &&
              language != DictationLanguage.mixed &&
              language.name != _draft.subject
          ? _draft.copyWith(
              words: words,
              subject: language.name,
              language: language == DictationLanguage.chinese ? 'zh-HK' : 'en',
              voice: null,
            )
          : _draft.copyWith(words: words);
    });
  }

  void _newQuestion(PracticeQuestionDraft question) {
    setState(() {
      _questions.add(question);
      _index = _questions.length - 1;
      _questionVersion++;
    });
    _showQuestion();
  }

  void _showQuestion() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_questionAnchor.currentContext case final anchor?) {
        Scrollable.ensureVisible(anchor);
      }
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_draft.kind == 'dictation' &&
        (_wordValues.isEmpty || _wordValues.length != _draft.words.length)) {
      setState(() => _error = const IdentityFailure('DICTATION_WORD_INVALID'));
      return;
    }
    if (_draft.kind == 'practice' && _questions.isEmpty) {
      setState(
        () => _error = const IdentityFailure('PRACTICE_INVALID_QUESTIONS'),
      );
      return;
    }
    final references = _questions.map((question) => question.passageId).toSet();
    await _apply(() async {
      final saved = await widget.commands.save(
        _draft.copyWith(
          questions: [
            for (final question in _questions)
              question.copyWith(
                hint: question.hint == '' ? null : question.hint,
                moreHints: (question.hint ?? '').trim().isEmpty
                    ? []
                    : question.moreHints
                          .where((hint) => hint.trim().isNotEmpty)
                          .toList(),
                explanation: question.explanation == ''
                    ? null
                    : question.explanation,
              ),
          ],
          words: _wordValues,
          passages: _draft.passages
              .where((passage) => references.contains(passage.id))
              .toList(),
        ),
      );
      if (mounted) {
        _saved = true;
        widget.onSaved(saved);
      }
    }, saving: true);
  }

  Future<void> _paperLayout() async {
    final c = context.copy;
    final index = _index;
    final question = _questions[index];
    var paper = _draft.instructions;
    var title = question.section?.title ?? '';
    var instructions = question.section?.instructions ?? '';
    final form = GlobalKey<FormState>();
    final saved = await showSelectableSheet<bool>(
      context: context,
      builder: (sheet) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Form(
          key: form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              Text(c.exercisePaperLayout, style: sheet.type.titleLarge),
              TextFormField(
                initialValue: paper,
                maxLength: 1200,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: c.exercisePaperInstructions,
                  counterText: '',
                ),
                onChanged: (value) => paper = value,
              ),
              Text(
                c.practiceSetQuestion(index + 1),
                style: sheet.type.titleMedium,
              ),
              TextFormField(
                initialValue: title,
                maxLength: 120,
                decoration: InputDecoration(
                  labelText: c.exerciseSectionStart,
                  counterText: '',
                ),
                validator: (value) =>
                    value?.trim().length == 1 ? c.planRequired : null,
                onChanged: (value) => title = value,
              ),
              TextFormField(
                initialValue: instructions,
                maxLength: 300,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: c.exerciseSectionInstructions,
                  counterText: '',
                ),
                onChanged: (value) => instructions = value,
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FilledButton(
                  onPressed: () {
                    if (form.currentState!.validate()) {
                      Navigator.pop(sheet, true);
                    }
                  },
                  child: Text(c.done),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || saved != true) return;
    setState(() {
      _draft = _draft.copyWith(instructions: paper.trim());
      _questions[index] = question.copyWith(
        section: title.trim().isEmpty
            ? null
            : PaperSection(
                title: title.trim(),
                instructions: instructions.trim(),
              ),
      );
    });
  }

  Future<void> _exportPaper(bool answerKey) {
    final box = context.findRenderObject();
    final origin = box is RenderBox
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
    return _apply(() async {
      final bytes = await exportExercisePdf(_initial, answerKey: answerKey);
      if (!mounted) return;
      final name = answerKey ? 'answer-key.pdf' : 'exercise-paper.pdf';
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
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final dictation = _draft.kind == 'dictation';
    final language = dictation ? detectDictationLanguage(_wordValues) : null;
    final inputError = dictation
        ? dictationInputError(context, _wordValues, language)
        : null;
    final title = TextFormField(
      key: const ValueKey('exercise-title'),
      initialValue: _draft.title,
      selectAllOnFocus: false,
      decoration: InputDecoration(
        labelText: c.practiceSetTitle,
        counterText: '',
      ),
      enabled: !_busy,
      maxLength: 120,
      validator: (value) =>
          (value?.trim().length ?? 0) < 2 ? c.planRequired : null,
      onChanged: (value) => _draft = _draft.copyWith(title: value.trim()),
    );
    return WorkspaceActions(
      actions: [
        if (widget.commands.session.actor?.isParent == true) ...[
          if (dictation && _draft.subject == 'chinese')
            IconButton(
              tooltip: c.dictationPaperCreate,
              icon: const Icon(Icons.print_outlined),
              onPressed: _busy || _wordValues.isEmpty || inputError != null
                  ? null
                  : () {
                      FocusScope.of(context).unfocus();
                      context.push(
                        WorkspaceScreen.dictationPaper.path,
                        extra: _wordValues,
                      );
                    },
            ),
          if (!dictation)
            PopupMenuButton<String>(
              tooltip: c.exercisePaperLayout,
              enabled: !_busy && _questions.isNotEmpty,
              icon: const Icon(Icons.description_outlined),
              onSelected: (action) {
                if (action == 'layout') {
                  _paperLayout();
                } else {
                  _exportPaper(action == 'answers');
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'layout',
                  child: Text(c.exercisePaperLayout),
                ),
                PopupMenuItem(
                  value: 'paper',
                  enabled: !_hasChanges,
                  child: Text(c.exerciseExportPaper),
                ),
                PopupMenuItem(
                  value: 'answers',
                  enabled: !_hasChanges,
                  child: Text(c.exerciseExportAnswers),
                ),
              ],
            ),
          if (!dictation)
            IconButton(
              tooltip: c.exercisePreview,
              icon: const Icon(Icons.preview_outlined),
              onPressed: _busy || _questions.isEmpty
                  ? null
                  : () {
                      _editorFocus.requestFocus();
                      showSelectableSheet<void>(
                        context: context,
                        expanded: true,
                        maxWidth: 980,
                        builder: (_) => ExercisePreview(
                          draft: _draft.copyWith(
                            questions: List.of(_questions),
                          ),
                          saved: _initial,
                          subject: subjectLabel(context, _draft.subject),
                          start: _index,
                          loadAudio: (clip) => widget.commands
                              .previewDictationAudio(_initial, clip),
                        ),
                      );
                    },
            ),
          IconButton.filledTonal(
            tooltip: c.planSave,
            icon: _saving
                ? const ActionSpinner(size: 20)
                : const Icon(Icons.save_outlined),
            onPressed: _busy || inputError != null ? null : _save,
          ),
        ],
      ],
      child: PopScope(
        canPop: !_busy,
        child: Focus(
          focusNode: _editorFocus,
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                if (dictation)
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 14,
                      children: [
                        title,
                        DictationLanguageLabel(language: language),
                        TaskDateButton(
                          label: c.taskDictationDate,
                          value: _draft.dictationDate,
                          enabled: !_busy,
                          change: (value) => setState(
                            () =>
                                _draft = _draft.copyWith(dictationDate: value),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (dictation)
                  Panel(child: _wordList())
                else ...[
                  Theme(
                    data: Theme.of(context).copyWith(
                      inputDecorationTheme: Theme.of(context)
                          .inputDecorationTheme
                          .copyWith(
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 9,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 16,
                      children: [title, _questionEditor(context)],
                    ),
                  ),
                ],
                if (!dictation && widget.task.audioTotal > 0)
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          taskAudioStatus(context, widget.task),
                          style: context.type.titleSmall,
                        ),
                        for (final issue in widget.task.audioIssues)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              widget.task.spokenWord(issue.position),
                              style: widget.task.subject == 'chinese'
                                  ? chineseDictationStyle(
                                      context.type.titleMedium,
                                    )
                                  : null,
                            ),
                            subtitle: Text(
                              practiceVoiceLabel(context, issue.voice),
                            ),
                            trailing: IconButton(
                              tooltip: c.retry,
                              icon: const Icon(Icons.refresh),
                              onPressed: _busy || !widget.task.enabled
                                  ? null
                                  : () => _apply(() async {
                                      await widget.commands.retryAudio(
                                        widget.task,
                                        issue,
                                      );
                                    }),
                            ),
                          ),
                      ],
                    ),
                  ),
                if (inputError != null)
                  Text(
                    inputError,
                    style: TextStyle(color: context.color.error),
                  ),
                if (_error case final error?) PracticeSetError(error: error),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _wordList() => DictationWordEditor(
    task: widget.task,
    commands: widget.commands,
    subject: _draft.subject,
    words: _draft.words,
    busy: _busy,
    onChanged: _updateWords,
    importWords: _import,
    retry: (issue) => _apply(() async {
      await widget.commands.retryAudio(widget.task, issue);
    }),
  );

  void _selectQuestion(int index) {
    if (index == _index || !_form.currentState!.validate()) return;
    setState(() {
      _index = index;
      _questionVersion++;
    });
    _showQuestion();
  }

  Future<void> _addQuestion() async {
    if (!_form.currentState!.validate()) return;
    final c = context.copy;
    final formats = exerciseFormatLabels(context)..remove('dictation');
    final format = await showSelectableSheet<String>(
      context: context,
      builder: (context) => SheetPanel(
        title: Text(c.taskAddQuestion),
        content: SizedBox(
          width: 460,
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final entry in formats.entries)
                ActionChip(
                  label: Text(entry.value),
                  onPressed: () => Navigator.pop(context, entry.key),
                ),
              if (_draft.subject == 'math')
                for (final (operation, expression) in [
                  ('add', '+'),
                  ('subtract', '−'),
                  ('multiply', '×'),
                  ('divide', '÷'),
                  ('add_fractions', '½ + ¼'),
                ])
                  ActionChip(
                    label: Text(expression),
                    tooltip: c.exerciseSourceOperation(operation),
                    onPressed: () => Navigator.pop(context, operation),
                  ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
        ],
      ),
    );
    if (!mounted || format == null) return;
    final blank = PracticeQuestionDraft(format: format, prompt: '');
    final question = switch (format) {
      'single_choice' => blank.copyWith(
        choices: ['', '', ''],
        correctChoice: 0,
      ),
      'multiple_choice' => blank.copyWith(choices: ['', '', '']),
      'true_false' => blank.copyWith(
        choices: switch (_draft.language) {
          'zh-HK' => ['正確', '錯誤'],
          'zh-Hans' => ['正确', '错误'],
          _ => ['True', 'False'],
        },
        correctChoice: 0,
      ),
      'matching' || 'classification' => blank.copyWith(
        choices: ['', ''],
        targets: ['', ''],
        correctChoices: [-1, -1],
      ),
      'ordering' => blank.copyWith(
        choices: ['', '', ''],
        correctChoices: [0, 1, 2],
      ),
      'word_bank' => blank.copyWith(choices: ['', ''], correctChoices: [-1]),
      'long_answer' => blank.copyWith(answer: '', rubric: ['']),
      'drawing' || 'spoken_answer' => blank.copyWith(answer: '', rubric: ['']),
      'read_aloud' || 'graph_plotting' => blank,
      'listening' ||
      'image_choice' => blank.copyWith(choices: ['', ''], correctChoice: 0),
      'select_text' => blank.copyWith(choices: ['', '']),
      'label_diagram' => blank.copyWith(
        choices: ['1', '2'],
        targets: ['', ''],
        correctChoices: [0, 1],
      ),
      'table_completion' || 'multi_step' => blank.copyWith(
        blankAnswers: [
          [''],
          [''],
        ],
      ),
      'add' ||
      'subtract' ||
      'multiply' ||
      'divide' ||
      'add_fractions' => PracticeQuestionDraft(
        format: 'numeric_answer',
        calculation: PracticeCalculation(
          operation: format,
          operands: format == 'add_fractions' ? [1, 2, 1, 4] : [12, 3],
        ),
      ),
      _ => blank.copyWith(answer: ''),
    };
    _newQuestion(question);
  }

  Widget _questionEditor(BuildContext context) {
    final c = context.copy;
    final compactActions =
        MediaQuery.sizeOf(context).width < compactWidth &&
        _questions.isNotEmpty;
    final item = _questions.isEmpty ? null : _questions[_index];
    final passage = _draft.passages
        .where((p) => p.id == item?.passageId)
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Wrap(
          key: _questionAnchor,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                MetadataBadge(
                  subjectLabel(context, _draft.subject),
                  minHeight: QuestionNavigator.controlHeight,
                ),
                if (item != null)
                  QuestionNavigator(
                    position: _index + 1,
                    total: _questions.length,
                    enabled: !_busy,
                    onJump: (number) => _selectQuestion(number - 1),
                  ),
              ],
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_questions.length < maxExerciseQuestions)
                  if (compactActions)
                    IconButton(
                      tooltip: c.taskAddQuestion,
                      onPressed: _busy ? null : _addQuestion,
                      icon: const Icon(Icons.add),
                    )
                  else
                    TextButton.icon(
                      onPressed: _busy ? null : _addQuestion,
                      icon: const Icon(Icons.add),
                      label: Text(c.taskAddQuestion),
                    ),
                if (item != null)
                  IconButton(
                    tooltip: c.taskRemoveQuestion,
                    onPressed: _busy
                        ? null
                        : () {
                            setState(() {
                              _questions.removeAt(_index);
                              _index = _questions.isEmpty
                                  ? 0
                                  : _index.clamp(0, _questions.length - 1);
                              _questionVersion++;
                            });
                          },
                    icon: const Icon(Icons.delete_outline),
                  ),
              ],
            ),
          ],
        ),
        if (item == null)
          Text(c.practiceNoQuestions)
        else ...[
          if (passage != null)
            TextFormField(
              key: ValueKey(passage.id),
              initialValue: passage.text,
              enabled: !_busy,
              minLines: 2,
              maxLines: 6,
              maxLength: 1200,
              decoration: InputDecoration(labelText: c.exercisePassage),
              validator: (value) =>
                  (value?.trim().length ?? 0) < 10 ? c.planRequired : null,
              onChanged: (value) => _draft = _draft.copyWith(
                passages: [
                  for (final item in _draft.passages)
                    if (item.id == passage.id)
                      item.copyWith(text: value.trim())
                    else
                      item,
                ],
              ),
            ),
          QuestionFields(
            key: ValueKey(_questionVersion),
            item: item,
            paper: _draft.examMinutes != null,
            chineseDictation: _draft.subject == 'chinese',
            busy: _busy,
            change: (value) => setState(() => _questions[_index] = value),
          ),
        ],
      ],
    );
  }
}
