import 'dart:async';
import 'dart:typed_data';

import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/features/learning/data/repositories/learning_repository.dart';
import 'package:ai_tutor/features/progress/data/repositories/progress_repository.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';

part 'practice_view_model.freezed.dart';
part 'practice_view_model.g.dart';

@riverpod
Future<ReviewQueueStatus> reviewQueue(
  Ref ref,
  IdentitySession session,
  String child,
) async {
  final status = await session.request(
    ref.watch(progressRepositoryProvider.future),
    (repo) => repo.reviewQueueStatus(child),
  );
  final nextDue = status.nextDueAt;
  if (ref.mounted && nextDue != null) {
    final delay = nextDue.difference(DateTime.now());
    final timer = Timer(
      delay.isNegative
          ? const Duration(seconds: 15)
          : delay + const Duration(seconds: 1),
      ref.invalidateSelf,
    );
    ref.onDispose(timer.cancel);
  }
  return status;
}

@Freezed(toStringOverride: false)
abstract class PracticeViewState with _$PracticeViewState {
  const PracticeViewState._();
  const factory PracticeViewState({
    PracticeExercise? exercise,
    @Default(false) bool busy,
    @Default(false) bool paper,
    @Default('') String input,
    String? selection,
    String? hint,
    String? pendingAnswer,
    @Default(PracticeResponseMode.typed) PracticeResponseMode pendingMode,
    PracticeVoice? voice,
    PracticeResult? result,
    List<String>? steps,
    Object? error,
    @Default(0) int revision,
  }) = _PracticeViewState;

  bool get attemptClosed => switch (error) {
    IdentityFailure(code: 'ATTEMPT_CLOSED' || 'EXAM_TIME_ENDED') => true,
    _ => false,
  };

  bool get editable =>
      !busy &&
      exercise?.id != null &&
      exercise?.submitted != true &&
      exercise?.exam?.finished != true &&
      result == null &&
      pendingAnswer == null &&
      !attemptClosed;
}

typedef _AnswerDraft = ({
  String input,
  String? selection,
  bool paper,
  String? hint,
  String? pending,
  PracticeResponseMode mode,
});

@riverpod
class PracticeViewModel extends _$PracticeViewModel {
  final _drafts = <String, _AnswerDraft>{};
  @override
  PracticeViewState build(
    IdentitySession session,
    String child,
    PracticeDeck deck, {
    AssignedSet? assignment,
  }) => const PracticeViewState();

  Future<void> next(
    String language, {
    int? position,
    ExamAction? action,
  }) async {
    if (state.busy) return;
    final before = state;
    if (before.exercise?.id case final id?
        when before.result == null && before.exercise?.submitted != true) {
      _drafts[id] = (
        input: before.input,
        selection: before.selection,
        paper: before.paper,
        hint: before.hint,
        pending: before.pendingAnswer,
        mode: before.pendingMode,
      );
    }
    state = before.copyWith(busy: true, error: null);
    try {
      final exercise = await _request(
        (repo) => switch (assignment) {
          final assigned? when action != null => repo.updateExam(
            child,
            assigned,
            action,
            before.exercise!.exam!.round,
            position: position,
          ),
          final assigned? => repo.openAssigned(
            child,
            assigned,
            position: position,
          ),
          null => repo.openPractice(child, deck, language, position: position),
        },
      );
      if (!ref.mounted) return;
      final id = exercise.id;
      final answer = exercise.answer;
      final draft = exercise.submitted || id == null ? null : _drafts[id];
      final choice = exercise.question?.format;
      state = PracticeViewState(
        exercise: exercise,
        voice: before.voice,
        revision: before.revision + 1,
        result: answer,
        input: answer?.responseMode == 'typed'
            ? (answer?.response ?? '')
            : draft?.input ?? '',
        selection: (choice == AnswerFormat.choice || choice?.isIndexed == true)
            ? answer?.response ?? draft?.selection
            : null,
        paper: answer?.responseMode == 'paper' || (draft?.paper ?? false),
        hint: draft?.hint,
        pendingAnswer: draft?.pending,
        pendingMode: draft?.mode ?? PracticeResponseMode.typed,
      );
    } on Object catch (error) {
      if (ref.mounted) state = before.copyWith(error: error, busy: false);
    }
  }

  void select(String? choice) => state = state.copyWith(selection: choice);
  void type(String value) => state = state.copyWith(input: value);
  void paperOrType() => state = state.copyWith(paper: !state.paper);
  void setVoice(PracticeVoice voice) => state = state.copyWith(voice: voice);

  Future<void> submit(
    String exercise,
    String answer,
    PracticeResponseMode mode,
  ) async {
    if (state.busy ||
        state.result != null ||
        state.exercise?.submitted == true ||
        state.exercise?.exam?.finished == true ||
        state.attemptClosed ||
        answer.isEmpty) {
      return;
    }
    state = state.copyWith(pendingAnswer: answer, pendingMode: mode);
    await _action(
      (repo) => repo.submitPractice(child, exercise, answer, mode: mode),
      (result) {
        _drafts.remove(exercise);
        final current = state.exercise!;
        final exam = current.exam;
        state = state.copyWith(
          result: result,
          pendingAnswer: null,
          exercise: current.copyWith(
            submitted: true,
            completed: (current.completed + 1).clamp(0, current.total),
            exam: exam == null
                ? null
                : exam.copyWith(
                    answered: {...exam.answered, ?current.position}.toList(),
                  ),
          ),
        );
      },
    );
  }

  Future<void> skip(String exercise) =>
      submit(exercise, 'audio_unavailable', PracticeResponseMode.audioSkip);

  Future<void> repeatDictation(int round, String language) async {
    var started = false;
    await _action(
      (repo) => repo.startDictationRound(child, round + 1),
      (_) => started = true,
    );
    if (ref.mounted && started) {
      _drafts.clear();
      await next(language);
    }
  }

  Future<void> hint(String exercise, String hintLanguage) => _action(
    (repo) => repo.practiceHint(child, exercise, hintLanguage),
    (hint) => state = state.copyWith(hint: hint),
  );

  Future<void> solution(String exercise, String language) => _action(
    (repo) => repo.practiceSolution(child, exercise, language),
    (steps) => state = state.copyWith(steps: steps),
  );

  Future<Uint8List> audio(String exercise, PracticeVoice voice) =>
      _request((repo) => repo.practiceAudio(child, exercise, voice));

  Future<T> _request<T>(Future<T> Function(LearningRepository) operation) =>
      session.request(ref.read(learningRepositoryProvider.future), operation);

  Future<void> _action<T>(
    Future<T> Function(LearningRepository) request,
    void Function(T) apply,
  ) async {
    if (state.busy) return;
    state = state.copyWith(busy: true, error: null);
    try {
      final value = await _request(request);
      if (ref.mounted) apply(value);
    } on Object catch (error) {
      if (!ref.mounted) return;
      if (error is IdentityFailure && error.code == 'INVALID_REQUEST') {
        state = state.copyWith(pendingAnswer: null);
      }
      state = state.copyWith(error: error);
    } finally {
      if (ref.mounted) state = state.copyWith(busy: false);
    }
  }
}
