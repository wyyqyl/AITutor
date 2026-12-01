import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:ai_tutor/features/tutor/data/models/tutor_contract.dart';
import 'package:ai_tutor/features/tutor/presentation/view_models/tutor_chat_view_model.dart';

const tutorHistoryBreakpoint = 900.0;

String tutorConversationTitle(
  BuildContext context,
  TutorConversationSummary row,
) => row.topic == null
    ? subjectLabel(context, row.subject)
    : context.copy.tutorTopicName(row.topic!);

Future<void> newTutorChat(
  BuildContext context,
  TutorChatState view,
  TutorChatViewModel model,
) async {
  if (view.selected != null) {
    await model.select(null);
  } else if (view.draft.text.trim().isNotEmpty || view.draft.files.isNotEmpty) {
    final c = context.copy;
    final discard = await showConfirmationDialog(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(c.tutorChatDiscardDraft),
        content: Text(c.tutorChatDiscardDetails),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(c.tutorChatDiscard),
          ),
        ],
      ),
    );
    if (discard == true && context.mounted) await model.resetDraft();
  }
}

class TutorHistoryDrawer extends StatelessWidget {
  const TutorHistoryDrawer({
    super.key,
    required this.session,
    required this.child,
  });
  final IdentitySession session;
  final String child;

  @override
  Widget build(BuildContext context) => Drawer(
    width: math.min(MediaQuery.sizeOf(context).width * .85, 320),
    shape: const RoundedRectangleBorder(),
    backgroundColor: context.color.surface,
    semanticLabel: context.copy.tutorChatConversations,
    child: SafeArea(
      child: TutorChatHistory(
        session: session,
        child: child,
        dismiss: () => Scaffold.of(context).closeDrawer(),
        closeOnSelect: true,
      ),
    ),
  );
}

class TutorChatHistory extends ConsumerWidget {
  const TutorChatHistory({
    super.key,
    required this.session,
    required this.child,
    required this.dismiss,
    this.closeOnSelect = false,
  });

  final IdentitySession session;
  final String child;
  final VoidCallback dismiss;
  final bool closeOnSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = tutorChatViewModelProvider(session, child);
    final view = ref.watch(provider);
    final model = ref.read(provider.notifier);
    final c = context.copy;
    final now = DateTime.now().toUtc().add(const Duration(hours: 8));
    final start = DateTime.utc(now.year, now.month, now.day);
    final previous = start.subtract(const Duration(days: 1));
    final groups = <String, List<TutorConversationSummary>>{};
    for (final item in view.history) {
      final local = item.updatedAt.toUtc().add(const Duration(hours: 8));
      final group = !local.isBefore(start)
          ? c.today
          : local.isBefore(previous)
          ? c.tutorChatEarlier
          : c.tutorChatYesterday;
      groups.putIfAbsent(group, () => []).add(item);
    }
    return Material(
      color: context.color.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 8, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    c.tutorChatConversations,
                    style: context.type.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: dismiss,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: FilledButton.icon(
              onPressed: view.busy
                  ? null
                  : () async {
                      await newTutorChat(context, view, model);
                      if (closeOnSelect && context.mounted) dismiss();
                    },
              icon: const Icon(Icons.add),
              label: Text(c.tutorChatNew),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                if (view.history.isEmpty &&
                    (view.historyLoading || view.restoring))
                  const LoadingSkeleton.rows()
                else if (view.history.isEmpty && view.historyError == null)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      c.tutorChatHistoryEmpty,
                      style: context.type.bodySmall,
                    ),
                  ),
                for (final group in groups.entries) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 10, 8, 4),
                    child: Text(
                      group.key,
                      style: context.type.labelMedium?.copyWith(
                        color: context.color.onSurfaceVariant,
                      ),
                    ),
                  ),
                  for (final item in group.value)
                    ListTile(
                      key: ValueKey(item.id),
                      minTileHeight: 54,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                      horizontalTitleGap: 8,
                      leading: const Icon(Icons.chat_bubble_outline, size: 19),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      selectedTileColor: context.color.primaryContainer,
                      selected: view.selected == item.id,
                      title: Text(
                        tutorConversationTitle(context, item),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.type.labelLarge,
                      ),
                      subtitle: item.preview == null
                          ? null
                          : Text(
                              item.preview!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.type.bodySmall,
                            ),
                      onTap: view.busy
                          ? null
                          : () {
                              if (closeOnSelect) dismiss();
                              model.select(item.id);
                            },
                    ),
                ],
                if (view.historyError case final error?)
                  IdentityLoadError(error: error, retry: model.loadHistory)
                else if (view.hasMore)
                  TextButton(
                    onPressed: view.historyLoading
                        ? null
                        : () => model.loadHistory(more: true),
                    child: Text(c.tutorChatMoreHistory),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
