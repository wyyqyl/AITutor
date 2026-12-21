import 'dart:async';

import 'package:ai_tutor/core/service_config.dart';
import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart' as google;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/identity.dart';
import 'google_popup.dart';

abstract interface class IdentityCredentials {
  Future<bool> restore();
  Future<String?> token();
  Future<void> signIn(String email, String password);
  GoogleAttempt<T> googleSignIn<T>(Future<T> Function(String) authorize);
  Future<String> register(String email, String password);
  String? get passwordLinkEmail;
  Future<void> addPassword(String password);
  Future<void> resetPassword(String email);
  String? get deviceToken;
  Future<void> useDevice(String token);
  Future<void> signOut();
}

class FirebaseIdentityService implements IdentityCredentials {
  FirebaseIdentityService(this._config);

  final ServiceConfig _config;
  Future<FirebaseAuth>? _defaultFirebase;
  Future<void>? _nativeGoogle;
  FirebaseAuth? _googleAuth;
  bool _signedOut = false;
  String? _uid;
  String? _device;
  @override
  String? get deviceToken => _device;

  static final _validDevice = RegExp(
    kIsWeb ? r'^web_[0-9a-f]{64}$' : r'^ds_[0-9a-f]{64}$',
  );
  static const _secure = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );
  String get _deviceKey => 'aitutor.device.${_config.api.origin}';

  Future<String?> _savedDevice() => kIsWeb
      ? _preferences.getString(_deviceKey)
      : _secure.read(key: _deviceKey);

  @override
  Future<void> useDevice(String token) async {
    // The browser persists only the marker for a matching HttpOnly cookie.
    if (!_validDevice.hasMatch(token)) {
      throw const IdentityFailure('AUTH_REQUIRED');
    }
    if (kIsWeb) {
      await _preferences.setString(_deviceKey, token);
    } else {
      await _secure.write(key: _deviceKey, value: token);
    }
    _device = token;
    _signedOut = false;
    if (_uid != null) {
      final auth = await _defaultAuth();
      if (auth.currentUser?.uid == _uid) await auth.signOut();
      _uid = null;
    }
  }

  late final _preferences = SharedPreferencesAsync();
  Future<void> _googleSessionWrite = Future.value();

  String get _googleSessionKey =>
      'aitutor.google-app.${_config.firebase.projectId}';

  Future<String?> _savedGoogleApp() =>
      _preferences.getString(_googleSessionKey);

  Future<void> _saveGoogleApp(String? name, {String? discard}) {
    final write = _googleSessionWrite.then((_) async {
      if (discard != null && await _savedGoogleApp() != discard) return;
      if (name == null) {
        await _preferences.remove(_googleSessionKey);
      } else {
        await _preferences.setString(_googleSessionKey, name);
      }
    });
    _googleSessionWrite = write.catchError((Object _) {});
    return write;
  }

  Future<FirebaseAuth> _defaultAuth() async {
    try {
      return await (_defaultFirebase ??= _connect());
    } catch (_) {
      _defaultFirebase = null;
      rethrow;
    }
  }

  Future<FirebaseAuth> _active() async => _googleAuth ?? await _defaultAuth();

  Future<FirebaseAuth> _connect({String? name, bool restore = false}) async {
    final app = await Firebase.initializeApp(
      name: name,
      options: _config.firebase,
    );
    try {
      final auth = FirebaseAuth.instanceFor(app: app);
      if (kIsWeb) {
        await auth.setPersistence(
          name == null || restore ? Persistence.LOCAL : Persistence.NONE,
        );
      }
      return auth;
    } catch (_) {
      await app.delete();
      rethrow;
    }
  }

  @override
  Future<bool> restore() => _translate(() async {
    if (_signedOut) return false;
    _device = await _savedDevice();
    if (_device != null) {
      if (_validDevice.hasMatch(_device!)) return true;
      await signOut();
      return false;
    }
    final appName = await _savedGoogleApp();
    if (_googleAuth == null && appName != null) {
      _googleAuth = await _connect(name: appName, restore: true);
    }
    _uid = (await (await _active()).authStateChanges().first)?.uid;
    if (_uid != null) return true;
    if (appName != null) await _saveGoogleApp(null, discard: appName);
    await _releaseGoogle();
    return false;
  });

  @override
  Future<String?> token() => _translate(() async {
    if (_signedOut) return null;
    if (_device != null) {
      return !kIsWeb || await _savedDevice() == _device ? _device : null;
    }
    // A different tab can replace the persisted Firebase user.
    final user = (await _active()).currentUser;
    if (user == null || user.uid != _uid) return null;
    return user.getIdToken();
  });

  @override
  Future<void> signIn(String email, String password) => _translate(() async {
    final account = await (await _defaultAuth()).signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    _uid = account.user!.uid;
    _signedOut = false;
  });

  @override
  GoogleAttempt<T> googleSignIn<T>(Future<T> Function(String) authorize) {
    final appName = 'ai-tutor-google-${newRequestKey()}';
    final popup = GooglePopup(
      appName,
      Uri.https(_config.firebase.authDomain!, '/__/auth/handler'),
    );
    return (
      result: _translate(() => _completeGoogle(appName, popup, authorize)),
      cancel: popup.cancel,
    );
  }

  Future<T?> _completeGoogle<T>(
    String appName,
    GooglePopup popup,
    Future<T> Function(String) authorize,
  ) async {
    // Each attempt uses an isolated Auth instance until the server admits it.
    FirebaseAuth? candidate;
    try {
      candidate = await _connect(name: appName);
      if (popup.cancelled) return null;
      await _authenticateGoogle(candidate);
      if (popup.cancelled) return null;
      final token = await candidate.currentUser?.getIdToken();
      if (token == null) throw const IdentityFailure('AUTH_REQUIRED');
      final actor = await authorize(token);
      if (popup.cancelled) return null;
      if (kIsWeb) {
        await candidate.setPersistence(Persistence.LOCAL);
      }
      if (popup.cancelled) return null;
      await _saveGoogleApp(appName);
      if (popup.cancelled) {
        await _saveGoogleApp(null, discard: appName);
        return null;
      }
      _uid = candidate.currentUser!.uid;
      _googleAuth = candidate;
      _signedOut = false;
      candidate = null;
      return actor;
    } on FirebaseAuthException catch (error) {
      if (error.code == 'popup-closed-by-user') return null;
      rethrow;
    } on google.GoogleSignInException catch (error) {
      if (error.code == google.GoogleSignInExceptionCode.canceled) return null;
      rethrow;
    } finally {
      popup.dispose();
      if (candidate != null) {
        try {
          await candidate.signOut();
        } finally {
          await candidate.app.delete();
        }
      }
    }
  }

  Future<void> _authenticateGoogle(FirebaseAuth auth) async {
    if (kIsWeb) {
      await auth.signInWithPopup(GoogleAuthProvider());
      return;
    }
    final serverClient = _config.googleWebClient;
    if (serverClient == null || serverClient.isEmpty) {
      throw const IdentityFailure('GOOGLE_CONFIGURATION_REQUIRED');
    }
    final native = google.GoogleSignIn.instance;
    await (_nativeGoogle ??= native.initialize(
      clientId: auth.app.options.iosClientId,
      serverClientId: serverClient,
    ));
    final account = await native.authenticate();
    final token = account.authentication.idToken;
    if (token == null) throw const IdentityFailure('FIREBASE_AUTH');
    await auth.signInWithCredential(
      GoogleAuthProvider.credential(idToken: token),
    );
  }

  @override
  Future<String> register(String email, String password) =>
      _translate(() async {
        final auth = await _defaultAuth();
        final account = await auth.createUserWithEmailAndPassword(
          email: email,
          password: password,
        );
        _signedOut = true;
        try {
          await account.user!.sendEmailVerification();
          final token = await account.user!.getIdToken();
          if (token == null) throw const IdentityFailure('FIREBASE_AUTH');
          return token;
        } finally {
          await auth.signOut();
        }
      });

  @override
  String? get passwordLinkEmail {
    final user = _googleAuth?.currentUser;
    if (_signedOut ||
        user == null ||
        user.uid != _uid ||
        !user.emailVerified ||
        user.providerData.any(
          (provider) => provider.providerId == 'password',
        )) {
      return null;
    }
    return user.email;
  }

  @override
  Future<void> addPassword(String password) => _translate(() async {
    final email = passwordLinkEmail;
    if (email == null) throw const IdentityFailure('REAUTH_REQUIRED');
    await _googleAuth!.currentUser!.linkWithCredential(
      EmailAuthProvider.credential(email: email, password: password),
    );
  });

  @override
  Future<void> resetPassword(String email) => _translate(() async {
    await (await _active()).sendPasswordResetEmail(email: email);
  });

  @override
  Future<void> signOut() => _translate(() async {
    _signedOut = true;
    final device = _device;
    _device = null;
    if (device != null) {
      if (await _savedDevice() == device) {
        if (kIsWeb) {
          await _preferences.remove(_deviceKey);
        } else {
          await _secure.delete(key: _deviceKey);
        }
      }
      return;
    }
    final auth = _googleAuth;
    final uid = _uid;
    _uid = null;
    try {
      if (auth != null) await auth.signOut();
      final main = await _defaultAuth();
      if (uid == null || main.currentUser?.uid == uid) await main.signOut();
    } finally {
      try {
        if (auth != null) await _saveGoogleApp(null, discard: auth.app.name);
      } finally {
        await _releaseGoogle();
      }
    }
  });

  Future<void> _releaseGoogle() async {
    final auth = _googleAuth;
    _googleAuth = null;
    await auth?.app.delete();
  }

  void dispose() => unawaited(_releaseGoogle());

  Future<T> _translate<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on FirebaseAuthException catch (error) {
      throw IdentityFailure(switch (error.code) {
        'email-already-in-use' ||
        'provider-already-linked' ||
        'credential-already-in-use' => 'ACCOUNT_EXISTS',
        'requires-recent-login' => 'REAUTH_REQUIRED',
        'weak-password' => 'WEAK_PASSWORD',
        'configuration-not-found' ||
        'operation-not-allowed' => 'SERVICE_CONFIGURATION_REQUIRED',
        'unauthorized-domain' => 'GOOGLE_CONFIGURATION_REQUIRED',
        _ => 'FIREBASE_AUTH',
      });
    }
  }
}
