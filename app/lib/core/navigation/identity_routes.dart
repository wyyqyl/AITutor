import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ai_tutor/core/navigation/workspace_screen.dart';
import 'package:ai_tutor/features/settings/presentation/views/family_settings.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_sign_in.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/navigation/paths.dart';
import 'package:ai_tutor/features/settings/presentation/views/identity_settings.dart';
import 'package:ai_tutor/features/settings/presentation/views/family_access_page.dart';

Future<String?> restoreRoute(IdentitySession session, Uri uri) async {
  // Keep the original URL until the server has resolved the signed-in role.
  try {
    await session.connect();
  } catch (_) {
    // The sign-in screen provides connection errors and retry.
  }
  return redirectIdentity(session, uri);
}

String? redirectIdentity(IdentitySession session, Uri uri) {
  final path = uri.normalizePath().path;
  final screen = WorkspaceScreen.forPath(path);
  final signIn = path == identitySignInPath;
  if (signIn && uri.queryParameters.containsKey('invite')) return null;
  final isSettings =
      path == identitySettingsPath || path.startsWith("$identitySettingsPath/");
  if (screen == null && !signIn && !isSettings) {
    return null;
  }

  final isParent = session.workspaceIsParent;
  if (isParent == null) {
    if (signIn) return null;
    final childEntry = session.childEntry ?? screen?.isParent == false;
    return childEntry ? '$identitySignInPath?role=child' : identitySignInPath;
  }

  final home = isParent
      ? WorkspaceScreen.overview.path
      : WorkspaceScreen.today.path;
  if (signIn) return home;
  if (screen != null && screen.isParent != isParent) return home;
  if (!session.canManageChildren && path.startsWith('$identityChildrenPath/')) {
    return identitySettingsPath;
  }
  return null;
}

GoRoute identitySignInRoute(IdentitySession session) => GoRoute(
  path: identitySignInPath,
  builder: (_, state) => SelectionArea(
    child: IdentitySignIn(
      session: session,
      startAsChild:
          state.uri.queryParameters['role'] == 'child' &&
          !state.uri.queryParameters.containsKey('invite'),
      invitation: state.uri.queryParameters['invite'],
    ),
  ),
);

GoRoute identitySettingsRoute(IdentitySession session) => GoRoute(
  path: identitySettingsPath,
  pageBuilder: (_, state) =>
      _settingsPage(state, IdentitySettings(session: session)),
  routes: [
    GoRoute(
      path: 'parents',
      pageBuilder: (_, state) =>
          _settingsPage(state, FamilyAccessPage(session: session)),
    ),
    GoRoute(
      path: 'children/:childId',
      pageBuilder: (_, state) {
        final id = state.pathParameters['childId']!;
        return _settingsPage(
          state,
          ChildSettings(key: ValueKey(id), session: session, childId: id),
        );
      },
    ),
  ],
);

NoTransitionPage<void> _settingsPage(GoRouterState state, Widget child) =>
    NoTransitionPage(key: state.pageKey, child: child);
