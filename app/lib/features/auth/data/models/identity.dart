import 'package:ai_tutor/core/api/api_transport.dart';

typedef EmailVerification = ({
  String email,
  Future<bool> Function() resend,
  void Function() discard,
});

class VerificationRequired extends IdentityFailure {
  const VerificationRequired(super.code, this.verification);
  final EmailVerification verification;
}

typedef IdentityActor = ({bool isParent, String? childId});
typedef GoogleAttempt<T> = ({Future<T?> result, void Function() cancel});
typedef GoogleSignIn = GoogleAttempt<IdentityActor>;
typedef RestoredIdentity = ({IdentityActor actor, IdentityActor? workspace});
