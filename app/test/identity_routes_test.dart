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

  @override
  Future<IdentityActor?> restore() async => (isParent: false, childId: 'child');

  @override
  Future<WorkspaceAccess> unlockParentWorkspace(String pin) async => (
    actor: (isParent: true, childId: null),
    expiresAt: DateTime.now().add(const Duration(minutes: 5)),
  );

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

  test('fresh authentication relocks a temporary parent workspace', () async {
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
    expect(device.locked, isTrue);
    expect(childSession.actor, (isParent: false, childId: 'child'));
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
