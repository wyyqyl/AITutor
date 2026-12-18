import 'dart:typed_data';

import 'package:dio/dio.dart' hide Headers;
import 'package:retrofit/retrofit.dart';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/features/materials/data/models/material_contract.dart';

import '../models/material_dto.dart';

part 'material_api.g.dart';

@RestApi()
abstract class MaterialApi {
  factory MaterialApi(Dio dio) = _MaterialApi;

  @POST('children/{child}/homework/{session}/captures')
  @Extra({uploadRequest: true})
  Future<SchoolMaterial> capture(
    @Path() String child,
    @Path() String session,
    @Query('kind') String kind,
    @Header('Idempotency-Key') String key,
    @Header('Content-Type') String mime,
    @Body() List<int> data,
    @Header('X-Material-Name') String? filename,
  );

  @GET('children/{child}/homework/{session}/captures/{id}')
  Future<SchoolReview> readCapture(
    @Path() String child,
    @Path() String session,
    @Path() String id,
  );

  @GET('children/{child}/homework/{session}/captures/{id}/preview')
  @DioResponseType(ResponseType.bytes)
  Future<Uint8List> capturePreview(
    @Path() String child,
    @Path() String session,
    @Path() String id,
    @Query('page') int? page,
  );

  @POST('children/{child}/homework/{session}/captures/{id}/confirm')
  Future<SchoolMaterial> confirm(
    @Path() String child,
    @Path() String session,
    @Path() String id,
    @Header('Idempotency-Key') String key,
    @Body() MaterialEdit body,
  );
}
