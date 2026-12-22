import 'package:ai_tutor/core/service_providers.dart';
import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/identity.dart';
import '../models/identity_dto.dart';

import 'package:ai_tutor/features/settings/data/models/family.dart';

import '../services/firebase_identity_service.dart';
import '../services/identity_api.dart';
import '../services/workspace_session.dart';

part 'identity_repository.g.dart';

abstract interface class IdentityRepository {
  Future<RestoredIdentity?> restore();
  Future<IdentityActor> signInParent(
    String email,
    String password, {
    String? invitation,
  });
  GoogleSignIn signInParentWithGoogle({String? invitation});
  Future<EmailVerification?> registerParent(String email, String password);
  String? get passwordLinkEmail;
  Future<void> addPassword(String password);
  Future<void> resetPassword(String email);
  Future<IdentityActor> pairDevice(String code);
  Future<List<ParentAccessDto>> parentAccessRequests();
  Future<void> approveParentAccess(String id);
  Future<WorkspaceOptionsDto> workspaceOptions();
  Future<List<Child>> workspaceChildren();
  Future<void> setWorkspacePin(String pin);
  Future<String> childWorkspaceToken(String id);
  Future<IdentityActor> activateChildWorkspace(String token, String id);
  Future<IdentityActor> unlockParentWorkspace(String pin);
  void forgetWorkspaceUnlock();
  Future<void> signOut();
}

@Riverpod(keepAlive: true)
Future<IdentityRepository> identityRepository(Ref ref) async {
  final credentials = ref.watch(identityCredentialsProvider.future);
  final transport = await ref.watch(apiTransportProvider.future);
  return FirebaseIdentityRepository(
    await credentials,
    transport,
    IdentityApi(transport.dio),
    WorkspaceSession(),
  );
}

class FirebaseIdentityRepository implements IdentityRepository {
  FirebaseIdentityRepository(
    this._credentials,
    this._transport,
    this._api,
    this._session,
  );

  final WorkspaceSession _session;

  final IdentityCredentials _credentials;
  final ApiTransport _transport;
  final IdentityApi _api;
  String? _pendingCode;
  String? _redemptionKey;
  final _workspacePreferences = SharedPreferencesAsync();

  @override
  Future<RestoredIdentity?> restore() async {
    if (!await _credentials.restore()) {
      _session.clear();
      return null;
    }
    try {
      var actor = await _currentActor();
      if (!actor.isParent && _credentials.deviceToken == null) {
        final session = await _transport.read(_api.migrateDevice);
        await _credentials.useDevice(session.deviceToken);
        final migrated = await _currentActor();
        if (migrated.isParent || migrated.childId != actor.childId) {
          throw const IdentityFailure('AUTH_REQUIRED');
        }
        actor = migrated;
      }
      final session = _session.id;
      if (actor.isParent || session == null) {
        _session.clear();
        return (actor: actor, workspace: null);
      }
      try {
        final grant = await _transport.read(
          () => _api.resumeWorkspace(session),
        );
        return (actor: actor, workspace: await _activateWorkspace(grant));
      } on IdentityFailure catch (error) {
        if (error.code != 'WORKSPACE_LOCKED') rethrow;
        forgetWorkspaceUnlock();
        return (actor: actor, workspace: null);
      }
    } on IdentityFailure catch (error) {
      if (error.code != 'AUTH_REQUIRED') rethrow;
      await signOut();
      return null;
    }
  }

  @override
  Future<void> signOut() => _leave();

  Future<void> _leave({String? nextDevice}) async {
    _session.clear();
    if (_transport.workspaceUnlocked) {
      try {
        await _transport.read(_api.lockWorkspace);
      } on IdentityFailure {
        // The browser marker was cleared even if the server is offline.
      } finally {
        forgetWorkspaceUnlock();
      }
    }
    if (_credentials.deviceToken != null &&
        _credentials.deviceToken != nextDevice) {
      try {
        await _transport.read(_api.endDevice);
      } on IdentityFailure {
        // Local sign-out must work when offline or already revoked.
      }
    }
    _transport.clear();
    _pendingCode = null;
    _redemptionKey = null;
    await _credentials.signOut();
  }

  @override
  Future<IdentityActor> signInParent(
    String email,
    String password, {
    String? invitation,
  }) async {
    await signOut();
    return _credentials.signIn(
      email,
      password,
      (token) => _parentActor(token, invitation),
    );
  }

  @override
  GoogleSignIn signInParentWithGoogle({String? invitation}) =>
      _credentials.googleSignIn((token) => _parentActor(token, invitation));

  Future<IdentityActor> _parentActor(String token, String? invitation) async {
    final authorization = 'Bearer $token';
    final actor = _actor(
      await _transport.read(
        () => invitation == null
            ? _api.requestParentAccess(authorization)
            : _api.acceptParentInvitation(
                authorization,
                InvitationEntryDto(token: invitation),
              ),
      ),
    );
    if (!actor.isParent) throw const IdentityFailure('PARENT_REQUIRED');
    return actor;
  }

  @override
  Future<EmailVerification?> registerParent(
    String email,
    String password,
  ) async {
    final (:token, :verification) = await _credentials.register(
      email,
      password,
    );
    try {
      await _transport.read(() => _api.registerParent('Bearer $token'));
      return verification;
    } on IdentityFailure {
      if (verification != null) {
        throw VerificationRequired('REGISTRATION_INCOMPLETE', verification);
      }
      throw const IdentityFailure('REGISTRATION_INCOMPLETE');
    } catch (_) {
      verification?.discard();
      rethrow;
    }
  }

  @override
  String? get passwordLinkEmail => _credentials.passwordLinkEmail;

  @override
  Future<void> addPassword(String password) =>
      _credentials.addPassword(password);

  @override
  Future<void> resetPassword(String email) => _credentials.resetPassword(email);

  @override
  Future<IdentityActor> pairDevice(String code) async {
    await _credentials.signOut();
    if (code != _pendingCode) {
      _pendingCode = code;
      _redemptionKey = newRequestKey();
    }
    try {
      final value = await _transport.read(
        () => _api.redeem(_redemptionKey!, RedeemCode(code: code)),
      );
      await _credentials.useDevice(value.deviceToken);
      final actor = await _currentActor();
      if (actor.isParent) throw const IdentityFailure('AUTH_REQUIRED');
      _pendingCode = null;
      _redemptionKey = null;
      return actor;
    } catch (_) {
      // Preserve the request key across a lost token or exchange response.
      await _credentials.signOut();
      rethrow;
    }
  }

  Future<IdentityActor> _currentActor() async =>
      _actor(await _transport.read(() => _api.actor(null)));

  @override
  Future<List<ParentAccessDto>> parentAccessRequests() =>
      _transport.read(_api.parentAccessRequests);

  @override
  Future<void> approveParentAccess(String id) =>
      _transport.read(() => _api.approveParentAccess(id));

  @override
  Future<WorkspaceOptionsDto> workspaceOptions() =>
      _transport.read(_api.workspaceOptions);

  @override
  Future<List<Child>> workspaceChildren() async {
    final children = <Child>[];
    while (true) {
      final page = await _transport.read(
        () => _api.workspaceChildren(children.lastOrNull?.id, 100),
      );
      children.addAll(page);
      if (page.length < 100) return children;
    }
  }

  @override
  Future<void> setWorkspacePin(String pin) =>
      _transport.read(() => _api.setWorkspacePin(PinRequest(pin: pin)));

  @override
  Future<String> childWorkspaceToken(String id) async {
    final setting = 'aitutor.shared-device.$id';
    var key = await _workspacePreferences.getString(setting);
    if (key == null) {
      key = newRequestKey();
      await _workspacePreferences.setString(setting, key);
    }
    final deviceKey = key;
    try {
      final device = await _transport.read(
        () => _api.openChildWorkspace(id, deviceKey),
      );
      return device.deviceToken;
    } on IdentityFailure catch (error) {
      if (error.code == 'WORKSPACE_DEVICE_REVOKED') {
        await _workspacePreferences.remove(setting);
      }
      rethrow;
    }
  }

  @override
  Future<IdentityActor> activateChildWorkspace(String token, String id) async {
    await _leave(nextDevice: token);
    await _credentials.useDevice(token);
    final child = await _currentActor();
    if (child.isParent || child.childId != id) {
      throw const IdentityFailure('AUTH_REQUIRED');
    }
    return child;
  }

  @override
  Future<IdentityActor> unlockParentWorkspace(String pin) async {
    final session = _session.create();
    final grant = await _transport.read(
      () => _api.unlockWorkspace(PinRequest(pin: pin), session),
    );
    final parent = await _activateWorkspace(grant);
    if (session != null) _session.save(session);
    return parent;
  }

  Future<IdentityActor> _activateWorkspace(WorkspaceGrantDto grant) async {
    _transport.setWorkspaceGrant(grant.token);
    try {
      final parent = await _currentActor();
      if (!parent.isParent) {
        throw const IdentityFailure('WORKSPACE_LOCKED');
      }
      return parent;
    } catch (_) {
      forgetWorkspaceUnlock();
      rethrow;
    }
  }

  @override
  void forgetWorkspaceUnlock() {
    _session.clear();
    _transport.setWorkspaceGrant(null);
  }

  static IdentityActor _actor(ActorDto value) =>
      (isParent: value.role == 'parent', childId: value.childId);
}
