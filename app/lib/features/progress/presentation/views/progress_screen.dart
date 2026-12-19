import 'package:ai_tutor/features/settings/presentation/views/parent_child_panel.dart';
import 'package:ai_tutor/core/navigation/workspace_screen.dart';

import 'progress_report.dart';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../view_models/progress_view_models.dart';

import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_audio.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_answers.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_question_view.dart';
import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';
import 'package:ai_tutor/features/progress/data/models/progress_contract.dart';
import 'package:ai_tutor/features/tasks/presentation/views/english_history.dart';
import 'package:ai_tutor/features/tasks/data/models/task_models.dart';

String _outcome(BuildContext context, PracticeOutcome value) => switch (value) {
  PracticeOutcome.correct => context.copy.correct,
  PracticeOutcome.incorrect => context.copy.practiceIncorrect,
  PracticeOutcome.partial => context.copy.practicePartial,
  PracticeOutcome.unassessed => context.copy.progressUnscored,
};

Widget _assessment(BuildContext context, PracticeOutcome value) {
  final (icon, color) = switch (value) {
    PracticeOutcome.correct => (
      Icons.check_circle_outline,
      successColor(context),
    ),
    PracticeOutcome.incorrect => (Icons.cancel_outlined, context.color.error),
    PracticeOutcome.partial => (Icons.adjust, context.color.primary),
    PracticeOutcome.unassessed => (
      Icons.pending_outlined,
      context.color.onSurfaceVariant,
    ),
  };
  return Tooltip(
    message: _outcome(context, value),
    child: Icon(icon, color: color, size: 26),
  );
}

String _answeredAt(BuildContext context, DateTime submitted) {
  final material = MaterialLocalizations.of(context);
  final time = material.formatTimeOfDay(
    TimeOfDay.fromDateTime(submitted),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return '${material.formatShortDate(submitted)} · $time';
}

String _recordedAnswer(BuildContext context, EvidenceEntry e) =>
    switch (e.mode) {
      'paper' => context.copy.progressPaperAnswer,
      'audio_skip' => context.copy.progressSkippedAnswer,
      _ => e.answer,
    };

class FamilyProgress extends StatelessWidget {
  const FamilyProgress({
    super.key,
    required this.session,
    this.initialPeriod = ReportPeriod.today,
  });
  final IdentitySession session;
  final ReportPeriod initialPeriod;
  @override
  Widget build(BuildContext context) => ParentChildPanel(
    session: session,
    content: (selected) => ProgressOverview(
      key: ValueKey((selected.id, initialPeriod)),
      session: session,
      child: selected.id,
      grade: selected.grade,
      parent: true,
      initialPeriod: initialPeriod,
    ),
  );
}

String progressDetailTitle(BuildContext context, Map<String, String> query) =>
    switch (query['kind']) {
      'answers' => context.copy.progressEvidence,
      'accuracy' =>
        query['title'] ??
            (query['subject'] == null
                ? context.copy.statsIndependent
                : subjectLabel(context, query['subject']!)),
      'reviews' =>
        query['subject'] == null
            ? context.copy.reviewStat
            : subjectLabel(context, query['subject']!),
      'usage' => context.copy.focusToday,
      'task' => query['title'] ?? context.copy.progressEvidence,
      'mistakes' => context.copy.progressMistakes,
      _ => context.copy.exerciseProgress,
    };

class _QuestionContent extends StatelessWidget {
  const _QuestionContent(
    this.question, {
    required this.subject,
    this.number,
    this.trailing,
    this.footer,
  });

  final PracticeQuestion question;
  final String subject;
  final int? number;
  final Widget? trailing;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      PracticeMetadata(
        subject: subjectLabel(context, question.subject ?? subject),
        question: question,
        number: number,
        trailing: trailing,
      ),
      PracticeQuestionView(question: question),
      ?footer,
    ],
  );
}

class DueQuestionList extends ConsumerWidget {
  const DueQuestionList({
    super.key,
    required this.session,
    required this.child,
    required this.subject,
  });
  final IdentitySession session;
  final String child, subject;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final language = Localizations.localeOf(context).languageCode == 'zh'
        ? 'zh-HK'
        : 'en';
    final provider = dueQuestionsProvider(session, child, subject, language);
    return ref
        .watch(provider)
        .when(
          loading: () => const LoadingSkeleton.question(),
          error: (error, _) => IdentityLoadError(
            error: error,
            retry: () => ref.invalidate(provider),
          ),
          data: (questions) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              LearnerLabel(session: session, child: child),
              if (questions.isEmpty)
                Panel(child: Text(context.copy.reviewEmpty)),
              for (final question in questions)
                Panel(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 14,
                  ),
                  child: _QuestionContent(
                    question,
                    subject: subject,
                    footer: question.voices.isEmpty
                        ? null
                        : PracticeAudio(
                            key: ValueKey(question.id),
                            voices: question.voices,
                            load: (voice) => ref
                                .read(provider.notifier)
                                .audio(question.id, voice),
                          ),
                  ),
                ),
            ],
          ),
        );
  }
}

class ChildProgress extends HookConsumerWidget {
  const ChildProgress({
    super.key,
    required this.session,
    required this.child,
    this.parent = false,
    this.detail,
    this.task,
    this.subject,
    this.period,
    this.date,
    this.grade,
    this.practiceSkill,
    this.practiceDifficulty,
  });
  final IdentitySession session;
  final String child;
  final bool parent;
  final String? detail, task, subject, date;
  final ReportPeriod? period;
  final int? grade;
  final String? practiceSkill, practiceDifficulty;

  void _go(BuildContext context, String kind, {String? task, String? title}) =>
      context.push(
        Uri(
          path: WorkspaceScreen.progressDetail.path,
          queryParameters: {
            'child': child,
            'kind': kind,
            'task': ?task,
            'period': ?period?.name,
            'date': ?date,
            'title': ?title,
            if (grade != null) 'grade': '$grade',
          },
        ).toString(),
      );

  Future<void> _open(
    BuildContext context,
    EvidenceEntry entry,
    ChildProgressViewModel model,
  ) async {
    final saved = await showWorkspaceDialog<Object>(
      context: context,
      maxWidth: 720,
      builder: (_) =>
          _EvidenceDialog(entry: entry, session: session, child: child),
    );
    if (!context.mounted) return;
    if (saved is RevisionSeed) {
      _revise(context, saved);
      return;
    }
    if (saved is bool) model.refresh();
    if (saved == true) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.copy.progressSaved)));
    }
  }

  void _revise(BuildContext context, RevisionSeed seed) => context.push(
    Uri(
      path: WorkspaceScreen.exercise.path,
      queryParameters: {if (grade != null) 'grade': '$grade'},
    ).toString(),
    extra: seed,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final language = Localizations.localeOf(context).languageCode == 'zh'
        ? 'zh-HK'
        : 'en';
    final filter = useState<PracticeOutcome?>(null);
    ChildProgressViewModelProvider providerFor(PracticeOutcome? outcome) =>
        childProgressViewModelProvider(
          session,
          child,
          language,
          parent,
          task: detail == 'task' || detail == 'accuracy' ? task : null,
          independent: detail == 'accuracy',
          subject: subject,
          period: period,
          date: date,
          outcome: detail == 'mistakes' ? PracticeOutcome.incorrect : outcome,
        );
    final all = ref.watch(providerFor(null)).value?.evidence.firstOrNull;
    final count = (
      all: all?.taskAnswers ?? 0,
      correct: all?.taskCorrect ?? 0,
      wrong: all?.taskWrong ?? 0,
    );
    final selected = switch (filter.value) {
      PracticeOutcome.correct when count.correct > 0 => filter.value,
      PracticeOutcome.incorrect when count.wrong > 0 => filter.value,
      _ => null,
    };
    final provider = providerFor(selected);
    final model = ref.read(provider.notifier);
    return ref
        .watch(provider)
        .when(
          loading: () => const LoadingSkeleton.rows(),
          error: (error, _) =>
              IdentityLoadError(error: error, retry: model.refresh),
          data: (report) {
            final c = context.copy;
            final groups = <String, EvidenceEntry>{};
            if (detail == 'answers') {
              for (final entry in report.evidence) {
                groups.putIfAbsent(
                  entry.taskId ?? 'subject:${entry.subject}',
                  () => entry,
                );
              }
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: detail == 'accuracy' ? 12 : 8,
              children: [
                if (parent && detail != 'answers')
                  LearnerLabel(session: session, child: child),
                if (parent && detail == 'answers')
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      Text(c.recentAnswers, style: context.type.titleMedium),
                      Wrap(
                        spacing: 4,
                        children: [
                          TextButton(
                            onPressed: () async {
                              final seed = await showEnglishHistory(
                                context,
                                session,
                                child,
                              );
                              if (seed != null && context.mounted) {
                                _revise(context, seed);
                              }
                            },
                            child: Text(c.enHistory),
                          ),
                          TextButton(
                            onPressed: () => _go(context, 'mistakes'),
                            child: Text(c.progressMistakes),
                          ),
                        ],
                      ),
                    ],
                  ),
                if (practiceSkill case final skill?
                    when parent && subject != null)
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton.icon(
                      onPressed: () => _revise(context, (
                        subject: subject!,
                        prompt: c.progressPracticeSkill(skill),
                        difficulty: practiceDifficulty ?? 'mixed',
                        original: null,
                        format: null,
                      )),
                      icon: const Icon(Icons.auto_awesome_outlined),
                      label: Text(c.progressCreateRevision),
                    ),
                  ),
                if (detail == 'answers') ...[
                  if (groups.isNotEmpty)
                    Panel(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          for (final group in groups.entries) ...[
                            if (group.key != groups.keys.first)
                              const Divider(height: 1),
                            ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 4,
                              ),
                              leading: IconTile.subject(
                                context,
                                group.value.subject,
                              ),
                              title: Text(
                                group.value.taskTitle ??
                                    subjectLabel(context, group.value.subject),
                                style: context.type.titleMedium,
                              ),
                              subtitle: Text(
                                [
                                  MaterialLocalizations.of(context)
                                      .formatShortDate(group.value.submitted),
                                  if (group.value.taskAnswers > 0)
                                    c.practicePartsCorrect(
                                      group.value.taskCorrect,
                                      group.value.taskAnswers,
                                    ),
                                ].join(' · '),
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => _go(
                                context,
                                'task',
                                task: group.key,
                                title:
                                    group.value.taskTitle ??
                                    subjectLabel(context, group.value.subject),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
                if (report.evidence.isEmpty)
                  EmptyPanel(Icons.edit_note_outlined, c.progressNoAnswers),
                if (['task', 'accuracy'].contains(detail) && parent) ...[
                  if (count.all > 0)
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final (outcome, label, total) in [
                          (null, c.reportAll, count.all),
                          (PracticeOutcome.correct, c.correct, count.correct),
                          (
                            PracticeOutcome.incorrect,
                            c.reportWrong,
                            count.wrong,
                          ),
                        ])
                          if (total > 0)
                            ChoiceChip(
                              label: Text('$label · $total'),
                              selected: selected == outcome,
                              showCheckmark: false,
                              onSelected: (_) => filter.value = outcome,
                            ),
                      ],
                    ),
                  for (final (index, entry) in report.evidence.indexed)
                    Panel(
                      padding: EdgeInsets.zero,
                      child: InkWell(
                        onTap: () => _open(context, entry, model),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: detail == 'accuracy' ? 14 : 10,
                          ),
                          child: _QuestionContent(
                            entry.item,
                            subject: entry.subject,
                            number: index + 1,
                            trailing: _assessment(context, entry.outcome),
                            footer: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 4,
                              children: [
                                if (entry.voices.isNotEmpty)
                                  PracticeAudio(
                                    key: ValueKey(entry.id),
                                    voices: entry.voices,
                                    load: (voice) => ref
                                        .read(
                                          evidenceViewModelProvider(
                                            session,
                                            child,
                                            entry.id,
                                          ).notifier,
                                        )
                                        .audio(voice),
                                  ),
                                Text(
                                  _answeredAt(context, entry.submitted),
                                  style: context.type.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
                if (detail != null &&
                    ['answers', 'task', 'accuracy'].contains(detail)) ...[
                  if (report.more)
                    TextButton(
                      onPressed: report.paging ? null : model.loadEarlier,
                      child: Text(c.progressMore),
                    ),
                  if (report.pageError case final error?)
                    Text(identityMessage(context, error)),
                ],
              ],
            );
          },
        );
  }
}

class _EvidenceDialog extends ConsumerStatefulWidget {
  const _EvidenceDialog({
    required this.entry,
    required this.session,
    required this.child,
  });
  final EvidenceEntry entry;
  final String child;
  final IdentitySession session;
  @override
  ConsumerState<_EvidenceDialog> createState() => _EvidenceDialogState();
}

class _EvidenceDialogState extends ConsumerState<_EvidenceDialog> {
  final _form = GlobalKey<FormState>();
  final _assessmentField = GlobalKey();
  final _reason = TextEditingController();
  final _marks = TextEditingController();
  late final _answer = TextEditingController(text: widget.entry.response);
  late PracticeOutcome _selected = widget.entry.outcome;
  bool _editing = false;

  EvidenceViewModelProvider get _provider =>
      evidenceViewModelProvider(widget.session, widget.child, widget.entry.id);
  @override
  void dispose() {
    _reason.dispose();
    _marks.dispose();
    _answer.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final saved = await ref
        .read(_provider.notifier)
        .correct(
          widget.entry,
          _selected,
          _reason.text.trim(),
          earnedMarks: _selected == PracticeOutcome.partial
              ? double.tryParse(_marks.text.trim().replaceAll(',', '.'))
              : null,
        );
    if (saved && mounted) Navigator.pop(context, true);
  }

  void _edit() {
    final e = widget.entry;
    if (e.earnedMarks != null && e.outcome == PracticeOutcome.partial) {
      _marks.text = '${e.earnedMarks}';
    } else if (e.aiSuggestion == AISuggestion.partial && e.aiCriteria != null) {
      _selected = PracticeOutcome.partial;
      _marks.text =
          '${e.aiCriteria!.fold(0, (sum, criterion) => sum + criterion.marks)}';
    }
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final field = _assessmentField.currentContext;
      if (field != null) Scrollable.ensureVisible(field, alignment: 0.3);
    });
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.copy, e = widget.entry;
    final result = PracticeResult(
      outcome: e.outcome,
      responseMode: e.mode,
      attemptKind: e.kind,
      response: e.response,
      aiSuggestion: e.aiSuggestion,
      aiCriteria: e.aiCriteria,
      earnedMarks: e.earnedMarks,
      recognitionText: e.recognitionText,
      recognitionConfidence: e.recognitionConfidence,
      feedback: e.feedback,
    );
    final reference = e.solution
        .where((step) => step != e.feedback?.explanation)
        .toList();
    final state = ref.watch(_provider);
    final model = ref.read(_provider.notifier);
    final busy = state.busy;
    final material = MaterialLocalizations.of(context);
    return SheetPanel(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_editing ? copy.progressCorrect : copy.progressAnswerReview),
          LearnerLabel(session: widget.session, child: widget.child),
        ],
      ),
      content: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            PracticeMetadata(
              subject: subjectLabel(context, e.subject),
              question: e.item,
              trailing: Text(
                _answeredAt(context, e.submitted),
                style: context.type.bodySmall,
              ),
            ),
            PracticeQuestionView(
              question: e.item,
              controller: _answer,
              responseLabel: copy.progressResponse,
              selection: e.mode == 'typed' ? e.response : null,
              submitted: true,
              result: result,
              panelPrompt: practicePromptPanel(context, e.item),
              audio: e.item.voices.isEmpty
                  ? null
                  : PracticeAudio(
                      voices: e.item.voices,
                      unavailableMessage: copy.progressAudioUnavailable,
                      load: model.audio,
                    ),
              responseStatus: e.mode == 'typed'
                  ? null
                  : StatusLabel(
                      _recordedAnswer(context, e),
                      e.mode == 'paper'
                          ? Icons.edit_note
                          : Icons.volume_off_outlined,
                    ),
            ),
            PracticeFeedback(
              result: result,
              question: e.item,
              selection: e.response,
              maxMarks: e.maxMarks,
            ),
            if (reference.isNotEmpty)
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(
                      copy.progressReference,
                      style: context.type.labelLarge,
                    ),
                    for (final step in reference) Text(step),
                  ],
                ),
              ),
            if (e.reason case final reason?)
              Text(
                '${copy.progressRevision(e.revision)} · $reason',
                style: context.type.bodySmall,
              ),
            if (e.primarySkill case final skill?) MetadataBadge(skill),
            if (e.lastReviewedAt case final last?)
              Text(
                '${copy.progressReviewCount(e.reviewAttempts)} · ${_answeredAt(context, last.toLocal())}',
                style: context.type.bodySmall,
              ),
            if (e.nextReviewAt case final next?)
              Text(
                copy.progressNextReview(_answeredAt(context, next.toLocal())),
                style: context.type.bodySmall,
              ),
            if (_editing) ...[
              const Divider(height: 1),
              DropdownButtonFormField<PracticeOutcome>(
                key: _assessmentField,
                initialValue: _selected,
                decoration: InputDecoration(labelText: copy.progressOutcome),
                items: [
                  for (final value in PracticeOutcome.values)
                    DropdownMenuItem(
                      value: value,
                      child: Text(_outcome(context, value)),
                    ),
                ],
                onChanged: busy ? null : (v) => setState(() => _selected = v!),
              ),
              if (_selected == PracticeOutcome.partial && e.maxMarks != null)
                TextFormField(
                  controller: _marks,
                  enabled: !busy,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: copy.exercisePartialMarks(e.maxMarks!),
                  ),
                  validator: (value) {
                    final raw = value?.trim().replaceAll(',', '.') ?? '';
                    final score = double.tryParse(raw);
                    return score == null ||
                            score <= 0 ||
                            score >= e.maxMarks! ||
                            !RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(raw)
                        ? copy.practiceCheckFields
                        : null;
                  },
                ),
              TextFormField(
                controller: _reason,
                maxLength: 250,
                maxLines: 2,
                enabled: !busy,
                decoration: InputDecoration(labelText: copy.progressReason),
                validator: (v) => v == null || v.trim().isEmpty
                    ? copy.progressRequired
                    : null,
              ),
            ],
            if (state.error case final error?)
              Text(
                identityMessage(context, error),
                style: TextStyle(color: context.color.error),
              ),
          ],
        ),
      ),
      actions: [
        if (!_editing &&
            (e.outcome == PracticeOutcome.incorrect ||
                e.outcome == PracticeOutcome.partial))
          TextButton.icon(
            icon: const Icon(Icons.auto_awesome_outlined),
            onPressed: busy
                ? null
                : () {
                    final original = e.question.split('\n\n').last;
                    final example = original.runes
                        .take(360)
                        .map(String.fromCharCode)
                        .join();
                    final RevisionSeed seed = (
                      subject: e.subject,
                      prompt: e.primarySkill == null
                          ? copy.progressPracticeQuestion(example)
                          : copy.progressPracticeSkill(e.primarySkill!),
                      original:
                          e.item.format == AnswerFormat.dictation ||
                              original.length > 500 ||
                              original.length < 4
                          ? null
                          : original,
                      difficulty: 'easy',
                      format: e.item.typeCode,
                    );
                    Navigator.pop(context, seed);
                  },
            label: Text(copy.progressCreateRevision),
          ),
        TextButton(
          onPressed: busy
              ? null
              : () => Navigator.pop(context, state.conflict ? false : null),
          child: Text(material.closeButtonLabel),
        ),
        if (!state.conflict)
          FilledButton(
            onPressed: busy ? null : (_editing ? _save : _edit),
            child: ActionLabel(
              _editing ? copy.progressSave : copy.progressCorrect,
              busy: busy,
            ),
          ),
      ],
    );
  }
}
