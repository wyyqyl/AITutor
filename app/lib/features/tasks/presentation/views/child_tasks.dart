import 'package:ai_tutor/core/navigation/workspace_screen.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';
import 'task_editor.dart';
import 'task_filters.dart';

class ChildAssignments extends StatefulWidget {
  const ChildAssignments({
    super.key,
    required this.assigned,
    required this.refresh,
  });
  final AsyncValue<List<AssignedTask>> assigned;
  final VoidCallback refresh;

  @override
  State<ChildAssignments> createState() => _ChildAssignmentsState();
}

class _ChildAssignmentsState extends State<ChildAssignments> {
  TaskPeriod _period = TaskPeriod.today;
  AsyncValue<List<AssignedTask>> get assigned => widget.assigned;
  VoidCallback get refresh => widget.refresh;

  Future<void> _open(BuildContext context, AssignedTask task) async {
    final c = context.copy;
    switch (task.kind) {
      case 'dictation':
        await context.push(
          Uri(
            path: WorkspaceScreen.dictation.path,
            queryParameters: {'assignment': task.id},
          ).toString(),
        );
      case 'practice':
        final minutes = task.examMinutes;
        if (minutes != null && task.completedAt == null) {
          final ready = await showConfirmationDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              scrollable: true,
              title: Text(c.timedPaper),
              content: Text(c.timedPaperStart(minutes)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(c.timedPaperOpen),
                ),
              ],
            ),
          );
          if (ready != true || !context.mounted) return;
        }
        await context.push(
          Uri(
            path: WorkspaceScreen.player.path,
            queryParameters: {'set': task.practiceId, 'version': '1'},
          ).toString(),
        );
    }
    if (context.mounted) refresh();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final tasks = assigned.value;
    final visible = (tasks == null ? null : filterTasks(tasks, _period))
      ?..sort((a, b) {
        if (a.completedAt case final completed?) {
          return b.completedAt?.compareTo(completed) ?? 1;
        }
        if (b.completedAt != null) return -1;
        return (a.dueOn ?? '9999').compareTo(b.dueOn ?? '9999');
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        TaskFilterChips(
          value: _period,
          onChanged: (value) => setState(() => _period = value),
        ),
        if (assigned.error case final error?)
          IdentityLoadError(error: error, retry: refresh),
        if (assigned.isLoading && !assigned.hasValue && !assigned.hasError)
          const LoadingSkeleton.rows(),
        if (visible case final list?)
          if (list.isEmpty)
            Text(c.tasksNoneInView)
          else
            for (final task in list)
              Panel(
                padding: EdgeInsets.zero,
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                  leading: IconTile(taskSubjectIcon(task.subject)),
                  title: Text(task.title),
                  subtitle: Text(
                    [
                      taskType(context, task.kind),
                      if (task.examMinutes case final duration?)
                        c.timedPaperMinutes(duration)
                      else
                        subjectLabel(context, task.subject),
                      if (task.dueOn case final due?)
                        MaterialLocalizations.of(context)
                            .formatShortDate(DateTime.parse(due)),
                    ].join(' · '),
                  ),
                  trailing: task.completedAt == null
                      ? null
                      : Tooltip(
                          message: c.done,
                          child: Icon(
                            Icons.check_circle_outline,
                            color: successColor(context),
                          ),
                        ),
                  onTap: () => _open(context, task),
                ),
              ),
      ],
    );
  }
}
