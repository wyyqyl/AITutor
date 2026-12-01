import 'dart:typed_data';

import 'package:dio/dio.dart' hide Headers;
import 'package:retrofit/retrofit.dart';

import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';
import 'package:ai_tutor/features/progress/data/models/progress_contract.dart';

import '../models/progress_dto.dart';

part 'progress_api.g.dart';

@RestApi()
abstract class ProgressApi {
  factory ProgressApi(Dio dio) = _ProgressApi;

  @GET('children/{child}/progress/activity')
  Future<ProgressActivity> activity(
    @Path() String child,
    @Query('period') String period,
    @Query('date') String? date,
  );

  @GET('children/{child}/reviews/queue')
  Future<ProgressMap> memory(@Path() String child);

  @GET('children/{child}/evidence')
  Future<List<EvidenceEntry>> evidence(
    @Path() String child,
    @Query('language') String language,
    @Query('before') String? before,
    @Query('limit') int limit,
    @Query('group') String? task,
    @Query('independent') bool independent,
    @Query('period') String? period,
    @Query('date') String? date,
    @Query('subject') String? subject,
    @Query('outcome') String? outcome,
  );

  @GET('children/{child}/reviews/questions')
  Future<List<PracticeQuestion>> dueQuestions(
    @Path() String child,
    @Query('subject') String subject,
    @Query('language') String language,
  );

  @GET('children/{child}/reviews/questions/{item}/audio/{voice}')
  @DioResponseType(ResponseType.bytes)
  Future<Uint8List> dueQuestionAudio(
    @Path() String child,
    @Path() String item,
    @Path() String voice,
  );

  @POST('attempts/{id}/corrections')
  Future<void> correct(
    @Path() String id,
    @Header('Idempotency-Key') String key,
    @Body() CorrectEvidence body,
  );

  @GET('children/{child}/policy')
  Future<FocusPolicy> policy(@Path() String child);

  @GET('children/{child}/policy/usage')
  Future<FocusUsage> usage(@Path() String child);

  @PUT('children/{child}/policy')
  Future<void> updatePolicy(
    @Path() String child,
    @Header('Idempotency-Key') String key,
    @Body() UpdatePolicy body,
  );
}
