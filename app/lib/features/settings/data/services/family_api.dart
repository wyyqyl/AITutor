import 'package:dio/dio.dart' hide Headers;
import 'package:retrofit/retrofit.dart';

import '../models/family_dto.dart';

part 'family_api.g.dart';

@RestApi()
abstract class FamilyApi {
  factory FamilyApi(Dio dio) = _FamilyApi;

  @GET('children/{id}')
  Future<ChildDto> child(@Path() String id);

  @GET('children')
  Future<List<ChildDto>> children(
    @Query('after') String? after,
    @Query('limit') int limit,
  );

  @POST('children')
  Future<ChildDto> createChild(
    @Header('Idempotency-Key') String key,
    @Body() CreateChild body,
  );

  @PUT('children/{id}')
  Future<ChildDto> editChild(@Path() String id, @Body() EditChild body);

  @POST('children/{id}/pairings')
  Future<PairingDto> issuePairing(
    @Path() String id,
    @Header('Idempotency-Key') String key,
  );

  @GET('children/{id}/devices')
  Future<List<DeviceDto>> devices(@Path() String id);

  @DELETE('devices/{id}')
  Future<void> revokeDevice(
    @Path() String id,
    @Header('Idempotency-Key') String key,
  );
}
