import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:ai_tutor/features/auth/presentation/views/workspace_controls.dart';
import 'package:ai_tutor/features/settings/presentation/views/family_settings.dart';
import 'package:ai_tutor/features/settings/presentation/view_models/family_view_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class IdentityChildContent extends ConsumerWidget {
  const IdentityChildContent({
    super.key,
    required this.session,
    required this.child,
  });

  final IdentitySession session;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = session.actor?.childId;
    if (id == null) return const SizedBox.shrink();
    final provider = familyChildProvider(session, id);
    void refresh() => ref.invalidate(provider);
    return ref
        .watch(provider)
        .when(
          loading: () => const LoadingSkeleton.profile(),
          error: (error, _) => IdentityLoadError(error: error, retry: refresh),
          data: (profile) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 4,
              children: [
                ChildHeader(
                  child: profile,
                  picker: (identity) => WorkspaceSwitchControl(
                    key: const ValueKey('child-switch-region'),
                    session: session,
                    switchChild: true,
                    child: identity,
                  ),
                ),
                child,
              ],
            );
          },
        );
  }
}
