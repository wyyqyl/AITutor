import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../data/models/family.dart';
import '../../data/repositories/family_repository.dart';
import '../../data/repositories/parent_child_preference.dart';

part 'family_view_models.g.dart';

@riverpod
Future<List<Child>> familyChildren(Ref ref, IdentitySession session) =>
    session.request(ref.watch(familyRepositoryProvider.future), (repo) async {
      final children = <Child>[];
      const pageSize = 100;
      while (true) {
        final page = await repo.children(
          after: children.lastOrNull?.id,
          limit: pageSize,
        );
        children.addAll(page);
        if (page.length < pageSize) break;
      }
      children.sort(
        (a, b) => a.alias.toLowerCase().compareTo(b.alias.toLowerCase()),
      );
      return List.unmodifiable(children);
    });

@riverpod
Future<Child> familyChild(Ref ref, IdentitySession session, String id) =>
    session.request(
      ref.watch(familyRepositoryProvider.future),
      (repo) => repo.child(id),
    );

@Riverpod(keepAlive: true)
class ParentChildSelection extends _$ParentChildSelection {
  @override
  Future<String?> build(IdentitySession session) =>
      ref.watch(parentChildPreferenceProvider).read();

  Future<void> select(String id) {
    state = AsyncData(id);
    return ref.read(parentChildPreferenceProvider).write(id);
  }
}

Child selectedChild(List<Child> children, String? id) =>
    children.where((child) => child.id == id).firstOrNull ??
    children.where((child) => child.enabled).firstOrNull ??
    children.first;

typedef FamilyActionState = ({bool busy, Object? error});

@riverpod
class FamilySettingsViewModel extends _$FamilySettingsViewModel {
  @override
  FamilyActionState build(IdentitySession session) =>
      (busy: false, error: null);

  Future<Child?> create(String alias, int grade, String avatar) =>
      _save((repo) => repo.createChild(alias, grade, avatar));

  Future<Child?> edit(Child value) => _save((repo) => repo.editChild(value));

  Future<Child?> _save(Future<Child> Function(FamilyRepository) save) async {
    if (state.busy) return null;
    state = (busy: true, error: null);
    try {
      final child = await session.request(
        ref.read(familyRepositoryProvider.future),
        save,
      );
      if (ref.mounted) {
        ref.invalidate(familyChildrenProvider(session));
        ref.invalidate(familyChildProvider(session, child.id));
        ref.invalidate(childDetailsProvider(session, child.id));
        ref.invalidate(childSettingsViewModelProvider(session, child.id));
        state = (busy: false, error: null);
      }
      return child;
    } catch (error) {
      if (ref.mounted) state = (busy: false, error: error);
      return null;
    }
  }
}

typedef ChildDetails = ({Child child, List<PairedDevice> devices});

@riverpod
Future<ChildDetails> childDetails(
  Ref ref,
  IdentitySession session,
  String id,
) async {
  final repo = ref.watch(familyRepositoryProvider.future);
  return (
    child: await session.request(repo, (r) => r.child(id)),
    devices: List<PairedDevice>.unmodifiable(
      await session.request(repo, (r) => r.devices(id)),
    ),
  );
}

typedef ChildActionState = ({bool busy, Object? error, Pairing? pairing});

@riverpod
class ChildSettingsViewModel extends _$ChildSettingsViewModel {
  @override
  ChildActionState build(IdentitySession session, String childId) =>
      (busy: false, error: null, pairing: null);

  void refresh() {
    state = (busy: state.busy, error: null, pairing: state.pairing);
    ref.invalidate(childDetailsProvider(session, childId));
  }

  Future<void> revoke(String deviceId) => _mutate((repo) async {
    await repo.revokeDevice(deviceId);
    return state.pairing;
  }, refreshDetails: true);

  Future<void> createCode() => _mutate((repo) => repo.issuePairing(childId));

  Future<void> _mutate(
    Future<Pairing?> Function(FamilyRepository) change, {
    bool refreshDetails = false,
  }) async {
    if (state.busy) return;
    final original = state.pairing;
    state = (busy: true, error: null, pairing: original);
    try {
      final pairing = await session.request(
        ref.read(familyRepositoryProvider.future),
        change,
      );
      if (!ref.mounted) return;
      state = (busy: false, error: null, pairing: pairing);
      if (refreshDetails) refresh();
    } catch (error) {
      if (ref.mounted) state = (busy: false, error: error, pairing: original);
    }
  }
}
