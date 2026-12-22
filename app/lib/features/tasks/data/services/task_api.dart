import 'dart:typed_data';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import '../models/task_models.dart';

part 'task_api.g.dart';

@RestApi()
abstract class TaskApi {
  factory TaskApi(Dio dio) = _TaskApi;

  @GET('tasks')
  Future<List<HouseholdTask>> tasks();

  @POST('tasks')
  Future<HouseholdTask> create(
    @Header('Idempotency-Key') String key,
    @Body() HouseholdTask body,
  );

  @POST('tasks/draft/prompt')
  Future<ExercisePrompt> exercisePrompt(@Body() TaskDraft draft);

  @POST('tasks/draft/import')
  Future<HouseholdTask> importExercise(@Body() DraftImport body);

  @GET('tasks/draft-jobs')
  Future<ExerciseDraftJobs> draftJobs();

  @POST('tasks/draft-jobs')
  @Extra({uploadRequest: true})
  Future<ExerciseDraftJob> queueDraft(
    @Header('Idempotency-Key') String key,
    @Body() TaskDraft body,
  );

  @POST('tasks/draft-jobs/{job}/retry')
  Future<ExerciseDraftJob> retryDraft(
    @Path() String job,
    @Body() ExerciseDraftRetry body,
  );

  @DELETE('tasks/draft-jobs/{job}/notification')
  Future<void> muteDraft(@Path() String job);

  @PUT('tasks/{task}')
  Future<HouseholdTask> edit(@Path() String task, @Body() HouseholdTask body);

  @DELETE('tasks/{task}')
  Future<void> delete(@Path() String task);

  @POST('tasks/{task}/assignments')
  Future<List<AssignedTask>> assign(
    @Path() String task,
    @Body() TaskAssignment body,
  );

  @PUT('tasks/{task}/assignments/{assignment}')
  Future<AssignedTask> editAssignment(
    @Path() String task,
    @Path() String assignment,
    @Body() AssignmentEdit body,
  );

  @DELETE('tasks/{task}/assignments/{assignment}')
  Future<void> unassign(@Path() String task, @Path() String assignment);

  @POST('tasks/dictation/read-words')
  @Extra({uploadRequest: true})
  Future<DictationWords> readWords(@Body() DictationReferenceRequest body);

  @POST('tasks/dictation/preview-audio')
  @DioResponseType(ResponseType.bytes)
  Future<Uint8List> previewPassageAudio(@Body() PassagePreview body);

  @POST('tasks/draft/preview-pdf')
  @Extra({uploadRequest: true})
  Future<ExercisePdfPreview> previewPdf(
    @Query('page') int page,
    @Header('Content-Type') String contentType,
    @Body() Uint8List bytes,
  );

  @GET('tasks/{task}/audio/{version}/{position}/{voice}')
  @DioResponseType(ResponseType.bytes)
  Future<Uint8List> previewDictationAudio(
    @Path() String task,
    @Path() int version,
    @Path() int position,
    @Path() String voice,
  );

  @POST('tasks/{task}/audio/{version}/retry')
  Future<HouseholdTask> retryAudio(@Path() String task, @Path() int version);

  @GET('children/{child}/tasks')
  Future<List<AssignedTask>> childTasks(@Path() String child);

  @GET('children/{child}/tasks/{assignment}/dictation')
  Future<DictationSetup> dictationSetup(
    @Path() String child,
    @Path() String assignment,
    @Query('include_words') bool includeWords,
  );

  @POST('children/{child}/tasks/{assignment}/dictation')
  Future<DictationTurn> start(
    @Path() String child,
    @Path() String assignment,
    @Header('Idempotency-Key') String key,
    @Body() StartDictation body,
  );

  @PUT('children/{child}/tasks/{assignment}/dictation/{run}/options')
  Future<DictationTurn> setDictationOptions(
    @Path() String child,
    @Path() String assignment,
    @Path() String run,
    @Body() UpdateDictationOptions body,
  );

  @POST('children/{child}/tasks/{assignment}/dictation/{run}/next')
  Future<DictationTurn> next(
    @Path() String child,
    @Path() String assignment,
    @Path() String run,
    @Body() WordPosition position,
    @Query('manual') bool manual,
  );

  @PUT('children/{child}/tasks/{assignment}/dictation/{run}/pause')
  Future<DictationTurn> pauseExam(
    @Path() String child,
    @Path() String assignment,
    @Path() String run,
    @Body() DictationPause body,
  );

  @DELETE('children/{child}/tasks/{assignment}/dictation/{run}')
  Future<void> discardExam(
    @Path() String child,
    @Path() String assignment,
    @Path() String run,
  );

  @POST('children/{child}/tasks/{assignment}/dictation/{run}/previous')
  Future<DictationTurn> previous(
    @Path() String child,
    @Path() String assignment,
    @Path() String run,
    @Body() WordPosition position,
  );

  @PUT('children/{child}/tasks/{assignment}/dictation/{run}/position')
  Future<DictationTurn> selectWord(
    @Path() String child,
    @Path() String assignment,
    @Path() String run,
    @Body() WordPosition position,
  );

  @GET('children/{child}/tasks/{assignment}/dictation/{run}/reveal/{position}')
  Future<DictationTurn> reveal(
    @Path() String child,
    @Path() String assignment,
    @Path() String run,
    @Path() int position,
  );

  @POST('children/{child}/tasks/{assignment}/dictation/review-audio')
  @DioResponseType(ResponseType.bytes)
  Future<Uint8List> reviewAudio(
    @Path() String child,
    @Path() String assignment,
    @Body() ReviewAudio body,
  );

  @GET('children/{child}/tasks/{assignment}/dictation/{run}/audio/{position}')
  @DioResponseType(ResponseType.bytes)
  Future<Uint8List> audio(
    @Path() String child,
    @Path() String assignment,
    @Path() String run,
    @Path() int position,
  );

  @POST('children/{child}/tasks/{assignment}/english')
  Future<EnglishTurn> english(
    @Path() String child,
    @Path() String assignment,
    @Header('Idempotency-Key') String key,
    @Body() EnglishAction body,
  );
  @POST('children/{child}/tasks/{assignment}/english/{prompt}/audio')
  @DioResponseType(ResponseType.bytes)
  Future<Uint8List> englishAudio(
    @Path() String child,
    @Path() String assignment,
    @Path() String prompt,
    @Header('Idempotency-Key') String key,
    @Query('voice') String? voice,
    @Query('readings') int? readings,
    @Query('rate') double? rate,
  );
  @GET('children/{child}/english')
  Future<List<EnglishRecord>> englishHistory(@Path() String child);
  @POST('children/{child}/english/paper')
  Future<void> englishPaper(
    @Path() String child,
    @Header('Idempotency-Key') String key,
    @Body() EnglishPaper body,
  );
  @POST('children/{child}/english/{prompt}/correction')
  Future<void> englishCorrect(
    @Path() String child,
    @Path() String prompt,
    @Header('Idempotency-Key') String key,
    @Body() EnglishCorrection body,
  );

  @POST('children/{child}/english/{prompt}/retry')
  Future<void> englishRetry(
    @Path() String child,
    @Path() String prompt,
    @Query('different') bool different,
    @Header('Idempotency-Key') String key,
  );
}
