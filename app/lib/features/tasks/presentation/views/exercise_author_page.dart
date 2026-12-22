import 'dart:convert';

import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, SmartDashesType, SmartQuotesType;

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/navigation/workspace_screen.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/core/ui/question_labels.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_audio.dart';
import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';
import 'package:ai_tutor/features/materials/data/services/material_file_picker.dart';
import 'package:ai_tutor/features/practice_sets/data/models/practice_set_models.dart';
import 'package:ai_tutor/features/practice_sets/presentation/views/practice_set_error.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';
import '../../data/repositories/exercise_creation_preferences.dart';
import '../../data/services/exercise_push.dart';
import '../view_models/passage_draft.dart';
import '../view_models/task_view_models.dart';
import 'custom_number_chip.dart';
import 'dictation_photo_crop.dart';
import 'exercise_exit_guard.dart';
import 'exercise_preview.dart';
import 'exercise_references.dart';
import 'task_editor.dart';
import 'word_list_input.dart';

class ExerciseAuthorPage extends ConsumerWidget {
  const ExerciseAuthorPage({
    super.key,
    required this.session,
    required this.exitGuard,
    this.exerciseId,
    this.suggestedGrade,
    this.revision,
  });

  final IdentitySession session;
  final ExerciseExitGuard exitGuard;
  final String? exerciseId;
  final int? suggestedGrade;
  final RevisionSeed? revision;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final commands = ref.watch(taskCommandsProvider(session));
    void saved(HouseholdTask _) {
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(WorkspaceScreen.tasks.path);
      }
    }

    if (exerciseId == null) {
      return _CreateExercise(
        commands: commands,
        picker: ref.watch(materialFilePickerProvider),
        exitGuard: exitGuard,
        onSaved: saved,
        onQueued: () {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.copy.exerciseQueuedNotice)),
          );
          context.go(WorkspaceScreen.tasks.path);
        },
        grade: (suggestedGrade ?? 4).clamp(1, 6),
        revision: revision,
      );
    }
    final library = householdTasksProvider(session);
    return ref
        .watch(library)
        .when(
          loading: () => const LoadingSkeleton.question(),
          error: (error, _) => IdentityLoadError(
            error: error,
            retry: () => ref.invalidate(library),
          ),
          data: (list) {
            final task = list
                .where((item) => item.id == exerciseId)
                .firstOrNull;
            if (task == null) {
              return Text(context.copy.practiceSourceUnavailable);
            }
            if (!task.canEdit) {
              return _SharedExercise(task: task, commands: commands);
            }
            return TaskEditor(
              key: ValueKey(task.id),
              commands: commands,
              exitGuard: exitGuard,
              task: task,
              onSaved: saved,
            );
          },
        );
  }
}

class _SharedExercise extends StatelessWidget {
  const _SharedExercise({required this.task, required this.commands});
  final HouseholdTask task;
  final TaskCommands commands;

  @override
  Widget build(BuildContext context) {
    final copy = context.copy;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Text(task.title, style: context.type.titleLarge),
          if (task.englishPack == 'spelling')
            Text(copy.enManualHelp)
          else
            Text(copy.familySharedReadOnly),
          for (final (index, question) in task.sentences.indexed)
            ListTile(
              title: Text('${index + 1}. ${question.prompt}'),
              subtitle: Text(question.answer),
            ),
          if (task.kind == 'dictation' || task.englishPack == 'spelling')
            for (final (index, word) in task.words.indexed)
              Row(
                spacing: 8,
                children: [
                  Expanded(child: Text(word)),
                  if (task.audioClips.any((clip) => clip.position == index))
                    PracticeAudio(
                      key: ValueKey(index),
                      voices: [
                        for (final voice in PracticeVoice.values)
                          if (task.audioClips.any(
                            (clip) =>
                                clip.position == index &&
                                clip.voice == voice.name,
                          ))
                            voice,
                      ],
                      load: (voice) => commands.previewDictationAudio(
                        task,
                        AudioIssue(position: index, voice: voice.name),
                      ),
                    ),
                ],
              )
          else if (task.questions.isNotEmpty)
            FilledButton.tonalIcon(
              onPressed: () => showWorkspaceDialog<void>(
                context: context,
                expanded: true,
                maxWidth: 980,
                builder: (_) => ExercisePreview(
                  draft: task,
                  saved: task,
                  subject: subjectLabel(context, task.subject),
                  start: 0,
                  loadAudio: (clip) =>
                      commands.previewDictationAudio(task, clip),
                ),
              ),
              icon: const Icon(Icons.visibility_outlined),
              label: Text(copy.exercisePreview),
            ),
        ],
      ),
    );
  }
}

class _CreateExercise extends ConsumerStatefulWidget {
  const _CreateExercise({
    required this.commands,
    required this.picker,
    required this.exitGuard,
    required this.onSaved,
    required this.onQueued,
    required this.grade,
    this.revision,
  });
  final TaskCommands commands;
  final MaterialFilePicker picker;
  final ExerciseExitGuard exitGuard;
  final ValueChanged<HouseholdTask> onSaved;
  final VoidCallback onQueued;
  final int grade;
  final RevisionSeed? revision;

  @override
  ConsumerState<_CreateExercise> createState() => _CreateExerciseState();
}

enum _ExerciseMode { practice, exam, dictation }

class _CreateExerciseState extends ConsumerState<_CreateExercise> {
  static const _sentenceType = 'sentence_practice';
  static const _presets = [5, 10, 15, 20, 30, 50];
  static const _coreTypes = {
    'single_choice',
    'multiple_choice',
    'true_false',
    'fill_blank',
    'short_answer',
  };
  static const _subjectTypes = {
    'math': {
      'numeric_answer',
      'multi_step',
      'table_completion',
      'graph_plotting',
    },
    'science': {
      'numeric_answer',
      'classification',
      'label_diagram',
      'table_completion',
    },
    'english': {'word_bank', 'ordering', 'error_correction', 'listening'},
    'chinese': {'word_bank', 'matching', 'handwriting', 'read_aloud'},
    'other': {'matching', 'ordering', 'classification'},
  };

  final _brief = TextEditingController();
  final _response = TextEditingController();
  bool _external = false;
  (TaskDraft, String)? _exchange;
  bool _copied = false;
  bool _passage = false;
  final _words = TextEditingController();
  final _customCount = TextEditingController();
  final _customCountFocus = FocusNode();
  final _exerciseReferences = <MaterialFile>[];
  final _dictationReferences = <MaterialFile>[];
  final _types = {'single_choice'};
  final _customCounts = <String, int>{};
  final _top = GlobalKey();
  var _subject = 'math';
  late var _grade = widget.grade;
  var _count = 10;
  var _difficulty = 'mixed';
  var _language = 'auto';
  var _distribution = 'balanced';
  var _moreTypes = false;
  var _customTotal = false;
  var _advanced = false;
  var _guidance = false;
  var _shuffle = false;
  var _mode = _ExerciseMode.practice;
  var _minutes = 15;
  var _busy = false;
  var _generating = false;
  var _loadingSettings = true;
  Object? _error;
  HouseholdTask? _draft;

  bool get _canUseSentences =>
      _mode == _ExerciseMode.practice && _subject == 'english';
  bool get _sentences => _types.contains(_sentenceType);
  bool get _chinese => _subject == 'chinese';
  bool get _aiDistribution => _types.length > 1 && _distribution == 'ai';
  String get _prompt => _brief.text.trim();
  int? get _examMinutes => _mode == _ExerciseMode.exam ? _minutes : null;
  List<MaterialFile> get _references => _mode == _ExerciseMode.dictation
      ? _dictationReferences
      : _exerciseReferences;

  @override
  void initState() {
    super.initState();
    _restoreSettings();
  }

  Future<void> _restoreSettings() async {
    final saved = await ref.read(exerciseCreationPreferencesProvider).read();
    if (!mounted) return;
    final labels = exerciseFormatLabels(context)..remove('dictation');
    String option(String key, Iterable<String> values, String fallback) =>
        saved[key] is String && values.contains(saved[key])
        ? saved[key]! as String
        : fallback;
    setState(() {
      _mode = _ExerciseMode.values.asNameMap()[saved['mode']] ?? _mode;
      _subject = option('subject', subjectCodes, _subject);
      _difficulty = option('difficulty', [
        'easy',
        'medium',
        'hard',
        'mixed',
      ], _difficulty);
      _language = option('language', [
        'auto',
        'en',
        'zh-HK',
        'zh-Hans',
      ], _language);
      _distribution = option('distribution', [
        'balanced',
        'ai',
        'custom',
      ], _distribution);
      if (saved['grade'] case final int grade) _grade = grade.clamp(1, 6);
      final legacySentences = saved['mode'] == 'sentences';
      if (legacySentences) _subject = 'english';
      final savedTypes = legacySentences
          ? const [_sentenceType]
          : saved['types'];
      if (savedTypes case final List<Object?> types) {
        _types
          ..clear()
          ..addAll(
            _canUseSentences && types.contains(_sentenceType)
                ? const [_sentenceType]
                : types.whereType<String>().where(labels.containsKey),
          );
      }
      if (saved['count'] case final int count) {
        _count = count.clamp(
          _types.length.clamp(1, maxExerciseQuestions),
          maxExerciseQuestions,
        );
        _customTotal =
            saved['customTotal'] == true || !_presets.contains(_count);
        _customCount.text = '$_count';
      }
      if (saved['customCounts'] case final Map<String, Object?> counts) {
        for (final type in _types) {
          if (counts[type] case final int count
              when count > 0 && count <= maxExerciseQuestions) {
            _customCounts[type] = count;
          }
        }
      }
      if (saved['minutes'] case final int minutes
          when const [5, 10, 15, 20, 30, 45, 60].contains(minutes)) {
        _minutes = minutes;
      }
      _guidance = saved['guidance'] == true;
      _shuffle = saved['shuffle'] == true;
      _advanced = saved['advanced'] == true;
      _moreTypes = saved['moreTypes'] == true;
      if (widget.revision case final revision?) {
        _mode = _ExerciseMode.practice;
        _subject = revision.subject;
        _grade = widget.grade;
        _difficulty = revision.difficulty;
        _count = 5;
        _guidance = true;
        _customTotal = false;
        _types
          ..clear()
          ..add(
            (_canUseSentences && revision.format == _sentenceType) ||
                    labels.containsKey(revision.format)
                ? revision.format!
                : 'single_choice',
          );
        _brief.text = revision.prompt;
      }
      _loadingSettings = false;
    });
  }

  void _updateSettings(VoidCallback change) {
    setState(() {
      change();
      if (_sentences && !_canUseSentences) {
        _types
          ..clear()
          ..add('single_choice');
      }
    });
    ref.read(exerciseCreationPreferencesProvider).write({
      'mode': _mode.name,
      'subject': _subject,
      'grade': _grade,
      'count': _count,
      'difficulty': _difficulty,
      'language': _language,
      'types': _types.toList(),
      'distribution': _distribution,
      'customCounts': _customCounts,
      'customTotal': _customTotal,
      'guidance': _guidance,
      'shuffle': _shuffle,
      'minutes': _minutes,
      'advanced': _advanced,
      'moreTypes': _moreTypes,
    }).ignore();
  }

  @override
  void dispose() {
    _brief.dispose();
    _response.dispose();
    _words.dispose();
    _customCount.dispose();
    _customCountFocus.dispose();
    super.dispose();
  }

  Map<String, int> _counts() {
    if (_types.isEmpty) return {};
    final minimum = {for (final type in _types) type: 1};
    if (_aiDistribution) return minimum;
    final remaining = (_count - _types.length).clamp(0, maxExerciseQuestions);
    return {
      for (final (i, type) in _types.indexed)
        type:
            (_distribution == 'custom' ? _customCounts[type] : null) ??
            1 +
                remaining ~/ _types.length +
                (i < remaining % _types.length ? 1 : 0),
    };
  }

  Future<void> _run(
    Future<void> Function() work, {
    bool generating = false,
  }) async {
    if (_busy) return;
    setState(() {
      _error = null;
      _busy = true;
      _generating = generating;
    });
    try {
      await work();
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _generating = false;
        });
      }
    }
  }

  Future<void> _pickReference(ExerciseReferenceSource source) => _run(() async {
    final count = 6 - _references.length;
    final remaining =
        8 * 1024 * 1024 -
        _references.fold<int>(0, (bytes, file) => bytes + file.bytes.length);
    final files = switch (source) {
      ExerciseReferenceSource.file => await widget.picker.chooseExerciseSources(
        count,
        remaining,
      ),
      ExerciseReferenceSource.photo => await widget.picker.choosePhotos(
        count,
        remaining,
      ),
      ExerciseReferenceSource.camera => [
        ?await widget.picker.captureExerciseSource(limit: remaining),
      ],
    };
    final accepted = <MaterialFile>[];
    for (final file in files) {
      if (!mounted) return;
      final selected =
          _mode == _ExerciseMode.dictation && file.mime.startsWith('image/')
          ? await showDictationPhotoCrop(context, file)
          : file;
      if (selected != null) accepted.add(selected);
    }
    if (accepted.fold<int>(0, (bytes, file) => bytes + file.bytes.length) >
        remaining) {
      throw const IdentityFailure('EXERCISE_ATTACHMENT_LIMIT');
    }
    if (mounted) setState(() => _references.addAll(accepted));
  });

  void _openReference(int index) => showWorkspaceDialog<void>(
    context: context,
    builder: (_) => ExerciseAttachmentPreview(
      file: _references[index],
      commands: widget.commands,
    ),
  );

  void _editCustomCount() {
    if (!_customTotal) {
      final value = '$_count';
      _customCount.value = TextEditingValue(
        text: value,
        selection: TextSelection(baseOffset: 0, extentOffset: value.length),
      );
      _updateSettings(() => _customTotal = true);
    }
    _customCountFocus.requestFocus();
  }

  void _setTypes(Iterable<String> selection) {
    _updateSettings(() {
      _types
        ..clear()
        ..addAll(selection);
      if (_count < _types.length) {
        _count = _types.length;
        _customTotal = !_presets.contains(_count);
        _customCount.text = '$_count';
      }
      _customCounts.clear();
    });
  }

  void _show(HouseholdTask draft) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _draft = draft);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_top.currentContext case final anchor?) {
        Scrollable.ensureVisible(anchor);
      }
    });
  }

  List<DraftAttachment> _encodedReferences() => [
    for (final file in _references)
      DraftAttachment(mime: file.mime, data: base64Encode(file.bytes)),
  ];

  Future<void> _generate(Map<String, int> counts) async {
    final language = _language != 'auto'
        ? _language
        : _chinese ||
              (_subject != 'english' &&
                  Localizations.localeOf(context).languageCode == 'zh')
        ? 'zh-HK'
        : 'en';
    final c = context.copy;
    var queued = false;
    await _run(() async {
      final attachments = _references.isEmpty ? null : _encodedReferences();
      final draft = TaskDraft(
        sentencePractice: _sentences,
        prompt: _prompt.length >= 4 ? _prompt : c.exerciseAttachedBrief,
        avoidQuestion: _external || _sentences
            ? null
            : widget.revision?.original,
        language: _sentences ? 'en' : language,
        subject: _subject,
        grade: _grade,
        difficulty: _difficulty,
        counts: counts,
        questionCount: !_sentences && _aiDistribution ? _count : null,
        guidance: !_sentences && _guidance,
        shuffleOptions: !_sentences && _shuffle,
        examMinutes: _examMinutes,
        attachments: attachments,
        referencesAreNonPersonal: attachments == null ? null : true,
      );
      if (_external) {
        final result = await widget.commands.exercisePrompt(draft);
        if (!mounted) return;
        setState(() {
          _exchange = (draft, result.text);
          _copied = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_top.currentContext case final anchor?) {
            Scrollable.ensureVisible(anchor);
          }
        });
      } else {
        await widget.commands.queueDraft(draft);
        queued = true;
      }
    }, generating: true);
    if (mounted && queued) widget.onQueued();
  }

  Widget? _completionNotifications() {
    final session = widget.commands.session;
    final jobs = ref.watch(exerciseDraftJobsProvider(session)).value;
    if (jobs?.notificationsAvailable != true) return null;
    final push = ref.watch(exercisePushProvider).value;
    if (push == null) return null;
    final preference = exerciseNoticeChoiceProvider(session);
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(context.copy.exerciseNotify),
      value: ref.watch(preference) != null,
      onChanged: _busy
          ? null
          : (enabled) {
              final choice = ref.read(preference.notifier);
              if (enabled != true) {
                choice.disable();
                return;
              }
              final language =
                  Localizations.localeOf(context).languageCode == 'zh'
                  ? 'zh-HK'
                  : 'en';
              _run(() async {
                if (!await choice.enable(push, language) && mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(context.copy.exercisePushUnavailable),
                    ),
                  );
                }
              });
            },
    );
  }

  Future<void> _reviewWords(List<String> words) async {
    final title = _passage ? context.copy.enPassage : context.copy.dictation;
    await _run(() async {
      if (_passage) {
        final paragraphs = _references.isEmpty
            ? <String>[]
            : await widget.commands.readWords(
                DictationReferenceRequest(
                  passage: true,
                  words: const [],
                  attachments: _encodedReferences(),
                  referencesAreNonPersonal: true,
                ),
              );
        if (mounted) {
          final source = [
            if (_words.text.trim().isNotEmpty) _words.text,
            ...paragraphs,
          ].join('\n\n');
          _show(passageDraft(title, source));
        }
        return;
      }
      final entries = _references.isEmpty
          ? words
          : await widget.commands.readWords(
              DictationReferenceRequest(
                words: words,
                attachments: _encodedReferences(),
                referencesAreNonPersonal: true,
              ),
            );
      if (mounted) {
        final language = detectDictationLanguage(entries);
        if (language == DictationLanguage.mixed) {
          throw const IdentityFailure('DICTATION_MIXED_LANGUAGE');
        }
        if (language == null) {
          throw const IdentityFailure('DICTATION_REFERENCE_EMPTY');
        }
        _show(
          HouseholdTask(
            title: title,
            kind: 'dictation',
            patterns: language == DictationLanguage.english,
            subject: language.name,
            language: language == DictationLanguage.chinese ? 'zh-HK' : 'en',
            words: entries,
          ),
        );
      }
    }, generating: _references.isNotEmpty);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    if (_loadingSettings) return const LoadingSkeleton.form();
    if (_draft case final draft?) {
      return Column(
        key: _top,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          TaskEditor(
            commands: widget.commands,
            task: draft,
            exitGuard: widget.exitGuard,
            onSaved: widget.onSaved,
            onBusyChanged: (busy) => setState(() => _busy = busy),
          ),
        ],
      );
    }

    if (_exchange case (final request, final text)) {
      return _importForm(context, request, text);
    }
    return PopScope(
      key: _top,
      canPop: !_busy,
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(c.activityType, style: context.type.titleMedium),
            LayoutBuilder(
              builder: (context, constraints) {
                final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
                final columns = constraints.maxWidth >= 255 * scale ? 3 : 1;
                final gap = constraints.maxWidth < 300 * scale ? 4.0 : 8.0;
                return Wrap(
                  spacing: gap,
                  runSpacing: 8,
                  children: [
                    for (final (mode, label, icon) in [
                      (
                        _ExerciseMode.practice,
                        c.practice,
                        Icons.edit_note_outlined,
                      ),
                      (
                        _ExerciseMode.exam,
                        c.exerciseExamPaper,
                        Icons.timer_outlined,
                      ),
                      (
                        _ExerciseMode.dictation,
                        c.dictation,
                        Icons.hearing_outlined,
                      ),
                    ])
                      SizedBox(
                        width:
                            (constraints.maxWidth - gap * (columns - 1)) /
                            columns,
                        child: ChoiceChip(
                          labelPadding: EdgeInsets.zero,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          showCheckmark: false,
                          selected: mode == _mode,
                          label: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 4,
                              children: [
                                Icon(
                                  mode == _mode ? Icons.check_circle : icon,
                                  color: mode == _mode
                                      ? context.color.primary
                                      : context.color.onSurfaceVariant,
                                ),
                                Text(label, textAlign: TextAlign.center),
                              ],
                            ),
                          ),
                          onSelected: _busy
                              ? null
                              : (_) => _updateSettings(() {
                                  _mode = mode;
                                  _error = null;
                                }),
                        ),
                      ),
                  ],
                );
              },
            ),
            const Divider(),
            if (_mode == _ExerciseMode.dictation)
              _dictationForm(context)
            else ...[
              _choices(
                null,
                _external,
                {false: c.aiInternal, true: c.aiExternal},
                (value) {
                  _external = value;
                  _error = null;
                },
              ),
              LayoutBuilder(
                builder: (context, constraints) =>
                    _practiceForm(context, constraints.maxWidth),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _importForm(BuildContext context, TaskDraft request, String text) {
    final c = context.copy;
    return PopScope(
      key: _top,
      canPop: !_busy,
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SectionTitle(c.aiExternal),
                TextButton.icon(
                  icon: const Icon(Icons.tune),
                  label: Text(c.activityType),
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                          _exchange = null;
                          _error = null;
                        }),
                ),
              ],
            ),
            Text(c.aiPrivacy),
            ExpansionTile(
              key: const PageStorageKey('exercise-prompt-preview'),
              title: Text(c.aiPreview),
              tilePadding: EdgeInsets.zero,
              children: [SelectableText(text)],
            ),
            OutlinedButton.icon(
              icon: Icon(_copied ? Icons.check : Icons.copy),
              label: Text(_copied ? c.aiCopied : c.aiCopy),
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      await Clipboard.setData(ClipboardData(text: text));
                      if (mounted) setState(() => _copied = true);
                    }),
            ),
            TextField(
              controller: _response,
              enabled: !_busy,
              minLines: 5,
              maxLines: 12,
              maxLength: 200000,
              autocorrect: false,
              enableSuggestions: false,
              smartDashesType: SmartDashesType.disabled,
              smartQuotesType: SmartQuotesType.disabled,
              decoration: InputDecoration(
                labelText: c.aiPaste,
                alignLabelWithHint: true,
                counterText: '',
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
            if (_error case final error?)
              if (error is IdentityFailure &&
                  error.code == 'PRACTICE_INVALID_QUESTIONS')
                Semantics(
                  liveRegion: true,
                  child: Text(
                    c.aiInvalid,
                    style: TextStyle(color: context.color.error),
                  ),
                )
              else
                PracticeSetError(error: error),
            FilledButton.icon(
              label: Text(c.aiReview),
              icon: _busy
                  ? const ActionSpinner()
                  : const Icon(Icons.fact_check_outlined),
              onPressed: _busy || _response.text.trim().length < 2
                  ? null
                  : () => _run(() async {
                      final result = await widget.commands.importExercise(
                        request,
                        _response.text.trim(),
                      );
                      if (mounted) _show(result);
                    }),
            ),
          ],
        ),
      ),
    );
  }

  Widget _composer(
    BuildContext context, {
    bool dictation = false,
    DictationLanguage? language,
  }) {
    final c = context.copy;
    final title = dictation
        ? (_passage ? c.enPassage : c.dictationWords)
        : c.exercisePrompt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        TextField(
          key: ValueKey(dictation ? 'dictation-prompt' : 'exercise-prompt'),
          controller: dictation ? _words : _brief,
          enabled: !_busy,
          minLines: dictation ? 5 : 3,
          maxLines: 10,
          maxLength: dictation
              ? (_passage ? null : maxExerciseQuestions * 161)
              : 600,
          textCapitalization: dictation
              ? TextCapitalization.none
              : TextCapitalization.sentences,
          style: dictation && language == DictationLanguage.chinese
              ? chineseDictationStyle(context.type.titleMedium)
              : null,
          onChanged: (_) => setState(() => _error = null),
          decoration: InputDecoration(
            labelText: title,
            hintText: dictation && _passage
                ? c.enPaste
                : dictation
                ? language == null || language == DictationLanguage.mixed
                      ? c.dictationWordsAutoHint
                      : c.dictationWordsHint(dictationEntryLimit(language.name))
                : _sentences
                ? c.enSentenceBrief
                : c.exercisePromptExample,
            filled: true,
            fillColor: context.color.surface,
            counterText: '',
          ),
        ),
        if (dictation || !_external || _references.isNotEmpty)
          ExerciseReferences(
            files: _references,
            enabled: !_busy,
            choose: _pickReference,
            open: _openReference,
            remove: (index) => setState(() => _references.removeAt(index)),
          ),
      ],
    );
  }

  Widget _dictationForm(BuildContext context) {
    final c = context.copy;
    final words = wordLines(_words.text);
    final language = detectDictationLanguage(words);
    final inputError = _passage
        ? language == DictationLanguage.chinese ||
                  language == DictationLanguage.mixed
              ? c.dictationMixedLanguage
              : null
        : dictationInputError(context, words, language);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final (value, label) in [
              (false, c.dictationWords),
              (true, c.enPassage),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _passage == value,
                onSelected: _busy
                    ? null
                    : (_) => setState(() {
                        _passage = value;
                        _error = null;
                      }),
              ),
          ],
        ),
        DictationLanguageLabel(language: language),
        _composer(context, dictation: true, language: language),
        if (!_passage && words.length > maxExerciseQuestions)
          Text(
            c.exerciseCountRange(maxExerciseQuestions),
            style: TextStyle(color: context.color.error),
          ),
        if (inputError != null)
          Semantics(
            liveRegion: true,
            child: Text(
              inputError,
              style: TextStyle(color: context.color.error),
            ),
          ),
        _button(
          context,
          label: _generating
              ? c.dictationReading
              : _passage
              ? c.enReviewChunks
              : c.dictationReviewWords,
          icon: Icons.fact_check_outlined,
          submit:
              inputError == null &&
                  (_passage || words.length <= maxExerciseQuestions) &&
                  (words.isNotEmpty || _references.isNotEmpty)
              ? () => _reviewWords(words)
              : null,
        ),
      ],
    );
  }

  Widget _practiceForm(BuildContext context, double width) {
    final c = context.copy;
    final labels = exerciseFormatLabels(context)..remove('dictation');
    final minutes = _examMinutes;
    final counts = _sentences ? {'short_answer': _count} : _counts();
    final total = counts.values.fold(0, (a, b) => a + b);
    final validTotal = _count >= 1 && _count <= maxExerciseQuestions;
    final valid =
        _types.isNotEmpty &&
        validTotal &&
        (_aiDistribution ? total <= _count : total == _count) &&
        counts.values.every((count) => count > 0);
    final difficulty = {
      'easy': c.exerciseEasy,
      'medium': c.exerciseMedium,
      'hard': c.exerciseHard,
      'mixed': c.exerciseMixed,
    };
    final subject = _choices(c.hwSubject, _subject, {
      for (final value in subjectCodes) value: subjectLabel(context, value),
    }, (value) => _subject = value);
    final grade = _choices(c.identityGrade, _grade, {
      for (var value = 1; value <= 6; value++) value: c.exercisePrimary(value),
    }, (value) => _grade = value);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        _composer(context),
        if (width >= 730)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Expanded(flex: 3, child: subject),
              Expanded(flex: 2, child: grade),
            ],
          )
        else ...[
          subject,
          grade,
        ],
        _typeChoices(context, labels),
        if (_sentences) Text(c.enProduction, style: context.type.bodyMedium),
        _group(c.exerciseQuestionCount, [
          for (final n in _presets)
            ChoiceChip(
              label: Text('$n'),
              labelPadding: const EdgeInsets.symmetric(horizontal: 4),
              showCheckmark: false,
              selected: !_customTotal && _count == n,
              onSelected: _busy
                  ? null
                  : (_) => _updateSettings(() {
                      _customTotal = false;
                      _count = n;
                      _customCounts.clear();
                    }),
            ),
          _customCountChip(context),
        ]),
        _choices(
          c.exerciseDifficulty,
          _difficulty,
          difficulty,
          (value) => _difficulty = value,
        ),
        if (!_sentences)
          ExpansionTile(
            key: const PageStorageKey('exercise-settings'),
            initiallyExpanded: _advanced,
            onExpansionChanged: (value) =>
                _updateSettings(() => _advanced = value),
            leading: const Icon(Icons.tune),
            title: Text(c.exerciseAdvanced),
            subtitle: !_advanced && minutes != null
                ? Text(c.timedPaperMinutes(minutes))
                : null,
            tilePadding: EdgeInsets.zero,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  _choices(c.exerciseLanguage, _language, {
                    'auto': c.exerciseAutomatic,
                    'en': 'English',
                    'zh-HK': c.exerciseTraditional,
                    'zh-Hans': c.exerciseSimplified,
                  }, (value) => _language = value),
                  if (_types.length > 1) ...[
                    _choices(c.exerciseDistribution, _distribution, {
                      'balanced': c.exerciseBalanced,
                      'ai': c.exerciseAiDistribution,
                      'custom': c.exerciseCustomCounts,
                    }, (value) => _distribution = value),
                    if (_distribution == 'custom')
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final entry in counts.entries)
                            KeyedSubtree(
                              key: ValueKey((entry.key, _count, _subject)),
                              child: _number(
                                labels[entry.key]!,
                                entry.value,
                                (n) => _customCounts[entry.key] = n,
                              ),
                            ),
                        ],
                      ),
                  ],
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(c.exerciseGuidance),
                    value: _guidance,
                    onChanged: _busy
                        ? null
                        : (value) => _updateSettings(() => _guidance = value),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(c.exerciseShuffle),
                    value: _shuffle,
                    onChanged: _busy
                        ? null
                        : (value) => _updateSettings(() => _shuffle = value),
                  ),
                  if (minutes != null)
                    _choices(c.exerciseDuration, minutes, {
                      for (final n in [5, 10, 15, 20, 30, 45, 60]) n: '$n',
                    }, (value) => _minutes = value),
                ],
              ),
            ],
          ),
        if (!valid)
          Text(
            _types.isEmpty
                ? c.exerciseSelectQuestionType
                : !validTotal
                ? c.exerciseCountRange(maxExerciseQuestions)
                : c.exerciseDistributionError,
            style: TextStyle(color: context.color.error),
          ),
        const Divider(height: 1),
        if (!_external) ?_completionNotifications(),
        if (_external && _references.isNotEmpty) Text(c.aiNoFiles),
        _button(
          context,
          label: _external
              ? c.aiPrepare
              : _generating
              ? c.exerciseQueueing
              : c.exerciseGenerate,
          icon: _external ? Icons.copy_outlined : Icons.auto_awesome_outlined,
          submit:
              valid &&
                  (!_external || _references.isEmpty) &&
                  (_prompt.length >= 4 || _references.isNotEmpty)
              ? () => _generate(counts)
              : null,
        ),
      ],
    );
  }

  Widget _typeChoices(BuildContext context, Map<String, String> labels) {
    final c = context.copy;
    final recommended = {..._coreTypes, ...?_subjectTypes[_subject], ..._types};
    final visible = [
      ...labels.keys.where(recommended.contains),
      if (_moreTypes)
        ...labels.keys.where((type) => !recommended.contains(type)),
    ];
    final allSelected = visible.every(_types.contains);
    final canToggleMore = labels.keys.any((key) => !recommended.contains(key));
    return _group(
      c.exerciseQuestionTypes,
      [
        for (final type in [if (_canUseSentences) _sentenceType, ...visible])
          FilterChip(
            label: Text(type == _sentenceType ? c.enPack : labels[type]!),
            labelPadding: const EdgeInsets.symmetric(horizontal: 4),
            selected: _types.contains(type),
            onSelected: _busy
                ? null
                : (selected) {
                    final types = <String>{
                      if (!_sentences && type != _sentenceType) ..._types,
                    };
                    if (selected) {
                      types.add(type);
                    } else {
                      types.remove(type);
                    }
                    _setTypes(types);
                  },
          ),
        if (canToggleMore)
          ActionChip(
            avatar: Icon(
              _moreTypes ? Icons.expand_less : Icons.expand_more,
              size: 18,
            ),
            label: Text(
              _moreTypes ? c.exerciseFewerTypes : c.exerciseMoreTypes,
            ),
            labelPadding: const EdgeInsets.symmetric(horizontal: 4),
            onPressed: _busy
                ? null
                : () => _updateSettings(() => _moreTypes = !_moreTypes),
          ),
      ],
      action: IntrinsicWidth(
        child: CheckboxListTile(
          value: allSelected,
          title: Text(
            _canUseSentences ? c.exerciseSelectStandard : c.exerciseSelectAll,
            style: context.type.labelLarge,
          ),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          onChanged: _busy
              ? null
              : (selected) => _setTypes(selected == true ? visible : const []),
        ),
      ),
    );
  }

  Widget _button(
    BuildContext context, {
    required String label,
    required IconData icon,
    VoidCallback? submit,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      if (_error case final error?) PracticeSetError(error: error),
      FilledButton.icon(
        onPressed: _busy ? null : submit,
        icon: _busy ? const ActionSpinner() : Icon(icon),
        label: Text(label),
      ),
    ],
  );

  Widget _group(String? label, List<Widget> choices, {Widget? action}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          if (label != null)
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(label, style: context.type.titleSmall),
                ?action,
              ],
            ),
          Wrap(spacing: 6, runSpacing: 2, children: choices),
        ],
      );

  Widget _customCountChip(BuildContext context) => CustomNumberChip(
    selected: _customTotal,
    enabled: !_busy,
    label: context.copy.exerciseQuestionCount,
    controller: _customCount,
    focus: _customCountFocus,
    inputKey: const ValueKey('exercise-custom-count'),
    onSelect: _editCustomCount,
    onChanged: (value) => _updateSettings(() {
      _count = int.tryParse(value) ?? 0;
      _customCounts.clear();
    }),
  );

  Widget _choices<T>(
    String? label,
    T current,
    Map<T, String> values,
    ValueChanged<T> change,
  ) => _group(label, [
    for (final entry in values.entries)
      ChoiceChip(
        label: Text(entry.value),
        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
        showCheckmark: false,
        selected: current == entry.key,
        onSelected: _busy
            ? null
            : (chosen) {
                if (chosen) _updateSettings(() => change(entry.key));
              },
      ),
  ]);

  Widget _number(String label, int value, ValueChanged<int> change) => SizedBox(
    width: 178 * MediaQuery.textScalerOf(context).scale(16) / 16,
    child: TextFormField(
      initialValue: value > 0 ? '$value' : '',
      enabled: !_busy,
      keyboardType: TextInputType.number,
      maxLength: 2,
      decoration: InputDecoration(labelText: label, counterText: ''),
      onChanged: (value) =>
          _updateSettings(() => change(int.tryParse(value) ?? 0)),
    ),
  );
}
