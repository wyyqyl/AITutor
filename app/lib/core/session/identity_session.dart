import 'dart:async';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/features/auth/data/models/identity.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:ai_tutor/features/auth/data/repositories/identity_repository.dart';

part 'identity_session.g.dart';

@Riverpod(keepAlive: true)
IdentitySession identitySession(Ref ref) {
  final session = IdentitySession(
    () => ref.read(identityRepositoryProvider.future),
  );
  ref.onDispose(session.dispose);
  return session;
}

class IdentitySession extends ChangeNotifier {
  IdentitySession(this._openRepository);

  final Future<IdentityRepository> Function() _openRepository;
  IdentityRepository? _repository;
  Future<void>? _connection;
  Future<void>? _ending;
  IdentityActor? _actor;
  String? _entryFailure;
  bool? _childEntry;
  bool _disposed = false;
  int _generation = 0;
  Timer? _workspaceExpiry;
  IdentityActor? _lockedChild;

  IdentityActor? get actor => _actor;
  bool? get workspaceIsParent => actor?.isParent;
  bool get canManageChildren =>
      actor?.isParent == true && workspaceIsParent == true;
  bool get connected => _repository != null && _ending == null;
  bool? get childEntry => _childEntry;
  IdentityRepository get repository => _repository!;

  String? takeEntryFailure() {
    final failure = _entryFailure;
    _entryFailure = null;
    return failure;
  }

  Future<void> connect() async {
    await _ending;
    if (_repository != null) return;
    await (_connection ??= _open());
  }

  Future<void> _open() async {
    try {
      final repository = await _openRepository();
      if (_disposed) return;
      final restored = await repository.restore();
      if (_disposed) return;
      _repository = repository;
      if (restored != null) signedIn(restored);
    } finally {
      _connection = null;
    }
  }

  void signedIn(IdentityActor actor) {
    if (_disposed) return;
    _workspaceExpiry?.cancel();
    _workspaceExpiry = null;
    _lockedChild = null;
    _generation++;
    _childEntry = !actor.isParent;
    _actor = actor;
    notifyListeners();
  }

  Future<T> request<T, R>(
    Future<R> dependency,
    Future<T> Function(R) work,
  ) async {
    if (actor == null) throw const IdentityFailure('AUTH_REQUIRED');
    final generation = _generation;
    try {
      final repository = await dependency;
      _requireGeneration(generation);
      final result = await work(repository);
      _requireGeneration(generation);
      return result;
    } on IdentityFailure catch (failure) {
      if (generation == _generation) {
        if ((failure.code == 'WORKSPACE_LOCKED' ||
                failure.code == 'REAUTH_REQUIRED') &&
            _lockedChild != null) {
          _relockWorkspace();
        } else if (failure.code == 'AUTH_REQUIRED' ||
            failure.code == 'REAUTH_REQUIRED') {
          await signOut(failure: failure.code);
        }
      }
      rethrow;
    }
  }

  Future<T> withIdentity<T>(Future<T> Function(IdentityRepository) work) async {
    if (actor == null) throw const IdentityFailure('AUTH_REQUIRED');
    return request(Future.value(repository), work);
  }

  void _requireGeneration(int generation) {
    if (_disposed || generation != _generation) {
      throw const IdentityFailure('AUTH_REQUIRED');
    }
  }

  Future<void> switchToChild(String id) async {
    final token = await withIdentity(
      (repository) => repository.childWorkspaceToken(id),
    );
    try {
      signedIn(await repository.activateChildWorkspace(token, id));
    } catch (_) {
      await signOut(asChild: true);
      rethrow;
    }
  }

  Future<void> unlockParent(String pin) async {
    final child = actor;
    if (child == null || child.isParent) {
      throw const IdentityFailure('AUTH_REQUIRED');
    }
    final grant = await withIdentity(
      (repository) => repository.unlockParentWorkspace(pin),
    );
    signedIn(grant.actor);
    _lockedChild = child;
    _workspaceExpiry = Timer(
      grant.expiresAt.difference(DateTime.now()),
      _relockWorkspace,
    );
  }

  void _relockWorkspace() {
    final child = _lockedChild;
    if (_disposed || child == null) return;
    repository.forgetWorkspaceUnlock();
    signedIn(child);
  }

  void returnToChild() => _relockWorkspace();

  Future<void> signOut({String? failure, bool? asChild}) async {
    final current = actor;
    if (current == null) return;
    _generation++;
    _workspaceExpiry?.cancel();
    _workspaceExpiry = null;
    _lockedChild = null;
    _childEntry = asChild ?? !current.isParent;
    _actor = null;
    _entryFailure = failure;
    _ending = _closeSession();
    await _ending;
    _ending = null;
    if (!_disposed) notifyListeners();
  }

  Future<void> _closeSession() async {
    try {
      await _repository?.signOut();
    } catch (_) {
      _repository = null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _workspaceExpiry?.cancel();
    super.dispose();
  }
}
