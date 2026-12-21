import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/features/tasks/presentation/views/exercise_exit_guard.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'identity_routes.dart';
import 'paths.dart';
import 'workspace_screen.dart';
import 'workspace_shell.dart';

part 'app_router.g.dart';

@Riverpod(keepAlive: true)
GoRouter appRouter(Ref ref) {
  final identity = ref.watch(identitySessionProvider);
  final exerciseGuard = ExerciseExitGuard();
  final playerGuard = ExerciseExitGuard();
  final dictationGuard = ExerciseExitGuard();
  NoTransitionPage<void> page(WorkspaceScreen screen, GoRouterState state) =>
      NoTransitionPage(
        key: state.pageKey,
        child: WorkspacePage(
          screen: screen,
          identity: identity,
          exerciseGuard: switch (screen) {
            WorkspaceScreen.exercise => exerciseGuard,
            WorkspaceScreen.player => playerGuard,
            WorkspaceScreen.dictation => dictationGuard,
            _ => null,
          },
        ),
      );

  final router = GoRouter(
    initialLocation: identitySignInPath,
    refreshListenable: identity,
    redirect: (_, state) {
      if (!identity.connected &&
          identity.actor == null &&
          identity.childEntry == null &&
          state.uri.path != identitySignInPath) {
        return restoreRoute(identity, state.uri);
      }
      return redirectIdentity(identity, state.uri);
    },
    routes: [
      identitySignInRoute(identity),
      ShellRoute(
        builder: (_, state, child) {
          final path = state.uri.normalizePath().path;
          return WorkspaceShell(
            screen: WorkspaceScreen.forPath(path),
            identity: identity,
            dictationGuard: dictationGuard,
            settingsBackPath:
                path == familyAccessPath ||
                    path.startsWith('$identityChildrenPath/')
                ? identitySettingsPath
                : null,
            child: child,
          );
        },
        routes: [
          identitySettingsRoute(identity),
          GoRoute(path: '/', redirect: (_, _) => WorkspaceScreen.overview.path),
          for (final screen in WorkspaceScreen.workspaces)
            GoRoute(
              path: screen.path,
              pageBuilder: (_, state) => page(screen, state),
              routes: [
                for (final detail in WorkspaceScreen.values.where(
                  (detail) => detail.workspace == screen,
                ))
                  GoRoute(
                    path: detail.path.split('/').last,
                    onExit: switch (detail) {
                      WorkspaceScreen.exercise =>
                        (_, _) async =>
                            identity.actor?.isParent != true ||
                            await exerciseGuard.mayExit(),
                      WorkspaceScreen.player =>
                        (_, _) async =>
                            identity.actor?.childId == null ||
                            await playerGuard.mayExit(),
                      WorkspaceScreen.dictation => (_, _) async {
                        if (identity.actor?.childId == null ||
                            dictationGuard.confirm == null) {
                          return true;
                        }
                        await dictationGuard.mayExit();
                        return false;
                      },
                      _ => null,
                    },
                    pageBuilder: (_, state) => page(detail, state),
                  ),
              ],
            ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
}
