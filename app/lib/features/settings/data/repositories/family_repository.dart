import 'package:ai_tutor/core/service_providers.dart';
import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../models/family.dart';
import '../models/family_dto.dart';
import '../services/family_api.dart';

part 'family_repository.g.dart';

abstract interface class FamilyRepository {
  Future<Child> child(String id);
  Future<List<Child>> children({String? after, int limit = 50});
  Future<Child> createChild(String alias, int grade, String avatar);
  Future<Child> editChild(Child value);
  Future<Pairing> issuePairing(String id);
  Future<List<PairedDevice>> devices(String id);
  Future<void> revokeDevice(String id);
}

@Riverpod(keepAlive: true)
Future<FamilyRepository> familyRepository(Ref ref) async {
  final transport = await ref.watch(apiTransportProvider.future);
  return ApiFamilyRepository(transport, FamilyApi(transport.dio));
}

class ApiFamilyRepository implements FamilyRepository {
  ApiFamilyRepository(this._transport, this._api);

  final ApiTransport _transport;
  final FamilyApi _api;

  @override
  Future<Child> child(String id) => _transport.read(() => _api.child(id));

  @override
  Future<List<Child>> children({String? after, int limit = 50}) =>
      _transport.read(() => _api.children(after, limit));

  @override
  Future<Child> createChild(String alias, int grade, String avatar) {
    final body = CreateChild(alias: alias, grade: grade, avatar: avatar);
    return _transport.write(
      'create-child',
      (key) => _api.createChild(key, body),
      body: body,
    );
  }

  @override
  Future<Child> editChild(Child value) => _transport.read(
    () => _api.editChild(
      value.id,
      EditChild(
        alias: value.alias,
        grade: value.grade,
        avatar: value.avatar,
        enabled: value.enabled,
        profileVersion: value.profileVersion,
      ),
    ),
  );

  @override
  Future<Pairing> issuePairing(String id) async {
    final result = await _transport.write(
      'issue-pairing:$id',
      (key) => _api.issuePairing(id, key),
    );
    return (code: result.code, expiry: result.expiresAt);
  }

  @override
  Future<List<PairedDevice>> devices(String id) async =>
      (await _transport.read(() => _api.devices(id)))
          .map(
            (record) => (
              id: record.id,
              createdAt: record.createdAt,
              revoked: record.revokedAt != null,
              shared: record.shared,
            ),
          )
          .toList();

  @override
  Future<void> revokeDevice(String id) =>
      _transport.write('revoke:$id', (key) => _api.revokeDevice(id, key));
}
