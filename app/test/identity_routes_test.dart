import 'dart:async';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/navigation/identity_routes.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/navigation/paths.dart';
import 'package:flutter_test/flutter_test.dart';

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
  });

  test('parent sign-in opens Home and allows family settings', () {
    session.signedIn((isParent: true, childId: null));
    expect(redirect(identitySignInPath), '/progress');
    expect(redirect('/library'), isNull);
    expect(redirect('/today/practice'), '/progress');
    expect(redirect(identitySettingsPath), isNull);
    expect(redirect('$identityChildrenPath/child-id'), isNull);
  });

  test('child sign-in opens Home and family routes redirect to Settings', () {
    session.signedIn((isParent: false, childId: 'own-child'));
    expect(redirect('$identitySignInPath?role=child'), '/today');
    expect(redirect('$identitySignInPath?child=target'), '/today');
    expect(redirect('/today/practice'), isNull);
    expect(redirect('/tutor'), isNull);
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
