import 'package:ai_tutor/features/auth/presentation/view_models/workspace_view_model.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/family.dart';
import '../view_models/family_view_models.dart';
import 'family_settings.dart';

class ParentChildPanel extends ConsumerWidget {
  const ParentChildPanel({
    super.key,
    required this.session,
    required this.content,
  });
  final Widget Function(Child) content;
  final IdentitySession session;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = familyChildrenProvider(session);
    final selection = parentChildSelectionProvider(session);
    final savedSelection = ref.watch(selection);
    return ref
        .watch(provider)
        .when(
          loading: () => const LoadingSkeleton.profile(),
          error: (error, _) => IdentityLoadError(
            error: error,
            retry: () => ref.invalidate(provider),
          ),
          data: (children) {
            if (children.isEmpty) {
              final options = workspaceOptionsProvider(session);
              return ref
                  .watch(options)
                  .when(
                    loading: () => const LoadingSkeleton.profile(),
                    error: (error, _) => IdentityLoadError(
                      error: error,
                      retry: () => ref.invalidate(options),
                    ),
                    data: (access) => access.isFamilyOwner
                        ? EmptyPanel(
                            Icons.family_restroom,
                            context.copy.identityNoProfiles,
                            action: FilledButton.icon(
                              onPressed: () => showAddChild(context, session),
                              icon: const Icon(Icons.person_add_alt),
                              label: Text(context.copy.identityAddChild),
                            ),
                          )
                        : EmptyPanel(
                            Icons.family_restroom,
                            context.copy.noSharedChildren,
                          ),
                  );
            }
            if (savedSelection.isLoading && !savedSelection.hasValue) {
              return const LoadingSkeleton.profile();
            }
            final selected = selectedChild(children, savedSelection.value);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                ChildHeader(
                  child: selected,
                  showGrade: true,
                  picker: children.length < 2
                      ? null
                      : (identity) => InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () async {
                            final selectionModel = ref.read(selection.notifier);
                            final id = await showWorkspaceDialog<String>(
                              context: context,
                              builder: (dialogContext) => SheetPanel(
                                title: CloseSheetTitle(
                                  context.copy.workspaceChooseChild,
                                ),
                                content: SelectionArea(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      for (final child in children.where(
                                        (child) => child.id != selected.id,
                                      ))
                                        ListTile(
                                          leading: ChildAvatar(child.avatar),
                                          title: Text(child.alias),
                                          onTap: () => Navigator.pop(
                                            dialogContext,
                                            child.id,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                            if (id != null && context.mounted) {
                              await selectionModel.select(id);
                            }
                          },
                          child: identity,
                        ),
                ),
                content(selected),
              ],
            );
          },
        );
  }
}

class LearnerLabel extends ConsumerWidget {
  const LearnerLabel({super.key, required this.session, required this.child});
  final IdentitySession session;
  final String child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final learner = ref
        .watch(familyChildrenProvider(session))
        .value
        ?.where((item) => item.id == child)
        .firstOrNull;
    return learner == null
        ? const SizedBox.shrink()
        : StatusLabel(learner.alias, Icons.person_outline);
  }
}
