import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/features/auth/data/models/identity_dto.dart';
import 'package:ai_tutor/features/settings/data/models/family.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'workspace_view_model.g.dart';

@riverpod
Future<List<Child>> workspaceChildren(Ref ref, IdentitySession session) async {
  final children = await session.withIdentity(
    (repository) => repository.workspaceChildren(),
  );
  return [...children]
    ..sort((a, b) => a.alias.toLowerCase().compareTo(b.alias.toLowerCase()));
}

@riverpod
Future<WorkspaceOptionsDto> workspaceOptions(
  Ref ref,
  IdentitySession session,
) => session.withIdentity((repository) => repository.workspaceOptions());

@riverpod
Future<List<ParentAccessDto>> parentAccessRequests(
  Ref ref,
  IdentitySession session,
) => session.withIdentity((repository) => repository.parentAccessRequests());

@riverpod
WorkspaceCommands workspaceCommands(Ref ref, IdentitySession session) =>
    WorkspaceCommands(session);

class WorkspaceCommands {
  const WorkspaceCommands(this._session);

  final IdentitySession _session;

  Future<bool> canUnlock() async =>
      (await _session.withIdentity((repo) => repo.workspaceOptions()))
          .canUnlock;

  String? get passwordLinkEmail => _session.repository.passwordLinkEmail;

  Future<void> addPassword(String password) =>
      _session.withIdentity((repo) => repo.addPassword(password));

  Future<void> setPin(String pin) =>
      _session.withIdentity((repo) => repo.setWorkspacePin(pin));

  Future<void> approve(String id) =>
      _session.withIdentity((repo) => repo.approveParentAccess(id));
}
