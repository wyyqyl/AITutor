import 'dart:typed_data';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/service_providers.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../models/task_models.dart';
import '../services/task_api.dart';

part 'task_repository.g.dart';

abstract interface class TaskRepository {
  Future<List<HouseholdTask>> tasks();
  Future<HouseholdTask> save(HouseholdTask task);
  Future<ExerciseDraftJobs> draftJobs();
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
  Future<ExercisePdfPreview> previewPdf(int page, Uint8List bytes);
  Future<HouseholdTask> retryAudio(HouseholdTask task, AudioIssue issue);
  Future<Uint8List> previewDictationAudio(HouseholdTask task, AudioIssue clip);
  Future<List<AssignedTask>> childTasks(String child);
  Future<DictationSetup> dictationSetup(String child, String assignment);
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
  Future<ExercisePdfPreview> previewPdf(int page, Uint8List bytes) =>
      transport.read(() => api.previewPdf(page, 'application/pdf', bytes));
  @override
  Future<HouseholdTask> retryAudio(HouseholdTask task, AudioIssue issue) =>
      transport.read(
        () =>
            api.retryAudio(task.id!, task.version, issue.position, issue.voice),
      );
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
  Future<DictationSetup> dictationSetup(String child, String assignment) =>
      transport.read(() => api.dictationSetup(child, assignment));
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
}
