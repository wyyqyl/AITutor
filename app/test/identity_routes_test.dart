import 'dart:async';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/navigation/identity_routes.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/navigation/paths.dart';
import 'package:ai_tutor/features/auth/data/models/identity.dart';
import 'package:ai_tutor/features/auth/data/repositories/identity_repository.dart';
import 'package:flutter_test/flutter_test.dart';

class _SharedDevice implements IdentityRepository {
  bool locked = false;
  RestoredIdentity? restored = (
    actor: (isParent: false, childId: 'child'),
    workspace: null,
  );

  @override
  Future<RestoredIdentity?> restore() async => restored;

  @override
  Future<IdentityActor> unlockParentWorkspace(String pin) async =>
      (isParent: true, childId: null);

  @override
  void forgetWorkspaceUnlock() => locked = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late IdentitySession session;

  setUp(
    () => session = IdentitySession(
      () async => throw StateError('Sign-in is outside these routing tests'),
    ),
  );
  tearDown(() => session.dispose());

  String? redirect(String path) => redirectIdentity(session, Uri.parse(path));

  test(
    'startup waits for a parent before redirecting the original page',
    () async {
      final device = _SharedDevice()
        ..restored = (actor: (isParent: true, childId: null), workspace: null);
      final ready = Completer<IdentityRepository>();
      final parent = IdentitySession(() => ready.future);
      addTearDown(parent.dispose);
      final redirect = restoreRoute(
        parent,
        Uri.parse('/progress/detail?child=test'),
      );
      ready.complete(device);
      expect(await redirect, isNull);
      expect(parent.canManageChildren, isTrue);
      expect(redirectIdentity(parent, Uri.parse('/library')), isNull);
      expect(redirectIdentity(parent, Uri.parse('/today')), '/progress');
    },
  );

  testWidgets('restored parent access persists until revoked', (tester) async {
    final device = _SharedDevice()
      ..restored = (
        actor: (isParent: false, childId: 'child'),
        workspace: (isParent: true, childId: null),
      );
    final shared = IdentitySession(() => Future.value(device));
    addTearDown(shared.dispose);
    expect(await restoreRoute(shared, Uri.parse('/library')), isNull);
    expect(shared.canManageChildren, isTrue);
    await tester.pump(const Duration(days: 120));
    expect(shared.canManageChildren, isTrue);
    const failure = IdentityFailure('WORKSPACE_LOCKED');
    await expectLater(
      shared.withIdentity((_) async => throw failure),
      throwsA(same(failure)),
    );
    expect(shared.actor?.childId, 'child');
    expect(device.locked, isTrue);
    expect(redirectIdentity(shared, Uri.parse('/library')), '/today');
  });

  test('protected home and settings require sign-in', () {
    expect(redirect(identitySignInPath), isNull);
    expect(redirect('$identityChildrenPath/other-child'), identitySignInPath);
    expect(redirect('/library'), identitySignInPath);
    expect(redirect('/today'), '$identitySignInPath?role=child');
    expect(redirect('/characters'), '$identitySignInPath?role=child');
  });

  test('parent sign-in opens Home and allows family settings', () {
    session.signedIn((isParent: true, childId: null));
    expect(redirect(identitySignInPath), '/progress');
    expect(redirect('/library'), isNull);
    expect(redirect('/today/practice'), '/progress');
    expect(redirect('/characters'), '/progress');
    expect(redirect(identitySettingsPath), isNull);
    expect(redirect('$identityChildrenPath/child-id'), isNull);
  });

  test('child sign-in opens Home and family routes redirect to Settings', () {
    session.signedIn((isParent: false, childId: 'own-child'));
    expect(redirect('$identitySignInPath?role=child'), '/today');
    expect(redirect('$identitySignInPath?child=target'), '/today');
    expect(redirect('/today/practice'), isNull);
    expect(redirect('/tutor'), isNull);
    expect(redirect('/characters'), isNull);
    expect(redirect('/library'), '/today');
    expect(redirect(identitySettingsPath), isNull);
    expect(redirect('$identityChildrenPath/other-child'), identitySettingsPath);
  });

  test('a signed-out device cannot call the repository', () async {
    await expectLater(
      session.request(
        Future.value(null),
        (_) async => fail('guest reached the repository'),
      ),
      throwsA(
        isA<IdentityFailure>().having(
          (error) => error.code,
          'code',
          'AUTH_REQUIRED',
        ),
      ),
    );
    session.signedIn((isParent: false, childId: 'own-child'));
    await session.signOut();
    expect(redirect('/tutor'), '$identitySignInPath?role=child');
    expect(redirect(identitySettingsPath), '$identitySignInPath?role=child');
  });

  test(
    'fresh authentication blocks only the protected parent action',
    () async {
      session.signedIn((isParent: true, childId: null));
      const failure = IdentityFailure('REAUTH_REQUIRED');
      await expectLater(
        session.request(Future.value(null), (_) async => throw failure),
        throwsA(same(failure)),
      );
      expect(session.actor?.isParent, isTrue);
      expect(redirect('/library'), isNull);
      expect(
        await session.request(Future.value(null), (_) async => 'ready'),
        'ready',
      );
    },
  );

  test('a rejected identity still loses access to protected routes', () async {
    session.signedIn((isParent: true, childId: null));
    const failure = IdentityFailure('AUTH_REQUIRED');
    await expectLater(
      session.request(Future.value(null), (_) async => throw failure),
      throwsA(same(failure)),
    );
    expect(session.actor, isNull);
    expect(redirect('/library'), identitySignInPath);
  });

  test('an override challenge keeps the PIN workspace open', () async {
    final device = _SharedDevice();
    final childSession = IdentitySession(() async => device);
    addTearDown(childSession.dispose);
    await childSession.connect();
    await childSession.unlockParent('123456');
    expect(childSession.canManageChildren, isTrue);

    const failure = IdentityFailure('REAUTH_REQUIRED');
    await expectLater(
      childSession.withIdentity((_) async => throw failure),
      throwsA(same(failure)),
    );
    expect(device.locked, isFalse);
    expect(childSession.canManageChildren, isTrue);
  });

  test(
    'a response from the previous workspace is discarded after switching',
    () async {
      session.signedIn((isParent: true, childId: null));
      final started = Completer<void>();
      final pending = Completer<String>();
      final operation = session.request(Future.value(null), (_) {
        started.complete();
        return pending.future;
      });
      await started.future;

      session.signedIn((isParent: false, childId: 'own-child'));
      pending.complete('parent-only response');
      await expectLater(
        operation,
        throwsA(
          isA<IdentityFailure>().having(
            (error) => error.code,
            'code',
            'AUTH_REQUIRED',
          ),
        ),
      );
      expect(session.actor?.childId, 'own-child');
      expect(redirect('/library'), '/today');
    },
  );
}
