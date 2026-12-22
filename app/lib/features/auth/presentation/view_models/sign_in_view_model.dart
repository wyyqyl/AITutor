import 'dart:async';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/features/auth/data/models/identity.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:ai_tutor/core/session/identity_session.dart';

part 'sign_in_view_model.freezed.dart';
part 'sign_in_view_model.g.dart';

enum EntryRole { parent, child }

enum SignInNotice { resetSent, verifyEmail, verificationSent, alreadyVerified }

enum EntryAction { signIn, register, resetPassword, resendVerification }

@freezed
abstract class SignInState with _$SignInState {
  const SignInState._();
  const factory SignInState({
    required EntryRole role,
    String? failure,
    SignInNotice? notice,
    @Default(false) bool googlePending,
    @Default(false) bool busy,
    EntryAction? action,
    @Default(false) bool invitationAccepted,
  }) = _SignInState;

  bool get idle => !busy && !googlePending;
}

@riverpod
class SignInViewModel extends _$SignInViewModel {
  GoogleSignIn? _attempt;
  EmailVerification? _verification;
  String? get verificationEmail => _verification?.email;

  void _clearVerification() {
    _verification?.discard();
    _verification = null;
  }

  void _failed(Object error) {
    if (error is VerificationRequired) {
      if (!ref.mounted) {
        error.verification.discard();
        return;
      }
      _verification = error.verification;
    } else if (error is IdentityFailure && error.code == 'REAUTH_REQUIRED') {
      _clearVerification();
    }
    if (ref.mounted) state = state.copyWith(failure: _failureCode(error));
  }

  @override
  SignInState build(IdentitySession session, bool startAsChild) {
    ref.onDispose(() {
      _attempt?.cancel();
      _clearVerification();
    });
    if (!session.connected) {
      unawaited(
        Future.microtask(() async {
          if (ref.mounted) await connect(preserveError: true);
        }),
      );
    }
    return SignInState(
      role: startAsChild ? EntryRole.child : EntryRole.parent,
      busy: !session.connected,
      failure: session.takeEntryFailure(),
    );
  }

  Future<void> connect({bool preserveError = false}) =>
      _run(session.connect, initialConnection: preserveError);

  Future<void> _run(
    Future<void> Function() work, {
    bool initialConnection = false,
    EntryAction? action,
  }) async {
    if (!state.idle && !initialConnection) return;
    if (action != EntryAction.resendVerification) _clearVerification();
    state = state.copyWith(
      busy: true,
      action: action,
      failure: initialConnection ? state.failure : null,
      notice: null,
    );
    try {
      await work();
    } catch (error) {
      _failed(error);
    } finally {
      if (ref.mounted) state = state.copyWith(busy: false, action: null);
    }
  }

  void choose(EntryRole role) {
    _clearVerification();
    state = SignInState(role: role);
  }

  Future<void> signIn(String email, String password, {String? invitation}) =>
      _run(
        () => _authenticate(
          () => session.repository.signInParent(
            email,
            password,
            invitation: invitation,
          ),
          invited: invitation != null,
        ),
        action: EntryAction.signIn,
      );

  Future<void> pair(String code) => _run(
    () => _authenticate(() => session.repository.pairDevice(code)),
    action: EntryAction.signIn,
  );

  Future<void> _authenticate(
    Future<IdentityActor> Function() action, {
    bool invited = false,
  }) async {
    final actor = await action();
    if (ref.mounted) _signedIn(actor, invited);
  }

  void _signedIn(IdentityActor actor, bool invited) {
    session.signedIn(actor);
    if (invited && ref.mounted) {
      state = state.copyWith(invitationAccepted: true);
    }
  }

  Future<bool> createAccount(String email, String password) async {
    var sent = false;
    await _run(() async {
      if (email.isEmpty || password.isEmpty) {
        throw const IdentityFailure('ACCOUNT_FIELDS_REQUIRED');
      }
      final verification = await session.repository.registerParent(
        email,
        password,
      );
      if (!ref.mounted) {
        verification?.discard();
        return;
      }
      _verification = verification;
      sent = true;
      state = state.copyWith(notice: SignInNotice.verifyEmail);
    }, action: EntryAction.register);
    return sent ||
        (ref.mounted &&
            (state.failure == 'ACCOUNT_EXISTS' ||
                state.failure == 'REGISTRATION_INCOMPLETE' ||
                state.failure == 'VERIFICATION_RATE_LIMIT' ||
                state.failure == 'VERIFICATION_SEND_FAILED'));
  }

  Future<void> resendVerification() => _run(() async {
    final verification = _verification;
    if (verification == null) return;
    final sent = await verification.resend();
    if (ref.mounted) {
      if (!sent) _clearVerification();
      state = state.copyWith(
        notice: sent
            ? SignInNotice.verificationSent
            : SignInNotice.alreadyVerified,
      );
    }
  }, action: EntryAction.resendVerification);

  Future<void> resetPassword(String email) => _run(() async {
    if (email.isEmpty) throw const IdentityFailure('EMAIL_REQUIRED');
    await session.repository.resetPassword(email);
    if (ref.mounted) state = state.copyWith(notice: SignInNotice.resetSent);
  }, action: EntryAction.resetPassword);

  Future<void> google({String? invitation}) async {
    if (!state.idle) return;
    _clearVerification();
    final GoogleSignIn attempt;
    try {
      attempt = session.repository.signInParentWithGoogle(
        invitation: invitation,
      );
    } catch (error) {
      state = state.copyWith(failure: _failureCode(error), notice: null);
      return;
    }
    _attempt = attempt;
    state = state.copyWith(googlePending: true, failure: null, notice: null);
    try {
      final actor = await attempt.result;
      if (ref.mounted && _attempt == attempt && actor != null) {
        _signedIn(actor, invitation != null);
      }
    } catch (error) {
      if (ref.mounted && _attempt == attempt) {
        _failed(error);
      } else if (error is VerificationRequired) {
        error.verification.discard();
      }
    } finally {
      if (ref.mounted && _attempt == attempt) {
        _attempt = null;
        state = state.copyWith(googlePending: false);
      }
    }
  }

  void cancelGoogle() {
    _attempt?.cancel();
    _attempt = null;
    state = state.copyWith(googlePending: false);
  }

  static String _failureCode(Object failure) => switch (failure) {
    IdentityFailure(:final code) => code,
    _ => 'IDENTITY_UNAVAILABLE',
  };
}
