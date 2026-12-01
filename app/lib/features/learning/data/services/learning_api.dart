import 'dart:typed_data';

import 'package:dio/dio.dart' hide Headers;
import 'package:retrofit/retrofit.dart';

import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';

import '../models/learning_dto.dart';

part 'learning_api.g.dart';

@RestApi()
abstract class LearningApi {
  factory LearningApi(Dio dio) = _LearningApi;

  @POST('children/{child}/practice-sets/{practice}/next')
  Future<AssignedPracticeDto> assigned(
    @Path() String child,
    @Path() String practice,
    @Body() PracticeVersion version,
  );

  @POST('children/{child}/practice-sets/{practice}/exam')
  Future<AssignedPracticeDto> exam(
    @Path() String child,
    @Path() String practice,
    @Body() ExamCommand command,
  );

  @POST('children/{child}/reviews/open')
  Future<List<ReviewPracticeDto>> openReviews(
    @Path() String child,
    @Query('language') String language,
  );

  @POST('children/{child}/reviews/submit')
  Future<List<PracticeResult>> submitReviews(
    @Path() String child,
    @Header('Idempotency-Key') String key,
    @Body() List<ReviewAnswer> answers,
  );

  @POST('children/{child}/reviews/next')
  Future<ReviewPracticeDto> dueReview(
    @Path() String child,
    @Query('language') String language,
    @Header('Idempotency-Key') String key,
  );

  @GET('children/{child}/math/practice')
  Future<PracticeDeckDto> math(
    @Path() String child,
    @Query('language') String language,
    @Query('position') int? position,
  );

  @GET('children/{child}/practice/{deck}')
  Future<PracticeDeckDto> subject(
    @Path() String child,
    @Path() String deck,
    @Query('language') String language,
    @Query('position') int? position,
  );

  @POST('children/{child}/exercises')
  Future<ExerciseDto> open(
    @Path() String child,
    @Header('Idempotency-Key') String key,
    @Body() OpenExercise body,
  );

  @PUT('children/{child}/practice/dictation/rounds/{round}')
  Future<void> dictationRound(@Path() String child, @Path() int round);

  @POST('children/{child}/exercises/{exercise}/attempts')
  Future<PracticeResult> submit(
    @Path() String child,
    @Path() String exercise,
    @Header('Idempotency-Key') String key,
    @Body() SubmitAnswer body,
  );

  @PUT('children/{child}/exercises/{exercise}/answer-draft')
  Future<void> saveDraft(
    @Path() String child,
    @Path() String exercise,
    @Body() AnswerDraft body,
  );

  @GET('children/{child}/exercises/{exercise}/audio/{voice}')
  @DioResponseType(ResponseType.bytes)
  Future<Uint8List> audio(
    @Path() String child,
    @Path() String exercise,
    @Path() String voice,
  );

  @GET('children/{child}/evidence/{attempt}/audio/{voice}')
  @DioResponseType(ResponseType.bytes)
  Future<Uint8List> evidenceAudio(
    @Path() String child,
    @Path() String attempt,
    @Path() String voice,
  );

  @POST('children/{child}/exercises/{exercise}/hint')
  Future<HintDto> hint(
    @Path() String child,
    @Path() String exercise,
    @Query('language') String language,
    @Query('level') int level,
    @Header('Idempotency-Key') String key,
  );

  @GET('children/{child}/exercises/{exercise}/solution')
  Future<SolutionDto> solution(
    @Path() String child,
    @Path() String exercise,
    @Query('language') String language,
  );
}
