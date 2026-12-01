import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import '../models/family_access_dto.dart';

part 'family_access_api.g.dart';

@RestApi()
abstract class FamilyAccessApi {
  factory FamilyAccessApi(Dio dio) = _FamilyAccessApi;

  @GET('family/access')
  Future<FamilyAccessDto> overview();

  @POST('family/invitations')
  Future<FamilyInviteLinkDto> invite(@Body() CreateFamilyInviteDto body);

  @DELETE('family/invitations/{id}')
  Future<void> cancel(@Path() String id);

  @PUT('family/parents/{id}')
  Future<void> update(@Path() String id, @Body() UpdateFamilyGrantsDto body);

  @DELETE('family/parents/{id}')
  Future<void> revoke(@Path() String id);
}
