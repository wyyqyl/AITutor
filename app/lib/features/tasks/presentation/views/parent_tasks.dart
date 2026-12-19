import 'package:ai_tutor/features/settings/presentation/views/parent_child_panel.dart';
import 'package:ai_tutor/core/navigation/workspace_screen.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';
import '../view_models/task_view_models.dart';
import 'task_assignment_sheet.dart';
import 'task_filters.dart';

class ParentTasks extends ConsumerStatefulWidget {
  const ParentTasks({
    super.key,
    required this.session,
    required this.child,
    this.pendingOnly = false,
  });
  final IdentitySession session;
  final String child;
  final bool pendingOnly;
  @override
  ConsumerState<ParentTasks> createState() => _ParentTasksState();
}

class _ParentTasksState extends ConsumerState<ParentTasks> {
  TaskPeriod _period = TaskPeriod.all;
  Object? _error;
  bool _busy = false;

  Future<void> _remove(AssignedTask task) async {
    final c = context.copy;
    final confirmed = await showConfirmationDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(c.taskUnassign),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            LearnerLabel(session: widget.session, child: task.childId),
            Text(c.taskUnassignConfirm(task.title)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(
              MaterialLocalizations.of(dialogContext).cancelButtonLabel,
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(c.taskUnassign),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(taskCommandsProvider(widget.session)).unassign(task);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = childTasksProvider(widget.session, widget.child);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (!widget.pendingOnly)
          TaskFilterChips(
            value: _period,
            onChanged: (value) => setState(() => _period = value),
          ),
        if (_error case final error?) Text(identityMessage(context, error)),
        ref
            .watch(provider)
            .when(
              loading: () => const LoadingSkeleton.rows(),
              error: (error, _) => IdentityLoadError(
                error: error,
                retry: () => ref.invalidate(provider),
              ),
              data: (all) {
                final tasks = filterTasks(
                  all,
                  widget.pendingOnly ? TaskPeriod.pending : _period,
                );
                if (tasks.isEmpty) {
                  return EmptyPanel(
                    Icons.assignment_turned_in_outlined,
                    context.copy.tasksNoneInView,
                    action: FilledButton.tonalIcon(
                      onPressed: () => context.go(WorkspaceScreen.tasks.path),
                      icon: const Icon(Icons.folder_open_outlined),
                      label: Text(context.copy.libraryOpen),
                    ),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                    if (widget.pendingOnly)
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            context.copy.tasksToDo,
                            style: context.type.titleMedium,
                          ),
                          TextButton.icon(
                            onPressed: () => context.go(
                              WorkspaceScreen.libraryAssignments.path,
                            ),
                            icon: const Icon(Icons.arrow_forward),
                            iconAlignment: IconAlignment.end,
                            label: Text(context.copy.tasksSeeAll),
                          ),
                        ],
                      ),
                    Panel(
                      padding: const EdgeInsetsDirectional.only(
                        start: 10,
                        end: 4,
                      ),
                      child: Column(
                        children: [
                          for (final (index, task) in tasks.indexed) ...[
                            if (index > 0) const Divider(height: 1),
                            _row(context, task),
                          ],
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
      ],
    );
  }

  Widget _row(BuildContext context, AssignedTask task) {
    final c = context.copy;
    final done = task.completedAt != null;
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(task.title, style: context.type.titleMedium),
        Text(
          assignmentDetails(context, task),
          style: context.type.bodyMedium?.copyWith(
            color: context.color.onSurfaceVariant,
          ),
        ),
      ],
    );
    final actions = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton.icon(
          label: Text(c.taskEditAssignment),
          icon: const Icon(Icons.edit_outlined),
          onPressed: _busy
              ? null
              : () => showWorkspaceDialog<void>(
                  context: context,
                  builder: (_) => TaskAssignmentSheet(
                    session: widget.session,
                    assignment: task,
                  ),
                ),
        ),
        IconButton(
          tooltip: c.taskUnassign,
          icon: const Icon(Icons.link_off_outlined),
          onPressed: _busy ? null : () => _remove(task),
        ),
      ],
    );
    return InkWell(
      onTap: () => context.push(
        Uri(
          path: WorkspaceScreen.exercise.path,
          queryParameters: {'id': task.taskId},
        ).toString(),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: LayoutBuilder(
          builder: (context, bounds) {
            final inline =
                bounds.maxWidth >= MediaQuery.textScalerOf(context).scale(560);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  spacing: 12,
                  children: [
                    IconTile.subject(context, task.subject),
                    Expanded(child: details),
                    if (!widget.pendingOnly)
                      Tooltip(
                        message: done ? c.done : c.tasksPending,
                        child: Icon(
                          done
                              ? Icons.check_circle_outline
                              : Icons.radio_button_unchecked,
                          color: done
                              ? successColor(context)
                              : context.color.onSurfaceVariant,
                          size: 20,
                        ),
                      ),
                    if (inline) actions,
                  ],
                ),
                if (!inline)
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: actions,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
