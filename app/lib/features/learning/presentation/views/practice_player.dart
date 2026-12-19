import 'dart:async';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/core/ui/question_navigator.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:ai_tutor/features/tasks/presentation/views/exercise_exit_guard.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/practice_contract.dart';
import '../view_models/practice_view_model.dart';
import 'exam_controls.dart';
import 'practice_answers.dart';
import 'practice_audio.dart';
import 'practice_layout.dart';
import 'practice_question_view.dart';

class PracticePlayer extends HookConsumerWidget {
  const PracticePlayer({
    super.key,
    required this.session,
    required this.childId,
    required this.onFinish,
    this.deck = PracticeDeck.maths,
    this.assignment,
    this.exitGuard,
  });

  final IdentitySession session;
  final String childId;
  final VoidCallback onFinish;
  final PracticeDeck deck;
  final AssignedSet? assignment;
  final ExerciseExitGuard? exitGuard;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final language = Localizations.localeOf(context).languageCode == 'zh'
        ? 'zh-HK'
        : 'en';
    final provider = practiceViewModelProvider(
      session,
      childId,
      deck,
      assignment: assignment,
    );
    final view = ref.watch(provider);
    final model = ref.read(provider.notifier);
    useEffect(() {
      Future<bool> leave() async {
        if (session.actor?.childId != childId || await model.flushDraft()) {
          return true;
        }
        if (!context.mounted) return false;
        return await showConfirmationDialog(
              context: context,
              builder: (dialog) => AlertDialog(
                scrollable: true,
                title: Text(context.copy.saveFailed),
                content: Text(context.copy.exerciseUnsavedBody),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialog, true),
                    child: Text(context.copy.exerciseDiscard),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(dialog, false),
                    child: Text(context.copy.exerciseKeepEditing),
                  ),
                ],
              ),
            ) ??
            false;
      }

      exitGuard?.confirm = leave;
      return () {
        if (exitGuard?.confirm == leave) exitGuard?.confirm = null;
      };
    }, [model, exitGuard]);
    final controller = useTextEditingController();
    final scroll = useScrollController();
    final feedback = useMemoized(GlobalKey.new);
    useEffect(() {
      Future.microtask(() {
        if (context.mounted) model.next(language);
      });
      return null;
    }, [provider]);
    ref.listen(provider.select((state) => state.revision), (_, _) {
      controller.text = ref.read(provider).input;
      if (scroll.hasClients) scroll.jumpTo(0);
    });
    ref.listen(
      provider.select((state) => (state.revision, state.result ?? state.error)),
      (before, after) {
        if (before?.$1 != after.$1 || before?.$2 != null || after.$2 == null) {
          return;
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (feedback.currentContext case final anchor?) {
            Scrollable.ensureVisible(
              anchor,
              alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
              duration: MediaQuery.disableAnimationsOf(anchor)
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
            );
          }
        });
      },
    );

    final data = view.exercise;
    if (data == null) {
      final error = view.error;
      return error == null
          ? const SingleChildScrollView(
              padding: EdgeInsets.all(16),
              child: LoadingSkeleton.question(),
            )
          : IdentityLoadError(error: error, retry: () => model.next(language));
    }
    final c = context.copy;
    final question = data.question;
    final exam = data.exam;
    final wholePaper = data.paperQuestions.isNotEmpty;
    final reviewing = exam?.finished == true;
    final finished = data.total > 0 && data.completed >= data.total;
    final label = _subject(context, question?.subject);
    final number = data.position;
    final navigation = number == null
        ? null
        : QuestionNavigator(
            position: number,
            total: data.total,
            enabled: !view.busy,
            onJump: (position) {
              if (position != number) model.next(language, position: position);
            },
          );
    final result = view.result;
    final inExam = exam != null && !reviewing;
    final exercise = data.id;
    final answer =
        view.pendingAnswer ??
        (view.paper
            ? 'written_on_paper'
            : view.selection ??
                  (question?.format == AnswerFormat.ordering
                      ? question!.choices.map((choice) => choice.id).join(',')
                      : view.input.trim()));
    final canSubmit =
        exercise != null &&
        !view.busy &&
        !data.submitted &&
        !reviewing &&
        result == null &&
        !view.attemptClosed &&
        question?.completeAnswer(answer) == true;

    void submit() {
      if (!canSubmit) return;
      model.submit(
        exercise,
        answer,
        view.pendingAnswer != null
            ? view.pendingMode
            : view.paper
            ? PracticeResponseMode.paper
            : PracticeResponseMode.typed,
      );
    }

    Future<void> examAction(ExamAction action) async {
      if (!await model.flushDraft() || !context.mounted) return;
      final current = ref.read(provider).exercise!;
      if (await confirmExamAction(context, current, action) &&
          context.mounted) {
        await model.next(language, action: action);
      }
    }

    final closed =
        data.submitted || result != null || view.attemptClosed || reviewing;
    final primary = wholePaper && inExam
        ? c.timedPaperPaginated
        : question == null
        ? c.exerciseDone
        : reviewing
        ? c.exerciseViewResults
        : closed
        ? (finished
              ? (inExam ? c.exerciseReviewAnswers : c.finish)
              : c.practiceNext)
        : view.busy && view.pendingAnswer != null
        ? c.practiceChecking
        : c.exerciseSubmit;
    final VoidCallback? primaryAction = view.busy
        ? null
        : wholePaper && inExam
        ? () => model.next(language)
        : question == null
        ? onFinish
        : closed
        ? () => model.next(language, position: inExam && finished ? 1 : null)
        : canSubmit
        ? submit
        : null;

    return PracticeViewport(
      scroll: scroll,
      action: primary,
      busy: view.busy,
      onAction: primaryAction,
      body: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (question != null || data.total > 0) ...[
            PracticeMetadata(
              subject: label,
              question: question,
              timed: exam != null,
              trailing: data.total > 0
                  ? Text(
                      c.practiceCompleted(
                        exam?.answered.length ?? data.completed,
                        data.total,
                      ),
                      style: context.type.labelLarge,
                    )
                  : null,
            ),
            if (data.total > 0)
              LinearProgressIndicator(
                semanticsLabel: c.practiceCompleted(
                  exam?.answered.length ?? data.completed,
                  data.total,
                ),
                value: (exam?.answered.length ?? data.completed) / data.total,
                minHeight: 5,
                borderRadius: BorderRadius.circular(4),
              ),
          ],
          if (exam != null)
            if (reviewing) ...[
              if (exam.marks != null)
                Text(
                  c.timedPaperScore(
                    exam.marks!.toDouble(),
                    exam.maxMarks ?? data.total,
                  ),
                  style: context.type.titleMedium,
                ),
              if (exam.pendingMarks > 0)
                Text(c.exercisePendingMarks(exam.pendingMarks)),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: view.busy
                      ? null
                      : () => examAction(ExamAction.retake),
                  icon: const Icon(Icons.replay),
                  label: Text(c.timedPaperRetake),
                ),
              ),
            ] else
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  _ExamCountdown(
                    secondsLeft: exam.secondsLeft,
                    busy: view.busy,
                    onExpiry: () => model.next(language),
                  ),
                  TextButton(
                    onPressed: view.busy
                        ? null
                        : () => examAction(ExamAction.submit),
                    child: Text(c.timedPaperSubmit),
                  ),
                ],
              ),
          if (exam == null)
            ?navigation
          else
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                IconButton(
                  tooltip: wholePaper
                      ? c.timedPaperPaginated
                      : c.timedPaperContinuous,
                  icon: Icon(
                    wholePaper
                        ? Icons.crop_portrait_outlined
                        : Icons.article_outlined,
                  ),
                  onPressed: view.busy
                      ? null
                      : () => model.next(
                          language,
                          action: wholePaper ? null : ExamAction.paper,
                        ),
                ),
                ?navigation,
                IconButton(
                  tooltip: c.timedPaperNavigator,
                  icon: const Icon(Icons.format_list_numbered),
                  onPressed: view.busy
                      ? null
                      : () async {
                          final target = await pickExamQuestion(context, data);
                          if (context.mounted &&
                              target != null &&
                              target != number) {
                            await model.next(language, position: target);
                          }
                        },
                ),
                if (inExam && number != null)
                  IconButton(
                    tooltip: exam.flagged.contains(number)
                        ? c.timedPaperUnflag
                        : c.timedPaperFlag,
                    icon: Icon(
                      exam.flagged.contains(number)
                          ? Icons.flag
                          : Icons.outlined_flag,
                    ),
                    onPressed: view.busy
                        ? null
                        : () => model.next(
                            language,
                            position: number,
                            action: exam.flagged.contains(number)
                                ? ExamAction.unflag
                                : ExamAction.flag,
                          ),
                  ),
              ],
            ),
          if (data.instructions.isNotEmpty && (wholePaper || number == 1))
            Text(data.instructions),
          if (data.section case final section? when !wholePaper) ...[
            Text(section.title, style: context.type.titleMedium),
            if (section.instructions.isNotEmpty) Text(section.instructions),
          ],
          if (data.marks case final marks? when !wholePaper && exam != null)
            Text(
              c.exerciseQuestionMarks(marks),
              style: context.type.labelSmall,
            ),
          if (wholePaper) ...[
            if (view.savingDraft) Text(c.answerDraftSaving),
            for (final item in data.paperQuestions)
              ExamPaperQuestion(
                key: ValueKey((item.question?.id, item.id)),
                exercise: item,
                editable: inExam && !view.busy,
                revealed: reviewing,
                save: model.queuePaperAnswer,
                audio: model.audio,
              ),
          ] else if (question == null) ...[
            if (!reviewing)
              PracticePrompt(
                deck == PracticeDeck.review
                    ? c.reviewEmpty
                    : data.total == 0
                    ? c.practiceNoQuestions
                    : c.lessonFinished,
              ),
            if (data.completed > 0 || reviewing)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: view.busy
                      ? null
                      : () {
                          if (deck == PracticeDeck.dictation) {
                            model.repeatDictation(
                              data.dictationRound ?? 0,
                              language,
                            );
                          } else {
                            model.next(language, position: 1);
                          }
                        },
                  child: Text(
                    deck == PracticeDeck.dictation
                        ? c.practiceAgain
                        : c.exerciseReviewAnswers,
                  ),
                ),
              ),
          ] else
            ..._question(
              context,
              view,
              model,
              controller,
              question,
              language,
              inExam: inExam,
              reviewing: reviewing,
              panelPrompt: practicePromptPanel(context, question),
              feedback: feedback,
              onSubmitted: canSubmit ? (_) => submit() : null,
            ),
          if (view.error case final error?)
            Semantics(
              key: result == null ? feedback : null,
              liveRegion: true,
              child: Text(
                error is IdentityFailure && error.code == 'EXAM_TIME_ENDED'
                    ? c.timedPaperEnded
                    : identityMessage(context, error),
                style: TextStyle(color: context.color.error),
              ),
            ),
        ],
      ),
    );
  }

  String _subject(BuildContext context, String? subject) {
    final c = context.copy;
    if (subject != null) {
      return switch (subject) {
        'science' => c.exerciseScience,
        'other' => c.exerciseOther,
        _ => subjectLabel(context, subject),
      };
    }
    return switch (deck) {
      PracticeDeck.maths => c.mathSubject,
      PracticeDeck.chinese || PracticeDeck.dictation => c.chineseSubject,
      PracticeDeck.english => c.englishSubject,
      PracticeDeck.general => c.exerciseScience,
      PracticeDeck.review => c.dueReview,
      PracticeDeck.assigned => c.practice,
    };
  }

  List<Widget> _question(
    BuildContext context,
    PracticeViewState view,
    PracticeViewModel model,
    TextEditingController controller,
    PracticeQuestion question,
    String language, {
    required bool inExam,
    required bool reviewing,
    required bool panelPrompt,
    required GlobalKey feedback,
    required ValueChanged<String>? onSubmitted,
  }) {
    final c = context.copy;
    final data = view.exercise!;
    final exercise = data.id;
    final result = view.result;
    final editable = view.editable;
    final dictation = question.format == AnswerFormat.dictation;
    final audio = exercise != null && question.voices.isNotEmpty && editable
        ? PracticeAudio(
            key: ValueKey(exercise),
            voices: question.voices,
            preferredVoice: view.voice,
            onVoiceChanged: model.setVoice,
            load: (voice) => model.audio(exercise, voice),
          )
        : null;
    final correct = result?.outcome == PracticeOutcome.correct;
    final hasWorkedSteps =
        deck == PracticeDeck.maths && question.typeCode == 'numeric_answer';
    final showSolution =
        exercise != null &&
        result != null &&
        !inExam &&
        question.hasSolution &&
        !result.skippedAudio &&
        result.feedback == null &&
        view.steps == null &&
        (!correct || question.hasExplanation || hasWorkedSteps);
    final actions = [
      if (exercise != null &&
          !inExam &&
          question.hasHint &&
          (view.hint == null || view.moreHints) &&
          editable)
        TextButton.icon(
          onPressed: () => model.hint(exercise, language),
          icon: const Icon(Icons.lightbulb_outline),
          label: Text(view.hint == null ? c.hint : c.exerciseNextHint),
        ),
      if (dictation && !inExam && editable)
        TextButton(
          onPressed: model.paperOrType,
          child: Text(view.paper ? c.practiceTypeAnswer : c.practiceOnPaper),
        ),
      if (exercise != null && audio != null && !inExam)
        TextButton(
          onPressed: () => model.skip(exercise),
          child: Text(c.practiceSkipQuestion),
        ),
    ];
    final unanswered = reviewing && !data.submitted;
    return [
      PracticeQuestionView(
        key: ValueKey(question.id),
        question: question,
        controller: controller,
        selection: view.selection,
        submitted: data.submitted,
        result: inExam ? null : result,
        panelPrompt: panelPrompt,
        audio: audio,
        responseStatus: view.paper
            ? Text(
                result == null
                    ? c.practicePaperInstruction
                    : c.timedAnswerSaved,
              )
            : unanswered
            ? Text(c.exerciseUnanswered)
            : result?.skippedAudio == true
            ? const SizedBox.shrink()
            : null,
        onChoice: editable ? model.select : null,
        onText: editable ? model.type : null,
        onSubmitted: editable ? onSubmitted : null,
      ),
      if (editable &&
          !view.paper &&
          (view.savingDraft ||
              (data.draftResponse != null && view.error == null)))
        Text(
          view.savingDraft ? c.answerDraftSaving : c.timedAnswerSaved,
          style: context.type.bodySmall,
        ),
      if (result != null || data.submitted)
        PracticeFeedback(
          key: feedback,
          result: result,
          question: question,
          selection: view.selection,
          savedOnly: inExam,
          maxMarks: data.marks,
          action: showSolution
              ? TextButton(
                  onPressed: view.busy
                      ? null
                      : () => model.solution(exercise, language),
                  child: Text(
                    hasWorkedSteps
                        ? c.practiceShowSteps
                        : correct
                        ? c.exerciseShowExplanation
                        : c.practiceShowAnswer,
                  ),
                )
              : null,
        ),
      if (view.hint case final hint?)
        Semantics(
          liveRegion: true,
          child: Panel(tinted: true, child: Text(hint)),
        ),
      if (view.steps case final steps?)
        Panel(
          tinted: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Text(
                hasWorkedSteps
                    ? c.practiceSteps
                    : correct
                    ? c.exerciseExplanation
                    : c.exerciseAnswer,
                style: context.type.titleSmall,
              ),
              for (final step
                  in correct && question.hasExplanation && steps.length > 1
                      ? steps.skip(1)
                      : steps)
                Text(
                  step,
                  style:
                      dictation &&
                          question.voices.any(
                            (voice) =>
                                voice == PracticeVoice.yue ||
                                voice == PracticeVoice.cmn,
                          )
                      ? chineseDictationStyle(context.type.headlineSmall)
                      : null,
                ),
            ],
          ),
        ),
      if (actions.isNotEmpty)
        Wrap(spacing: 8, runSpacing: 4, children: actions),
    ];
  }
}

class _ExamCountdown extends StatefulWidget {
  const _ExamCountdown({
    required this.secondsLeft,
    required this.busy,
    required this.onExpiry,
  });
  final int secondsLeft;
  final bool busy;
  final VoidCallback onExpiry;

  @override
  State<_ExamCountdown> createState() => _ExamCountdownState();
}

class _ExamCountdownState extends State<_ExamCountdown> {
  Timer? _timer;
  final _elapsed = Stopwatch();

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(covariant _ExamCountdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.secondsLeft != oldWidget.secondsLeft) _start();
  }

  void _start() {
    _timer?.cancel();
    _elapsed
      ..reset()
      ..start();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!widget.busy && _remaining == 0) {
        _timer?.cancel();
        widget.onExpiry();
      } else {
        setState(() {});
      }
    });
  }

  int get _remaining =>
      (widget.secondsLeft - _elapsed.elapsed.inSeconds).clamp(0, 3600);

  @override
  void dispose() {
    _timer?.cancel();
    _elapsed.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final seconds = _remaining;
    final time =
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    return StatusLabel(context.copy.timedPaperTime(time), Icons.timer_outlined);
  }
}
