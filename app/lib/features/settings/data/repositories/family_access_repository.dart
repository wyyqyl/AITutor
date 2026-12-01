import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/navigation/paths.dart';
import 'package:ai_tutor/core/service_providers.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../models/family_access_dto.dart';
import '../services/family_access_api.dart';

part 'family_access_repository.g.dart';

abstract interface class FamilyAccessRepository {
  Future<FamilyAccessDto> overview();
  Future<Uri> invite(CreateFamilyInviteDto body);
  Future<void> cancel(String id);
  Future<void> update(String id, UpdateFamilyGrantsDto body);
  Future<void> revoke(String id);
}

@riverpod
Future<FamilyAccessRepository> familyAccessRepository(Ref ref) async {
  final transport = await ref.watch(apiTransportProvider.future);
  return _ServerFamilyAccess(transport, FamilyAccessApi(transport.dio));
}

class _ServerFamilyAccess implements FamilyAccessRepository {
  _ServerFamilyAccess(this._transport, this._api);
  final ApiTransport _transport;
  final FamilyAccessApi _api;

  @override
  Future<FamilyAccessDto> overview() => _transport.read(_api.overview);

  @override
  Future<Uri> invite(CreateFamilyInviteDto body) async {
    final result = await _transport.read(() => _api.invite(body));
    final landing = Uri(
      path: identitySignInPath,
      queryParameters: {'invite': result.token},
    );
    return Uri.parse(_transport.dio.options.baseUrl)
        .replace(path: '/', fragment: landing.toString());
  }

  @override
  Future<void> cancel(String id) => _transport.read(() => _api.cancel(id));

  @override
  Future<void> update(String id, UpdateFamilyGrantsDto body) =>
      _transport.read(() => _api.update(id, body));

  @override
  Future<void> revoke(String id) => _transport.read(() => _api.revoke(id));
}
