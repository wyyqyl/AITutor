import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ai_tutor/core/display_preferences.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/core/api/api_transport.dart';

class IdentityDisplayActions extends ConsumerWidget {
  const IdentityDisplayActions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final copy = context.copy;
    final preferences = ref.watch(displayPreferencesProvider);
    final actions = ref.read(displayPreferencesProvider.notifier);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: copy.language,
          onPressed: () => actions.setChinese(!preferences.chinese),
          icon: const Icon(Icons.translate),
        ),
        IconButton(
          tooltip: copy.identityTheme,
          onPressed: () => actions.setDark(!preferences.dark),
          icon: Icon(
            preferences.dark
                ? Icons.light_mode_outlined
                : Icons.dark_mode_outlined,
          ),
        ),
      ],
    );
  }
}

String identityMessage(BuildContext context, Object error) {
  final code = error is IdentityFailure ? error.code : null;
  final copy = context.copy;
  return switch (code) {
    'EMAIL_REQUIRED' => copy.identityResetEmail,
    'ACCOUNT_EXISTS' => copy.identityAccountExists,
    'WEAK_PASSWORD' => copy.identityWeakPassword,
    'REGISTRATION_INCOMPLETE' => copy.identityRegistrationIncomplete,
    'ACCOUNT_FIELDS_REQUIRED' => copy.identityAccountFields,
    'PARENT_ENROLLMENT_REQUIRED' ||
    'PARENT_APPROVAL_REQUIRED' => copy.identityParentEnrollment,
    'EMAIL_VERIFICATION_REQUIRED' => copy.identityVerifyBeforeAccess,
    'VERIFICATION_SEND_FAILED' => copy.identityVerificationFailed,
    'AUTH_RATE_LIMIT' || 'VERIFICATION_RATE_LIMIT' => copy.identityAuthRate,
    'ADMIN_REQUIRED' => copy.workspaceAdminRequired,
    'FAMILY_OWNER_REQUIRED' => copy.familyOwnerRequired,
    'INVITATION_UNAVAILABLE' => copy.familyInviteUnavailable,
    'INVITATION_EMAIL_MISMATCH' => copy.familyInviteMatchAccount,
    'PARENT_ALREADY_MEMBER' => copy.familyAlreadyMember,
    'WORKSPACE_LOCKED' => copy.workspacePinExpired,
    'WORKSPACE_DEVICE_REVOKED' => copy.workspaceDeviceRemoved,
    'INCORRECT_PIN' => copy.workspaceBadPin,
    'PIN_RATE_LIMIT' => copy.workspacePinLimit,
    'SERVICE_CONFIGURATION_REQUIRED' => copy.identityServiceSetup,
    'GOOGLE_CONFIGURATION_REQUIRED' => copy.identityGoogleSetup,
    'REAUTH_REQUIRED' => copy.identityReauth,
    'AUTH_REQUIRED' => copy.identitySignedOut,
    'FIREBASE_AUTH' => copy.identityBadLogin,
    'NOT_FOUND' => copy.identityRecordUnavailable,
    'EXAM_IN_PROGRESS' => copy.timedPaperInProgress,
    'EXAM_TUTOR_UNAVAILABLE' => copy.timedPaperTutorUnavailable,
    'PAIRING_UNAVAILABLE' => copy.identityInvalidCode,
    'RATE_LIMIT' => copy.identityRate,
    'CHILD_DISABLED' => copy.childDisabled,
    'UNSUPPORTED_FILE' || 'FILE_TOO_LARGE' => copy.matTypes,
    'UPLOAD_LIMIT' => copy.matLimit,
    'HOMEWORK_SESSION_REQUIRED' => copy.hwActive,
    'VERSION_CONFLICT' => copy.identityChanged,
    'INVALID_REQUEST' => copy.identityInvalid,
    _ => copy.identityFailed,
  };
}

class IdentityLoadError extends StatelessWidget {
  const IdentityLoadError({
    super.key,
    required this.error,
    required this.retry,
  });

  final Object error;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(identityMessage(context, error)),
        ),
        OutlinedButton(onPressed: retry, child: Text(context.copy.retry)),
      ],
    ),
  );
}
