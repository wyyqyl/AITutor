import 'package:ai_tutor/core/display_preferences.dart';
import 'package:ai_tutor/core/navigation/paths.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/core/ui/workspace_content.dart';
import 'package:ai_tutor/features/auth/presentation/view_models/workspace_view_model.dart';
import 'package:ai_tutor/features/auth/presentation/views/workspace_controls.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../view_models/family_view_models.dart';
import 'family_settings.dart';

import 'package:ai_tutor/core/ui/language_chips.dart';

class IdentitySettings extends ConsumerStatefulWidget {
  const IdentitySettings({super.key, required this.session});

  final IdentitySession session;

  @override
  ConsumerState<IdentitySettings> createState() => _IdentitySettingsState();
}

class _IdentitySettingsState extends ConsumerState<IdentitySettings> {
  bool _leaving = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.session,
    builder: (context, _) => _buildSettings(context),
  );

  Widget _buildSettings(BuildContext context) {
    final copy = context.copy;
    final session = widget.session;
    final display = ref.watch(displayPreferencesProvider);
    final changeDisplay = ref.read(displayPreferencesProvider.notifier);
    final profiles = session.canManageChildren
        ? ref.watch(familyChildrenProvider(session))
        : null;
    final account = session.workspaceIsParent == true
        ? ref.watch(workspaceOptionsProvider(session))
        : null;
    final owner = account?.value?.isFamilyOwner == true;
    return IdentityPage(
      children: [
        if ((profiles?.isLoading == true &&
                !profiles!.hasValue &&
                !profiles.hasError) ||
            (account?.isLoading == true &&
                !account!.hasValue &&
                !account.hasError &&
                profiles?.hasValue != true &&
                profiles?.hasError != true))
          const LoadingSkeleton.rows(rows: 2)
        else if (session.canManageChildren)
          ChildrenList(session: session, canAdd: owner),
        SplitPanels(
          threshold: 790,
          main: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              SectionTitle(copy.identityDisplay),
              Panel(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final (key, icon, title, choices) in [
                      (
                        'theme-setting',
                        display.dark
                            ? Icons.dark_mode_outlined
                            : Icons.light_mode_outlined,
                        copy.identityTheme,
                        Wrap(
                          alignment: WrapAlignment.end,
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            for (final (dark, label) in [
                              (false, copy.identityLight),
                              (true, copy.identityDark),
                            ])
                              ChoiceChip(
                                label: Text(label),
                                selected: display.dark == dark,
                                showCheckmark: false,
                                onSelected: (_) => changeDisplay.setDark(dark),
                              ),
                          ],
                        ),
                      ),
                      (
                        'language-setting',
                        Icons.language_outlined,
                        copy.language,
                        const LanguageChips(),
                      ),
                    ])
                      Padding(
                        key: ValueKey(key),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: OverflowBar(
                          alignment: MainAxisAlignment.spaceBetween,
                          overflowAlignment: OverflowBarAlignment.end,
                          spacing: 4,
                          overflowSpacing: 4,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 8,
                              children: [
                                Icon(icon, color: context.color.primary),
                                Flexible(
                                  child: Text(
                                    title,
                                    style: context.type.bodyMedium,
                                  ),
                                ),
                              ],
                            ),
                            choices,
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          aside: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              SectionTitle(copy.identityAccount),
              Panel(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    WorkspaceSwitchControl(session: session),
                    if (session.workspaceIsParent == false)
                      WorkspaceSwitchControl(
                        session: session,
                        switchChild: true,
                      ),
                    if (session.workspaceIsParent == true)
                      WorkspaceAccountControls(session: session),
                    if (owner)
                      ListTile(
                        leading: const IconTile(Icons.group_outlined),
                        title: Text(copy.familyAccessTitle),
                        onTap: () => context.push(familyAccessPath),
                      ),
                    const Divider(height: 1),
                    ListTile(
                      leading: _leaving
                          ? const ActionSpinner()
                          : const IconTile(Icons.logout),
                      title: Text(copy.identitySignOut),
                      enabled: !_leaving,
                      onTap: _leaving
                          ? null
                          : () async {
                              setState(() => _leaving = true);
                              try {
                                await session.signOut();
                              } finally {
                                if (mounted) setState(() => _leaving = false);
                              }
                            },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
