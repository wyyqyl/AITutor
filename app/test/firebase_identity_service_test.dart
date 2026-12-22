import 'dart:async';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/service_config.dart';
import 'package:ai_tutor/features/auth/data/models/identity.dart';
import 'package:ai_tutor/features/auth/data/services/firebase_identity_service.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
// ignore: depend_on_referenced_packages
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _Core extends MockFirebaseApp {
  @override
  Future<List<CoreInitializeResponse>> initializeCore() async => [];

  @override
  Future<CoreInitializeResponse> initializeApp(
    String name,
    CoreFirebaseOptions options,
  ) async =>
      CoreInitializeResponse(name: name, options: options, pluginConstants: {});
}

class _App implements TestFirebaseAppHostApi {
  @override
  Future<void> delete(String appName) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Google extends GoogleSignInPlatform {
  @override
  Future<void> init(InitParameters params) async {}

  @override
  bool supportsAuthenticate() => true;

  @override
  Future<AuthenticationResults> authenticate(
    AuthenticateParameters params,
  ) async => const AuthenticationResults(
    user: GoogleSignInUserData(id: 'synthetic', email: 'parent@example.test'),
    authenticationTokens: AuthenticationTokenData(
      idToken: 'synthetic-google-token',
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth extends FirebaseAuthPlatform {
  _Auth({super.appInstance});

  static late _Auth mainAuth;
  static late _Auth verificationAuth;
  static bool googleVerified = true;
  static int passwordAttempts = 0;
  static int sent = 0;

  @override
  UserPlatform? currentUser;

  @override
  FirebaseAuthPlatform delegateFor({required FirebaseApp app}) {
    final auth = _Auth(appInstance: app);
    if (app.name == defaultFirebaseAppName) mainAuth = auth;
    return auth;
  }

  @override
  FirebaseAuthPlatform setInitialValues({
    InternalUserDetails? currentUser,
    String? languageCode,
  }) => this;

  @override
  Stream<UserPlatform?> authStateChanges() => Stream.value(currentUser);

  @override
  Future<UserCredentialPlatform> signInWithCredential(
    AuthCredential credential,
  ) async {
    verificationAuth = this;
    return _Credential(
      auth: this,
      user: currentUser = _User(this, verified: googleVerified),
    );
  }

  @override
  Future<UserCredentialPlatform> signInWithEmailAndPassword(
    String email,
    String password,
  ) async {
    verificationAuth = this;
    passwordAttempts++;
    expect(email, 'parent@example.test');
    return _Credential(
      auth: this,
      user: currentUser = _User(
        this,
        verified: password == 'verified',
        limited: password == 'limited',
      ),
    );
  }

  @override
  Future<void> signOut() async => currentUser = null;
}

class _Credential extends UserCredentialPlatform {
  _Credential({required super.auth, super.user});
}

class _Mfa extends MultiFactorPlatform {
  _Mfa(super.auth);
}

class _User extends UserPlatform {
  _User(
    FirebaseAuthPlatform auth, {
    String uid = 'synthetic-parent',
    bool verified = true,
    this.limited = false,
  }) : super(
         auth,
         _Mfa(auth),
         InternalUserDetails(
           userInfo: InternalUserInfo(
             uid: uid,
             email: 'parent@example.test',
             isAnonymous: false,
             isEmailVerified: verified,
           ),
           providerData: [],
         ),
       );

  final bool limited;

  @override
  Future<void> reload() async {}

  @override
  Future<void> sendEmailVerification(ActionCodeSettings? settings) async {
    if (limited) throw FirebaseAuthException(code: 'too-many-requests');
    _Auth.sent++;
  }

  @override
  Future<UserCredentialPlatform> linkWithCredential(
    AuthCredential credential,
  ) async {
    expect(uid, 'synthetic-parent');
    expect((credential as EmailAuthCredential).email, 'parent@example.test');
    expect(credential.password, 'synthetic-password');
    return _Credential(auth: auth, user: this);
  }

  @override
  Future<String?> getIdToken(bool forceRefresh) async =>
      uid == 'synthetic-child'
      ? 'synthetic-child-id-token'
      : 'synthetic-firebase-token';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FlutterSecureStorage.setMockInitialValues({});

  test(
    'native Google and paired child sessions restore after sign-in',
    () async {
      TestFirebaseCoreHostApi.setUp(_Core());
      TestFirebaseAppHostApi.setUp(_App());
      final auth = FirebaseAuthPlatform.instance;
      final google = GoogleSignInPlatform.instance;
      final preferences = SharedPreferencesAsyncPlatform.instance;
      FirebaseAuthPlatform.instance = _Auth();
      GoogleSignInPlatform.instance = _Google();
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      addTearDown(() {
        FirebaseAuthPlatform.instance = auth;
        GoogleSignInPlatform.instance = google;
        SharedPreferencesAsyncPlatform.instance = preferences;
      });

      final config = ServiceConfig.fromJson({
        'projectId': 'synthetic-tutor',
        'messagingSenderId': '123',
        'authDomain': 'synthetic-tutor.firebaseapp.com',
        'android': {'appId': '1:123:android:abc', 'apiKey': 'synthetic-key'},
        'googleWebClientId': 'synthetic-web-client',
      }, platform: TargetPlatform.android);
      const key = 'aitutor.google-app.synthetic-tutor';
      final storage = SharedPreferencesAsync();
      final service = FirebaseIdentityService(config);

      final pending = Completer<void>();
      final authorization = Completer<bool>();
      final cancelled = service.googleSignIn((_) {
        pending.complete();
        return authorization.future;
      });
      await pending.future;
      cancelled.cancel();
      authorization.complete(true);
      expect(await cancelled.result, isNull);
      expect(await storage.getString(key), isNull);

      final accepted = service.googleSignIn((token) async {
        expect(token, 'synthetic-firebase-token');
        return true;
      });
      expect(await accepted.result, isTrue);
      expect(await storage.getString(key), startsWith('ai-tutor-google-'));

      final restored = FirebaseIdentityService(config);
      expect(await restored.restore(), isTrue);
      expect(restored.passwordLinkEmail, 'parent@example.test');
      await restored.addPassword('synthetic-password');
      expect(await restored.token(), 'synthetic-firebase-token');
      await restored.signOut();
      expect(await storage.getString(key), isNull);
      expect(await FirebaseIdentityService(config).restore(), isFalse);

      final token = 'ds_${'a' * 64}';
      await expectLater(restored.useDevice('01234567'), throwsA(anything));
      await restored.useDevice(token);
      expect(_Auth.mainAuth.currentUser, isNull);
      final child = FirebaseIdentityService(config);
      expect(await child.restore(), isTrue);
      expect(await child.token(), token);
      expect(child.passwordLinkEmail, isNull);
      await expectLater(
        child.addPassword('synthetic-password'),
        throwsA(anything),
      );
      final main = _Auth.mainAuth;
      main.currentUser = _User(main);
      const email = 'parent@example.test';
      Future<bool> reject(String token) async {
        expect(token, 'synthetic-firebase-token');
        throw const IdentityFailure('EMAIL_VERIFICATION_REQUIRED');
      }

      Future<EmailVerification> blocked(Future<bool?> attempt) async {
        try {
          await attempt;
          fail('An unverified parent received access');
        } on VerificationRequired catch (error) {
          expect(error.verification.email, email);
          return error.verification;
        }
      }

      final password = await blocked(child.signIn(email, 'unverified', reject));
      expect(await password.resend(), isTrue);
      expect(_Auth.passwordAttempts, 1);
      password.discard();
      expect(_Auth.verificationAuth.currentUser, isNull);
      await expectLater(password.resend(), throwsA(isA<IdentityFailure>()));
      _Auth.googleVerified = false;
      final googleVerification = await blocked(
        child.googleSignIn(reject).result,
      );
      expect(await googleVerification.resend(), isTrue);
      expect(_Auth.passwordAttempts, 1);
      _Auth.verificationAuth.currentUser = _User(_Auth.verificationAuth);
      expect(await googleVerification.resend(), isFalse);
      googleVerification.discard();
      expect(await storage.getString(key), isNull);
      final limited = await blocked(child.signIn(email, 'limited', reject));
      await expectLater(
        limited.resend(),
        throwsA(
          isA<IdentityFailure>().having(
            (e) => e.code,
            'code',
            'VERIFICATION_RATE_LIMIT',
          ),
        ),
      );
      limited.discard();
      expect(_Auth.sent, 2);
      expect(_Auth.verificationAuth.currentUser, isNull);
      expect(main.currentUser?.uid, 'synthetic-parent');
      expect(await child.token(), token);
      await child.signOut();
      expect(main.currentUser?.uid, 'synthetic-parent');
      expect(await child.token(), isNull);
      final parent = FirebaseIdentityService(config);
      expect(await parent.restore(), isTrue);
      expect(await parent.token(), 'synthetic-firebase-token');
      await parent.signOut();
      expect(await parent.signIn(email, 'verified', (_) async => true), isTrue);
      expect(await FirebaseIdentityService(config).restore(), isTrue);
      await parent.signOut();
      expect(await storage.getString(key), isNull);
    },
  );
}
