import 'dart:async';
import 'dart:typed_data';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/features/learning/data/services/audio_playback.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../data/models/task_models.dart';
import '../../data/repositories/stroke_repository.dart';
import '../../data/repositories/task_repository.dart';
import '../../data/services/exercise_push.dart';

part 'task_view_models.g.dart';

@riverpod
Future<ExerciseDraftJobs> exerciseDraftJobs(
  Ref ref,
  IdentitySession session,
) async {
  final jobs = await session.request(
    ref.watch(taskRepositoryProvider.future),
    (repo) => repo.draftJobs(),
  );
  if (ref.mounted && jobs.jobs.any((job) => job.active)) {
    final update = Timer(const Duration(seconds: 4), ref.invalidateSelf);
    ref.onDispose(update.cancel);
  }
  return jobs;
}

@Riverpod(keepAlive: true)
class ExerciseNoticeChoice extends _$ExerciseNoticeChoice {
  @override
  ExerciseNotice? build(IdentitySession session) {
    void reset() => state = null;
    session.addListener(reset);
    ref.onDispose(() => session.removeListener(reset));
    return null;
  }

  Future<bool> enable(ExercisePush push, String language) async {
    final parent = session.actor;
    final installation = await push.requestInstallation();
    if (installation == null ||
        !ref.mounted ||
        parent == null ||
        session.actor != parent) {
      return false;
    }
    state = ExerciseNotice(installationId: installation, language: language);
    return true;
  }

  void disable() => state = null;
}

@riverpod
Future<List<HouseholdTask>> householdTasks(
  Ref ref,
  IdentitySession session,
) async {
  final tasks = await session.request(
    ref.watch(taskRepositoryProvider.future),
    (repo) => repo.tasks(),
  );
  if (ref.mounted &&
      tasks.any(
        (task) =>
            task.enabled &&
            task.reviewed &&
            task.audioReady + task.audioIssues.length < task.audioTotal,
      )) {
    final update = Timer(const Duration(seconds: 4), ref.invalidateSelf);
    ref.onDispose(update.cancel);
  }
  return tasks;
}

@riverpod
Future<List<AssignedTask>> childTasks(
  Ref ref,
  IdentitySession session,
  String child,
) async {
  final result = await session.request(
    ref.watch(taskRepositoryProvider.future),
    (repo) => repo.childTasks(child),
  );
  if (ref.mounted) {
    final update = Timer(const Duration(seconds: 20), ref.invalidateSelf);
    ref.onDispose(update.cancel);
  }
  return result;
}

@riverpod
TaskCommands taskCommands(Ref ref, IdentitySession session) =>
    TaskCommands(session, ref, ref.watch(taskRepositoryProvider.future));

class TaskCommands {
  const TaskCommands(this.session, this.ref, this.repository);
  final IdentitySession session;
  final Ref ref;
  final Future<TaskRepository> repository;

  Future<HouseholdTask> save(HouseholdTask task) async {
    final result = await session.request(repository, (repo) => repo.save(task));
    if (ref.mounted) {
      ref.invalidate(householdTasksProvider(session));
      ref.invalidate(exerciseDraftJobsProvider(session));
    }
    return result;
  }

  Future<ExerciseDraftJob> queueDraft(TaskDraft draft) async {
    final notice = ref.read(exerciseNoticeChoiceProvider(session));
    final result = await session.request(
      repository,
      (repo) => repo.queueDraft(draft.copyWith(notification: notice)),
    );
    if (ref.mounted) ref.invalidate(exerciseDraftJobsProvider(session));
    return result;
  }

  Future<ExerciseDraftJob> retryDraft(ExerciseDraftJob job) async {
    final notice = ref.read(exerciseNoticeChoiceProvider(session));
    try {
      return await session.request(
        repository,
        (repo) => repo.retryDraft(
          job.id,
          ExerciseDraftRetry(version: job.version, notification: notice),
        ),
      );
    } finally {
      if (ref.mounted) ref.invalidate(exerciseDraftJobsProvider(session));
    }
  }

  Future<void> muteDraft(ExerciseDraftJob job) async {
    await session.request(repository, (repo) => repo.muteDraft(job.id));
    if (ref.mounted) ref.invalidate(exerciseDraftJobsProvider(session));
  }

  Future<void> delete(String task) async {
    await session.request(repository, (repo) => repo.delete(task));
    if (ref.mounted) {
      ref.invalidate(householdTasksProvider(session));
      ref.invalidate(exerciseDraftJobsProvider(session));
    }
  }

  Future<void> assign(HouseholdTask task, String child, {String? dueOn}) async {
    await assignMany(task, [child], dueOn: dueOn);
  }

  Future<void> assignMany(
    HouseholdTask task,
    List<String> children, {
    String? dueOn,
  }) async {
    await session.request(
      repository,
      (repo) => repo.assign(
        task.id!,
        TaskAssignment(version: task.version, children: children, dueOn: dueOn),
      ),
    );
    if (ref.mounted) {
      for (final child in children) {
        ref.invalidate(childTasksProvider(session, child));
      }
    }
  }

  Future<void> editAssignment(
    AssignedTask assignment,
    String child,
    String? dueOn,
  ) async {
    await session.request(
      repository,
      (repo) => repo.editAssignment(
        assignment,
        AssignmentEdit(childId: child, dueOn: dueOn),
      ),
    );
    if (ref.mounted) {
      ref.invalidate(childTasksProvider(session, assignment.childId));
      ref.invalidate(childTasksProvider(session, child));
    }
  }

  Future<void> unassign(AssignedTask assignment) async {
    await session.request(
      repository,
      (repo) => repo.unassign(assignment.taskId, assignment.id),
    );
    if (ref.mounted) {
      ref.invalidate(childTasksProvider(session, assignment.childId));
    }
  }

  Future<List<String>> readWords(DictationReferenceRequest value) =>
      session.request(repository, (repo) => repo.readWords(value));

  Future<ExercisePdfPreview> previewPdf(int page, Uint8List bytes) =>
      session.request(repository, (repo) => repo.previewPdf(page, bytes));

  Future<HouseholdTask> retryAudio(HouseholdTask task, AudioIssue issue) async {
    final result = await session.request(
      repository,
      (repo) => repo.retryAudio(task, issue),
    );
    if (ref.mounted) {
      ref.invalidate(householdTasksProvider(session));
      ref.invalidate(exerciseDraftJobsProvider(session));
    }
    return result;
  }

  Future<Uint8List> previewDictationAudio(
    HouseholdTask task,
    AudioIssue clip,
  ) => session.request(
    repository,
    (repo) => repo.previewDictationAudio(task, clip),
  );
}

typedef DictationState = ({
  DictationTurn? turn,
  bool busy,
  bool playing,
  int? writing,
  Object? error,
});

@riverpod
class DictationViewModel extends _$DictationViewModel {
  static const _playbackRate = 0.8;
  final _audio = AudioPlayback();
  Timer? _advanceTimer;
  Timer? _writingTimer;
  bool _autoplay = true;
  bool _automaticNext = false;
  bool _retryingNext = false;
  bool _repeatOnResume = false;
  int _playGeneration = 0;
  List<String> _learnWords = const [];

  bool get retryingNext => _retryingNext;
  List<String> get learnWords => _learnWords;

  @override
  DictationState build(
    IdentitySession session,
    String child,
    String assignment,
  ) {
    ref.onDispose(() {
      _advanceTimer?.cancel();
      _writingTimer?.cancel();
      _playGeneration++;
      _audio.stop();
    });
    return (
      turn: null,
      busy: false,
      playing: false,
      writing: null,
      error: null,
    );
  }

  Future<T> _request<T>(Future<T> Function(TaskRepository) operation) =>
      session.request(ref.read(taskRepositoryProvider.future), operation);

  Future<void> start(
    StartDictation body, {
    required bool autoplay,
    required bool automaticNext,
    List<String> learnWords = const [],
  }) async {
    if (state.busy) return;
    _autoplay = autoplay || body.mode != 'learn';
    _automaticNext = body.mode == 'practice' && automaticNext;
    _learnWords = List.unmodifiable(learnWords);
    await _change(
      (repo) => repo.start(child, assignment, body),
      playOnArrival: true,
    );
  }

  Future<void> next({bool manual = false}) =>
      _move(forward: true, manual: manual);

  Future<void> previous() => _move(forward: false);

  Future<void> selectWord(int position) async {
    final turn = state.turn;
    if (turn == null ||
        turn.mode != 'learn' ||
        turn.finished ||
        state.busy ||
        position == turn.position ||
        position < 0 ||
        position >= turn.total) {
      return;
    }
    stop();
    await _change(
      (repo) => repo.selectWord(child, assignment, turn.id, position),
      playOnArrival: true,
    );
  }

  Future<void> _move({required bool forward, bool manual = false}) async {
    final current = state.turn;
    if (current == null || current.finished || current.paused || state.busy) {
      return;
    }
    if (!forward && (current.mode == 'exam' || current.position == 0)) return;
    stop();
    _retryingNext = forward;
    await _change(
      (repo) => forward
          ? repo.next(child, assignment, current, manual: manual)
          : repo.previous(child, assignment, current),
      playOnArrival: true,
    );
  }

  Future<void> toggleExamPause() async {
    final turn = state.turn;
    if (turn == null || turn.mode != 'exam' || turn.finished || state.busy) {
      return;
    }
    final writing = state.writing;
    final repeat = state.playing || writing == null;
    if (!turn.paused) {
      _repeatOnResume = repeat;
      stop();
    }
    await _change(
      (repo) => repo.pauseExam(child, assignment, turn, !turn.paused),
      preserveWriting: true,
    );
    if (!ref.mounted || state.turn?.paused != false) return;
    if (_repeatOnResume) {
      await play();
    } else if (writing != null) {
      _writeFor(writing);
    }
  }

  Future<bool> leave() async {
    if (state.busy) return false;
    final turn = state.turn;
    stop();
    if (turn != null && turn.mode == 'exam' && !turn.finished) {
      state = (
        turn: turn,
        busy: true,
        playing: false,
        writing: state.writing,
        error: null,
      );
      try {
        await _request((repo) => repo.discardExam(child, assignment, turn.id));
      } on Object catch (error) {
        if (ref.mounted) {
          state = (
            turn: turn,
            busy: false,
            playing: false,
            writing: state.writing,
            error: error,
          );
        }
        return false;
      }
    }
    if (ref.mounted) {
      state = (
        turn: null,
        busy: false,
        playing: false,
        writing: null,
        error: null,
      );
    }
    return true;
  }

  void Function() holdForExit() {
    final before = state;
    stop();
    return () {
      if (!ref.mounted || before.turn?.paused == true) return;
      if (before.writing case final seconds?) {
        _writeFor(seconds);
      } else if (before.playing) {
        unawaited(play());
      }
    };
  }

  Future<bool> pronounce(
    String character,
    String language,
    String reading,
  ) async {
    final turn = state.turn;
    if (turn == null ||
        turn.mode == 'exam' ||
        !(turn.word?.contains(character) ?? false)) {
      return false;
    }
    if (!_automaticNext || state.writing == null) stop();
    final generation = _playGeneration;
    try {
      final clips = await ref.read(pronunciationClipsProvider(language).future);
      if (!ref.mounted || generation != _playGeneration) return true;
      final clip = clips.findFile('$reading.mp3');
      if (clip == null) return false;
      await _audio.play(
        clip.content,
        rate: _playbackRate,
        mediaType: 'audio/mpeg',
      );
      return true;
    } on Object {
      return !ref.mounted || generation != _playGeneration;
    }
  }

  Future<void> reveal() async {
    final current = state.turn;
    if (current == null || current.mode != 'practice') return;
    await _change(
      (repo) => repo.reveal(child, assignment, current),
      preserveWriting: true,
    );
  }

  void hideAnswer() {
    final turn = state.turn;
    if (turn == null || turn.mode != 'practice' || state.busy) return;
    state = (
      turn: turn.copyWith(word: null),
      busy: state.busy,
      playing: state.playing,
      writing: state.writing,
      error: state.error,
    );
  }

  Future<void> _change(
    Future<DictationTurn> Function(TaskRepository) operation, {
    bool playOnArrival = false,
    bool preserveWriting = false,
  }) async {
    final before = state;
    if (before.busy) return;
    state = (
      turn: before.turn,
      busy: true,
      playing: before.playing,
      writing: before.writing,
      error: null,
    );
    try {
      final turn = await _request(operation);
      if (!ref.mounted) return;
      state = (
        turn: turn,
        busy: false,
        playing: state.playing,
        writing: preserveWriting ? state.writing : null,
        error: null,
      );
      if (turn.finished) {
        ref.invalidate(childTasksProvider(session, child));
      } else if (playOnArrival && _autoplay) {
        unawaited(play());
      }
    } on Object catch (error) {
      if (!ref.mounted) return;
      if (error is IdentityFailure && error.code == 'DICTATION_EXAM_WAIT') {
        _advanceAfter(const Duration(milliseconds: 250));
        state = (
          turn: before.turn,
          busy: false,
          playing: false,
          writing: before.writing,
          error: null,
        );
      } else {
        state = (
          turn: before.turn,
          busy: false,
          playing: state.playing,
          writing: before.writing,
          error: error,
        );
      }
    }
  }

  void _advanceAfter(Duration delay) {
    _advanceTimer?.cancel();
    _advanceTimer = Timer(delay, () {
      if (state.busy) {
        _advanceAfter(const Duration(milliseconds: 250));
      } else {
        unawaited(next());
      }
    });
  }

  void _writeFor(int seconds) {
    _writingTimer?.cancel();
    state = (
      turn: state.turn,
      busy: state.busy,
      playing: false,
      writing: seconds,
      error: null,
    );
    if (seconds > 0) {
      _writingTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        final remaining = (state.writing ?? 0) - 1;
        if (remaining <= 0) timer.cancel();
        state = (
          turn: state.turn,
          busy: state.busy,
          playing: false,
          writing: remaining,
          error: state.error,
        );
      });
    }
    _advanceAfter(Duration(seconds: seconds));
  }

  void stop() {
    _advanceTimer?.cancel();
    _writingTimer?.cancel();
    _playGeneration++;
    _audio.stop();
    state = (
      turn: state.turn,
      busy: state.busy,
      playing: false,
      writing: state.writing,
      error: state.error,
    );
  }

  Future<void> play() async {
    final turn = state.turn;
    if (turn == null ||
        turn.finished ||
        turn.paused ||
        state.playing ||
        state.busy) {
      return;
    }
    _retryingNext = false;
    _advanceTimer?.cancel();
    _writingTimer?.cancel();
    _audio.stop();
    final exam = turn.mode == 'exam';
    final timed = exam || _automaticNext;
    if (exam && turn.secondsLeft == 0) {
      _advanceAfter(Duration.zero);
      return;
    }
    final generation = ++_playGeneration;
    state = (
      turn: turn,
      busy: false,
      playing: true,
      writing: null,
      error: null,
    );
    try {
      final wav = await _request((repo) => repo.audio(child, assignment, turn));
      if (!ref.mounted || generation != _playGeneration) return;
      if (exam) {
        // Let the server's playback and writing window cover a missing media event.
        _advanceAfter(
          Duration(
            milliseconds: ((turn.secondsLeft ?? turn.pauseSeconds) * 1000)
                .ceil(),
          ),
        );
      }
      for (var i = 0; i < (timed ? turn.repetitions : 1); i++) {
        if (!ref.mounted || generation != _playGeneration) return;
        await _audio.play(wav, rate: _playbackRate);
      }
      if (ref.mounted && generation == _playGeneration && timed) {
        _writeFor(turn.pauseSeconds);
      }
    } on Object catch (error) {
      if (ref.mounted && generation == _playGeneration) {
        _advanceTimer?.cancel();
        state = (
          turn: state.turn,
          busy: false,
          playing: false,
          writing: null,
          error: error,
        );
      }
    } finally {
      if (ref.mounted && generation == _playGeneration) {
        state = (
          turn: state.turn,
          busy: state.busy,
          playing: false,
          writing: state.writing,
          error: state.error,
        );
      }
    }
  }
}
