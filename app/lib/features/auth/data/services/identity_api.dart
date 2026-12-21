import 'package:dio/dio.dart' hide Headers;
import 'package:retrofit/retrofit.dart';

import 'package:ai_tutor/core/api/api_transport.dart';

import '../models/identity_dto.dart';

import 'package:ai_tutor/features/settings/data/models/family_dto.dart';

part 'identity_api.g.dart';

@RestApi()
abstract class IdentityApi {
  factory IdentityApi(Dio dio) = _IdentityApi;

  @GET('me')
  Future<ActorDto> actor(@Header('Authorization') String? credential);

  @POST('device-session')
  Future<PairingToken> migrateDevice();

  @DELETE('device-session')
  Future<void> endDevice();

  @POST('parent-access')
  Future<ActorDto> requestParentAccess(
    @Header('Authorization') String? credential,
  );

  @POST('parent-access')
  Future<ActorDto> acceptParentInvitation(
    @Header('Authorization') String? credential,
    @Body() InvitationEntryDto invitation,
  );

  @POST('parent-access/requests')
  Future<void> registerParent(@Header('Authorization') String credential);

  @GET('parent-access/requests')
  Future<List<ParentAccessDto>> parentAccessRequests();

  @POST('parent-access/requests/{id}/approve')
  Future<void> approveParentAccess(@Path() String id);

  @GET('workspace')
  Future<WorkspaceOptionsDto> workspaceOptions();

  @GET('workspace/children')
  Future<List<ChildDto>> workspaceChildren(
    @Query('after') String? after,
    @Query('limit') int limit,
  );

  @POST('children/{id}/workspace')
  Future<PairingToken> openChildWorkspace(
    @Path() String id,
    @Header('Idempotency-Key') String key,
  );

  @PUT('workspace/pin')
  Future<void> setWorkspacePin(@Body() PinRequest body);

  @POST('workspace/unlock')
  Future<WorkspaceGrantDto> unlockWorkspace(
    @Body() PinRequest body,
    @Header('X-Workspace-Session') String? session,
  );

  @GET('workspace/unlock')
  Future<WorkspaceGrantDto> resumeWorkspace(
    @Header('X-Workspace-Session') String session,
  );

  @DELETE('workspace/unlock')
  Future<void> lockWorkspace();

  @POST('pairings/redeem')
  @Extra({anonymousRequest: true})
  Future<PairingToken> redeem(
    @Header('Idempotency-Key') String key,
    @Body() RedeemCode body,
  );
}
