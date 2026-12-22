import 'dart:typed_data';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/service_providers.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../models/task_models.dart';
import '../services/task_api.dart';

part 'task_repository.g.dart';

abstract interface class TaskRepository {
  Future<EnglishTurn> english(
    String child,
    String assignment,
    EnglishAction body,
  );
  Future<Uint8List> englishAudio(
    String child,
    String assignment,
    String prompt, {
    String? voice,
    int? readings,
    double? rate,
  });
  Future<List<EnglishRecord>> englishHistory(String child);
  Future<void> englishPaper(String child, EnglishPaper body);
  Future<void> englishRetry(String child, String prompt, bool different);
  Future<void> englishCorrect(
    String child,
    String prompt,
    EnglishCorrection body,
  );
  Future<List<HouseholdTask>> tasks();
  Future<HouseholdTask> save(HouseholdTask task);
  Future<ExerciseDraftJobs> draftJobs();
  Future<ExercisePrompt> exercisePrompt(TaskDraft draft);
  Future<HouseholdTask> importExercise(DraftImport body);
  Future<ExerciseDraftJob> queueDraft(TaskDraft value);
  Future<ExerciseDraftJob> retryDraft(String job, ExerciseDraftRetry value);
  Future<void> muteDraft(String job);
  Future<void> delete(String task);
  Future<List<AssignedTask>> assign(String task, TaskAssignment body);
  Future<AssignedTask> editAssignment(
    AssignedTask assignment,
    AssignmentEdit body,
  );
  Future<void> unassign(String task, String assignment);
  Future<List<String>> readWords(DictationReferenceRequest value);
  Future<List<ScannedRow>> readPaper(DictationReferenceRequest value);
  Future<Uint8List> previewPassageAudio(PassagePreview body);
  Future<ExercisePdfPreview> previewPdf(int page, Uint8List bytes);
  Future<HouseholdTask> retryAudio(HouseholdTask task);
  Future<Uint8List> previewDictationAudio(HouseholdTask task, AudioIssue clip);
  Future<List<AssignedTask>> childTasks(String child);
  Future<DictationSetup> dictationSetup(
    String child,
    String assignment, {
    bool includeWords = true,
  });
  Future<DictationTurn> start(
    String child,
    String assignment,
    StartDictation body,
  );
  Future<DictationTurn> setDictationOptions(
    String child,
    String assignment,
    String run,
    UpdateDictationOptions body,
  );
  Future<DictationTurn> next(
    String child,
    String assignment,
    DictationTurn current, {
    bool manual = false,
  });
  Future<DictationTurn> pauseExam(
    String child,
    String assignment,
    DictationTurn current,
    bool paused,
  );
  Future<void> discardExam(String child, String assignment, String run);
  Future<DictationTurn> previous(
    String child,
    String assignment,
    DictationTurn current,
  );
  Future<DictationTurn> selectWord(
    String child,
    String assignment,
    String run,
    int position,
  );
  Future<DictationTurn> reveal(
    String child,
    String assignment,
    DictationTurn current,
  );
  Future<Uint8List> reviewAudio(
    String child,
    String assignment,
    ReviewAudio body,
  );
  Future<Uint8List> audio(
    String child,
    String assignment,
    DictationTurn current,
  );
}

@Riverpod(keepAlive: true)
Future<TaskRepository> taskRepository(Ref ref) async {
  final transport = await ref.watch(apiTransportProvider.future);
  return ApiTaskRepository(transport, TaskApi(transport.dio));
}

class ApiTaskRepository implements TaskRepository {
  const ApiTaskRepository(this.transport, this.api);
  final ApiTransport transport;
  final TaskApi api;

  @override
  Future<List<HouseholdTask>> tasks() => transport.read(api.tasks);
  @override
  @override
  Future<HouseholdTask> save(HouseholdTask task) => task.id == null
      ? transport.write(
          'task-create',
          (key) => api.create(key, task),
          body: task,
        )
      : transport.read(() => api.edit(task.id!, task));
  @override
  Future<ExerciseDraftJobs> draftJobs() => transport.read(api.draftJobs);
  @override
  Future<ExercisePrompt> exercisePrompt(TaskDraft draft) =>
      transport.read(() => api.exercisePrompt(draft));
  @override
  Future<HouseholdTask> importExercise(DraftImport body) =>
      transport.read(() => api.importExercise(body));
  @override
  Future<ExerciseDraftJob> queueDraft(TaskDraft value) => transport.write(
    'exercise-draft-job',
    (key) => api.queueDraft(key, value),
    body: value,
    retryableCodes: const {'PRACTICE_DRAFT_BUSY'},
  );
  @override
  Future<ExerciseDraftJob> retryDraft(String job, ExerciseDraftRetry value) =>
      transport.read(() => api.retryDraft(job, value));
  @override
  Future<void> muteDraft(String job) =>
      transport.read(() => api.muteDraft(job));
  @override
  Future<void> delete(String task) => transport.read(() => api.delete(task));
  @override
  Future<List<AssignedTask>> assign(String task, TaskAssignment body) =>
      transport.read(() => api.assign(task, body));
  @override
  Future<AssignedTask> editAssignment(
    AssignedTask assignment,
    AssignmentEdit body,
  ) => transport.read(
    () => api.editAssignment(assignment.taskId, assignment.id, body),
  );
  @override
  Future<void> unassign(String task, String assignment) =>
      transport.read(() => api.unassign(task, assignment));
  @override
  Future<List<String>> readWords(DictationReferenceRequest value) async =>
      (await transport.read(() => api.readWords(value))).words;
  @override
  Future<List<ScannedRow>> readPaper(DictationReferenceRequest value) async =>
      (await transport.read(() => api.readWords(value))).rows;
  @override
  Future<Uint8List> previewPassageAudio(PassagePreview body) =>
      transport.read(() => api.previewPassageAudio(body));
  @override
  Future<ExercisePdfPreview> previewPdf(int page, Uint8List bytes) =>
      transport.read(() => api.previewPdf(page, 'application/pdf', bytes));
  @override
  Future<HouseholdTask> retryAudio(HouseholdTask task) =>
      transport.read(() => api.retryAudio(task.id!, task.version));
  @override
  Future<Uint8List> previewDictationAudio(
    HouseholdTask task,
    AudioIssue clip,
  ) => transport.read(
    () => api.previewDictationAudio(
      task.id!,
      task.version,
      clip.position,
      clip.voice,
    ),
  );
  @override
  Future<List<AssignedTask>> childTasks(String child) =>
      transport.read(() => api.childTasks(child));
  @override
  Future<DictationSetup> dictationSetup(
    String child,
    String assignment, {
    bool includeWords = true,
  }) =>
      transport.read(() => api.dictationSetup(child, assignment, includeWords));
  @override
  Future<DictationTurn> start(
    String child,
    String assignment,
    StartDictation body,
  ) => transport.write(
    'dictation:$assignment',
    (key) => api.start(child, assignment, key, body),
    body: body,
  );
  @override
  Future<DictationTurn> setDictationOptions(
    String child,
    String assignment,
    String run,
    UpdateDictationOptions body,
  ) => transport.read(
    () => api.setDictationOptions(child, assignment, run, body),
  );
  @override
  Future<DictationTurn> next(
    String child,
    String assignment,
    DictationTurn current, {
    bool manual = false,
  }) => transport.read(
    () => api.next(
      child,
      assignment,
      current.id,
      WordPosition(position: current.position),
      manual,
    ),
  );
  @override
  Future<DictationTurn> pauseExam(
    String child,
    String assignment,
    DictationTurn current,
    bool paused,
  ) => transport.read(
    () => api.pauseExam(
      child,
      assignment,
      current.id,
      DictationPause(position: current.position, paused: paused),
    ),
  );
  @override
  Future<void> discardExam(String child, String assignment, String run) =>
      transport.read(() => api.discardExam(child, assignment, run));
  @override
  Future<DictationTurn> previous(
    String child,
    String assignment,
    DictationTurn current,
  ) => transport.read(
    () => api.previous(
      child,
      assignment,
      current.id,
      WordPosition(position: current.position),
    ),
  );
  @override
  Future<DictationTurn> selectWord(
    String child,
    String assignment,
    String run,
    int position,
  ) => transport.read(
    () => api.selectWord(
      child,
      assignment,
      run,
      WordPosition(position: position),
    ),
  );
  @override
  Future<DictationTurn> reveal(
    String child,
    String assignment,
    DictationTurn current,
  ) => transport.read(
    () => api.reveal(child, assignment, current.id, current.position),
  );
  @override
  Future<Uint8List> reviewAudio(
    String child,
    String assignment,
    ReviewAudio body,
  ) => transport.read(() => api.reviewAudio(child, assignment, body));

  @override
  Future<Uint8List> audio(
    String child,
    String assignment,
    DictationTurn current,
  ) => transport.read(
    () => api.audio(child, assignment, current.id, current.position),
  );

  @override
  Future<EnglishTurn> english(
    String child,
    String assignment,
    EnglishAction body,
  ) => transport.write(
    'english-$child-$assignment',
    (key) => api.english(child, assignment, key, body),
    body: body,
  );
  @override
  Future<Uint8List> englishAudio(
    String child,
    String assignment,
    String prompt, {
    String? voice,
    int? readings,
    double? rate,
  }) => transport.write(
    'english-audio-$child-$assignment-$prompt-$voice-$readings-$rate',
    (key) =>
        api.englishAudio(child, assignment, prompt, key, voice, readings, rate),
  );
  @override
  Future<List<EnglishRecord>> englishHistory(String child) =>
      transport.read(() => api.englishHistory(child));
  @override
  Future<void> englishPaper(String child, EnglishPaper body) => transport.write(
    'english-paper-$child',
    (key) => api.englishPaper(child, key, body),
    body: body,
  );
  @override
  Future<void> englishCorrect(
    String child,
    String prompt,
    EnglishCorrection body,
  ) => transport.write(
    'english-correct-$child-$prompt',
    (key) => api.englishCorrect(child, prompt, key, body),
    body: body,
  );

  @override
  Future<void> englishRetry(String child, String prompt, bool different) =>
      transport.write(
        'english-retry-$child-$prompt-$different',
        (key) => api.englishRetry(child, prompt, different, key),
      );
}
