import 'dart:async';
import 'dart:convert';

import 'package:ai_tutor/core/service_config.dart';
import 'package:ai_tutor/core/service_providers.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/features/auth/data/services/firebase_identity_service.dart';
import 'package:ai_tutor/features/auth/data/services/identity_api.dart';
import 'package:ai_tutor/features/auth/data/repositories/identity_repository.dart';
import 'package:ai_tutor/features/auth/data/services/workspace_session.dart';
import 'package:ai_tutor/core/navigation/identity_routes.dart';
import 'package:ai_tutor/features/auth/data/models/identity_dto.dart';
import 'package:ai_tutor/features/auth/data/models/identity.dart';
import 'package:ai_tutor/features/tutor/data/models/tutor_dto.dart';
import 'package:ai_tutor/features/materials/data/services/material_api.dart';
import 'package:ai_tutor/features/settings/data/repositories/family_repository.dart';
import 'package:ai_tutor/features/tutor/data/services/tutor_api.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.handle);
  final FutureOr<ResponseBody> Function(RequestOptions, List<int>) handle;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => handle(
    options,
    await requestStream?.expand((bytes) => bytes).toList() ?? [],
  );

  @override
  void close({bool force = false}) {}
}

class _Session implements WorkspaceSession {
  @override
  String? id;
  @override
  String create() => 'synthetic-session';
  @override
  void save(String value) => id = value;
  @override
  void clear() => id = null;
}

class _Credentials implements IdentityCredentials {
  String? _token = 'parent-token';

  @override
  Future<({String token, EmailVerification? verification})> register(
    String email,
    String password,
  ) async => (token: 'signup-token', verification: null);

  @override
  Future<T> signIn<T extends Object>(
    String email,
    String password,
    Future<T> Function(String) authorize,
  ) async {
    final result = await authorize('candidate-token');
    _token = 'candidate-token';
    return result;
  }

  @override
  Future<bool> restore() async => _token != null;

  @override
  Future<String?> token() async => _token;

  @override
  Future<void> signOut() async => _token = null;

  @override
  String? get deviceToken => _token == 'child-token' ? _token : null;

  @override
  Future<void> useDevice(String token) async {
    expect(token, 'child-token');
    _token = token;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ResponseBody _json(Object? value, int status) => ResponseBody.fromString(
  jsonEncode(value),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

void main() {
  final localhost = Uri.parse('http://localhost:8780');

  setUp(() {
    final savedPreferences = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(
      () => SharedPreferencesAsyncPlatform.instance = savedPreferences,
    );
  });

  test('password sign-in checks the candidate before restoring access', () async {
    final credentials = _Credentials();
    final transport = ApiTransport(localhost, credentials.token);
    addTearDown(transport.close);
    var verified = false;
    transport.dio.httpClientAdapter = _Adapter((request, bytes) async {
      expect(await credentials.token(), isNull);
      expect(request.uri.path, '/api/v1/parent-access');
      expect(request.headers['Authorization'], 'Bearer candidate-token');
      expect(bytes, isEmpty);
      return verified
          ? _json({'role': 'parent'}, 200)
          : _json({'code': 'EMAIL_VERIFICATION_REQUIRED'}, 403);
    });
    final repo = FirebaseIdentityRepository(
      credentials,
      transport,
      IdentityApi(transport.dio),
      _Session(),
    );
    Future<IdentityActor> attempt() =>
        repo.signInParent('parent@example.test', 'synthetic-password');
    await expectLater(attempt(), throwsA(isA<IdentityFailure>()));
    expect(await credentials.token(), isNull);
    verified = true;
    expect((await attempt()).isParent, isTrue);
    expect(await credentials.token(), 'candidate-token');
  });

  test(
    'registration submits only the new Firebase token before sign-in',
    () async {
      final credentials = _Credentials();
      final transport = ApiTransport(localhost, credentials.token);
      addTearDown(transport.close);
      var calls = 0;
      transport.dio.httpClientAdapter = _Adapter((request, bytes) {
        calls++;
        expect(request.method, 'POST');
        expect(request.uri.path, '/api/v1/parent-access/requests');
        expect(request.headers['Authorization'], 'Bearer signup-token');
        expect(bytes, isEmpty);
        return _json(null, 204);
      });
      final repo = FirebaseIdentityRepository(
        credentials,
        transport,
        IdentityApi(transport.dio),
        _Session(),
      );
      await repo.registerParent('parent@example.test', 'synthetic-password');
      expect(calls, 1);
    },
  );

  test(
    'restore exchanges a legacy child login once and rechecks the saved device',
    () async {
      final credentials = _Credentials().._token = 'legacy-token';
      final transport = ApiTransport(localhost, credentials.token);
      addTearDown(transport.close);
      final calls = <String>[];
      transport.dio.httpClientAdapter = _Adapter((request, _) {
        calls.add('${request.uri.path} ${request.headers['Authorization']}');
        if (request.uri.path.endsWith('/device-session')) {
          expect(request.method, 'POST');
          return _json({'device_token': 'child-token'}, 200);
        }
        return _json({'role': 'child', 'child_id': 'child'}, 200);
      });
      final repo = FirebaseIdentityRepository(
        credentials,
        transport,
        IdentityApi(transport.dio),
        _Session(),
      );
      expect((await repo.restore())?.actor.childId, 'child');
      expect((await repo.restore())?.actor.childId, 'child');
      expect(calls, [
        '/api/v1/me Bearer legacy-token',
        '/api/v1/device-session Bearer legacy-token',
        '/api/v1/me Bearer child-token',
        '/api/v1/me Bearer child-token',
      ]);
    },
  );

  test('reloading restores the PIN workspace only after checking the same device and the grant', () async {
    final credentials = _Credentials().._token = 'child-token';
    final session = _Session();
    var denied = false;
    var resumes = 0;
    IdentitySession reload() {
      final transport = ApiTransport(localhost, credentials.token);
      addTearDown(transport.close);
      transport.dio.httpClientAdapter = _Adapter((options, bytes) {
        expect(options.headers['Authorization'], 'Bearer child-token');
        final grant = options.headers['X-Workspace-Unlock'];
        if (options.uri.path.endsWith('/me')) {
          if (grant == null) {
            return _json({'role': 'child', 'child_id': 'child'}, 200);
          }
          expect(grant, 'synthetic-grant');
          return _json({'role': 'parent'}, 200);
        }
        if (options.uri.path == '/api/v1/device-session') {
          expect(options.method, 'DELETE');
          return _json(null, 204);
        }
        expect(options.uri.path, '/api/v1/workspace/unlock');
        if (options.method == 'DELETE') {
          expect(grant, 'synthetic-grant');
          return _json(null, 204);
        }
        expect(grant, isNull);
        expect(options.headers['X-Workspace-Session'], 'synthetic-session');
        if (options.method == 'GET') {
          resumes++;
          expect(bytes, isEmpty);
          if (denied) return _json({'code': 'WORKSPACE_LOCKED'}, 403);
        } else {
          expect(options.method, 'POST');
          expect(jsonDecode(utf8.decode(bytes)), {'pin': '123456'});
        }
        return _json({'token': 'synthetic-grant'}, 200);
      });
      final repo = FirebaseIdentityRepository(
        credentials,
        transport,
        IdentityApi(transport.dio),
        session,
      );
      return IdentitySession(() async => repo);
    }

    final page = Uri.parse('/library/exercise?task=example');
    final original = reload();
    await original.connect();
    expect(original.canManageChildren, isFalse);
    await original.unlockParent('123456');
    expect(original.canManageChildren, isTrue);
    original.dispose();
    final restored = reload();
    expect(await restoreRoute(restored, page), isNull);
    expect(restored.canManageChildren, isTrue);
    expect(resumes, 1);
    restored.dispose();
    denied = true;
    final revoked = reload();
    expect(await restoreRoute(revoked, page), '/today');
    expect(revoked.actor?.childId, 'child');
    expect(session.id, isNull);
    expect(resumes, 2);
    revoked.dispose();
    final parent = reload();
    await parent.connect();
    await parent.unlockParent('123456');
    await parent.signOut();
    expect(session.id, isNull);
    expect(parent.actor, isNull);
    parent.dispose();
  });

  test('generated providers share credentials across the family and identity repositories', () async {
    final credentials = _Credentials();
    final config = ServiceConfig.fromJson({
      'projectId': 'synthetic-tutor',
      'messagingSenderId': '123',
      'authDomain': 'synthetic-tutor.firebaseapp.com',
      'android': {'appId': '1:123:android:abc', 'apiKey': 'synthetic-key'},
    }, platform: TargetPlatform.android);
    final container = ProviderContainer.test(
      overrides: [
        serviceConfigProvider.overrideWith((_) async => config),
        identityCredentialsProvider.overrideWith((_) async => credentials),
      ],
    );
    final transport = await container.read(apiTransportProvider.future);
    transport.dio.httpClientAdapter = _Adapter((request, _) {
      final auth = request.headers['Authorization'];
      switch (request.uri.path) {
        case '/api/v1/me':
          if (auth == 'Bearer parent-token') {
            return _json({'role': 'parent'}, 200);
          }
          expect(auth, 'Bearer child-token');
          return _json({'role': 'child', 'child_id': 'child'}, 200);
        case '/api/v1/device-session':
          expect(request.method, 'DELETE');
          expect(auth, 'Bearer child-token');
          return _json(null, 204);
        case '/api/v1/children/child':
          expect(auth, 'Bearer parent-token');
          return _json({'id': 'child', 'alias': 'Sample', 'grade': 5}, 200);
        case '/api/v1/children/child/workspace':
          expect(auth, 'Bearer parent-token');
          expect(request.headers['Idempotency-Key'], isNotEmpty);
          return _json({'device_token': 'child-token'}, 200);
        default:
          fail('Unexpected request to ${request.uri.path}');
      }
    });

    final session = container.read(identitySessionProvider);
    await session.connect();
    expect(session.actor?.isParent, isTrue);
    final child = await session.request(
      container.read(familyRepositoryProvider.future),
      (repo) => repo.child('child'),
    );
    expect(child.alias, 'Sample');
    await session.switchToChild('child');
    expect(session.actor, (isParent: false, childId: 'child'));
    await session.signOut();
    expect(await credentials.token(), isNull);
  });

  test(
    'a request cannot use a token resolved after its identity was cleared',
    () async {
      final started = Completer<void>();
      final pending = Completer<String?>();
      final transport = ApiTransport(localhost, () {
        started.complete();
        return pending.future;
      });
      addTearDown(transport.close);
      transport.dio.httpClientAdapter = _Adapter(
        (_, _) => fail('The old request was dispatched'),
      );
      final api = IdentityApi(transport.dio);
      final response = transport.read(() => api.actor(null));
      await started.future;
      transport.clear();
      pending.complete('obsolete-token');

      await expectLater(
        response,
        throwsA(
          isA<IdentityFailure>().having(
            (failure) => failure.code,
            'code',
            'AUTH_REQUIRED',
          ),
        ),
      );
    },
  );

  test(
    'an unlocked workspace keeps its grant with its child device session',
    () async {
      String? grant = 'synthetic-unlock';
      final transport = ApiTransport(localhost, () async => 'child-token')
        ..setWorkspaceGrant(grant);
      addTearDown(transport.close);
      transport.dio.httpClientAdapter = _Adapter((options, bytes) {
        if (options.uri.path.endsWith('/parent-access')) {
          expect(options.headers['Authorization'], 'Bearer candidate');
          expect(options.headers['X-Workspace-Unlock'], isNull);
          if (bytes.isNotEmpty) {
            expect(jsonDecode(utf8.decode(bytes)), {
              'token': 'synthetic-invite',
            });
          }
          return _json({'role': 'parent'}, 200);
        }
        expect(options.headers['Authorization'], 'Bearer child-token');
        expect(options.headers['X-Workspace-Unlock'], grant);
        return _json({
          'role': grant == null ? 'child' : 'parent',
          'child_id': 'child',
        }, 200);
      });
      final api = IdentityApi(transport.dio);
      expect((await api.actor(null)).role, 'parent');
      expect(
        (await api.requestParentAccess('Bearer candidate')).role,
        'parent',
      );
      expect(
        (await api.acceptParentInvitation(
          'Bearer candidate',
          const InvitationEntryDto(token: 'synthetic-invite'),
        )).role,
        'parent',
      );
      grant = null;
      transport.setWorkspaceGrant(grant);
      expect((await api.actor(null)).childId, 'child');
    },
  );

  test(
    'generated lesson requests preserve JSON, Firebase auth and retry identity',
    () async {
      final transport = ApiTransport(localhost, () async => 'test-token');
      addTearDown(transport.close);
      final keys = <String>{};
      var calls = 0;
      transport.dio.httpClientAdapter = _Adapter((options, bytes) async {
        expect(options.uri.path, '/api/v1/children/child/tutor/lessons');
        expect(options.headers['Authorization'], 'Bearer test-token');
        expect(options.contentType, Headers.jsonContentType);
        expect(jsonDecode(utf8.decode(bytes)), {
          'mode': 'homework',
          'subject': 'math',
          'language': 'en',
          'question': '26 + 38 = ?',
          'start_with_help': true,
        });
        keys.add(options.headers['Idempotency-Key'] as String);
        if (calls++ == 0) return _json({'code': 'IDENTITY_UNAVAILABLE'}, 503);
        return _json({
          'status': 'ready',
          'actions': ['next'],
          'focus': {'reason': 'ACTIVE'},
          'stage': 'bridge',
          'version': 2,
          'feedback': {'action': 'explain', 'text': 'Separate tens and ones.'},
        }, 200);
      });
      final api = TutorApi(transport.dio);
      const body = StartLesson(
        mode: 'homework',
        subject: 'math',
        language: 'en',
        question: '26 + 38 = ?',
        startWithHelp: true,
      );
      Future<void> submit() => transport.write(
        'lesson',
        (key) => api.start('child', key, body),
        body: body,
      );
      await expectLater(submit(), throwsA(isA<IdentityFailure>()));
      final lesson = await transport.write(
        'lesson',
        (key) => api.start('child', key, body),
        body: body,
      );
      expect(lesson.feedback?.text, 'Separate tens and ones.');
      expect(keys, hasLength(1));
      expect(calls, 2);
    },
  );

  test(
    'pairing omits credentials and capture sends the original bytes',
    () async {
      final transport = ApiTransport(localhost, () async => 'test-token');
      addTearDown(transport.close);
      transport.dio.httpClientAdapter = _Adapter((options, bytes) {
        if (options.uri.path.endsWith('/redeem')) {
          expect(options.headers['Authorization'], isNull);
          expect(jsonDecode(utf8.decode(bytes)), {'code': '01234567'});
          return _json({'device_token': 'child-token'}, 200);
        }
        expect(
          options.uri.path,
          '/api/v1/children/child/homework/session/captures',
        );
        expect(options.uri.queryParameters['kind'], 'ink');
        expect(options.headers['X-Material-Name'], 'synthetic.png');
        expect(options.contentType, 'image/png');
        expect(bytes, [128, 0, 255, 76]);
        expect(options.sendTimeout, const Duration(seconds: 50));
        return _json({
          'id': 'id',
          'name': 'capture',
          'state': 'queued',
          'version': 1,
          'revision': 0,
        }, 201);
      });
      final identity = IdentityApi(transport.dio);
      await identity.redeem('request-key', const RedeemCode(code: '01234567'));
      final materials = MaterialApi(transport.dio);
      await materials.capture(
        'child',
        'session',
        'ink',
        'request-key',
        'image/png',
        Uint8List.fromList([128, 0, 255, 76]),
        'synthetic.png',
      );
    },
  );
}
