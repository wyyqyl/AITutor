import 'package:dio/dio.dart' hide Headers;
import 'package:retrofit/retrofit.dart';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/features/materials/data/models/material_contract.dart';
import 'package:ai_tutor/features/tutor/data/models/tutor_contract.dart';

import '../models/tutor_dto.dart';

part 'tutor_api.g.dart';

@RestApi()
abstract class TutorApi {
  factory TutorApi(Dio dio) = _TutorApi;

  @POST('children/{child}/homework')
  Future<HomeworkState> openCaptureSession(
    @Path() String child,
    @Header('Idempotency-Key') String key,
    @Body() OpenHomework body,
  );

  @POST('children/{child}/focus/sessions/{session}/commands')
  Future<HomeworkState> command(
    @Path() String child,
    @Path() String session,
    @Header('Idempotency-Key') String key,
    @Body() FocusCommand body,
  );

  @GET('children/{child}/tutor/lessons/active')
  Future<TutorLesson?> active(@Path() String child);

  @POST('children/{child}/tutor/lessons')
  @Extra({tutorReplyRequest: true})
  Future<TutorLesson> start(
    @Path() String child,
    @Header('Idempotency-Key') String key,
    @Body() StartLesson body,
  );

  @GET('children/{child}/tutor/lessons/{session}')
  Future<TutorLesson> getLesson(@Path() String child, @Path() String session);

  @POST('children/{child}/tutor/lessons/{session}/turns')
  @Extra({tutorReplyRequest: true})
  Future<TutorLesson> turn(
    @Path() String child,
    @Path() String session,
    @Header('Idempotency-Key') String key,
    @Body() SubmitTurn body,
  );

  @POST('children/{child}/tutor/lessons/{session}/recover')
  Future<TutorLesson> recover(@Path() String child, @Path() String session);

  @POST('children/{child}/tutor/lessons/{session}/voice')
  Future<TutorVoiceWindow> voiceWindow(
    @Path() String child,
    @Path() String session,
    @Header('Idempotency-Key') String key,
  );

  @GET('children/{child}/tutor/history')
  Future<List<TutorHistoryEntry>> history(@Path() String child);

  @GET('children/{child}/tutor/conversations')
  Future<List<TutorConversationSummary>> conversations(
    @Path() String child,
    @Query('before') String? before,
    @Query('before_id') String? beforeId,
  );

  @GET('children/{child}/tutor/conversations/{session}')
  Future<TutorConversation> conversation(
    @Path() String child,
    @Path() String session,
  );
}
