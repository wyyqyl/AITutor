import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../data/models/family_access_dto.dart';
import '../../data/repositories/family_access_repository.dart';

part 'family_access_view_model.g.dart';

@riverpod
class FamilyAccessViewModel extends _$FamilyAccessViewModel {
  @override
  Future<FamilyAccessDto> build(IdentitySession session) => session.request(
    ref.watch(familyAccessRepositoryProvider.future),
    (repo) => repo.overview(),
  );

  Future<Uri> invite(String email, Set<String> children) => _change(
    (repo) => repo.invite(
      CreateFamilyInviteDto(email: email, children: children.toList()),
    ),
  );

  Future<void> updateGrants(String id, Set<String> children) => _change(
    (repo) =>
        repo.update(id, UpdateFamilyGrantsDto(children: children.toList())),
  );

  Future<void> cancel(String id) => _change((repo) => repo.cancel(id));

  Future<void> revoke(String id) => _change((repo) => repo.revoke(id));

  Future<T> _change<T>(
    Future<T> Function(FamilyAccessRepository) action,
  ) async {
    final result = await session.request(
      ref.read(familyAccessRepositoryProvider.future),
      action,
    );
    if (ref.mounted) ref.invalidateSelf();
    return result;
  }
}
