import 'package:ai_tutor/core/navigation/workspace_screen.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';
import 'task_filters.dart';

class ChildAssignments extends StatefulWidget {
  const ChildAssignments({
    super.key,
    required this.assigned,
    required this.refresh,
    required this.openReviews,
  });
  final AsyncValue<List<AssignedTask>> assigned;
  final VoidCallback refresh;
  final VoidCallback? openReviews;

  @override
  State<ChildAssignments> createState() => _ChildAssignmentsState();
}

class _ChildAssignmentsState extends State<ChildAssignments> {
  TaskPeriod? _period;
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
            queryParameters: task.englishPack != null
                ? {'english': task.id}
                : {'set': task.practiceId, 'version': '1'},
          ).toString(),
        );
    }
    if (context.mounted) refresh();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final tasks = assigned.value;
    final pending =
        tasks?.where((task) => task.completedAt == null) ??
        const <AssignedTask>[];
    final hasPending = pending.isNotEmpty;
    final today = familyToday();
    final period =
        _period ??
        (hasPending && !pending.any((task) => task.dueOn == today)
            ? TaskPeriod.pending
            : TaskPeriod.today);
    final visible = (tasks == null ? null : filterTasks(tasks, period))
      ?..sort((a, b) {
        if (a.completedAt case final completed?) {
          return b.completedAt?.compareTo(completed) ?? 1;
        }
        if (b.completedAt != null) return -1;
        return (a.dueOn ?? '9999').compareTo(b.dueOn ?? '9999');
      });
    final todo =
        visible?.where((task) => task.completedAt == null).toList() ?? [];
    final done =
        visible?.where((task) => task.completedAt != null).toList() ?? [];
    final next = todo.firstOrNull;
    final total = todo.length + done.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (assigned.error case final error?)
          IdentityLoadError(error: error, retry: refresh),
        if (assigned.isLoading && !assigned.hasValue && !assigned.hasError)
          const LoadingSkeleton.rows(),
        if (next != null)
          _nextTask(context, next, done.length, total)
        else if (visible != null && !assigned.hasError)
          EmptyPanel(
            hasPending ? Icons.event_available_outlined : Icons.task_alt,
            hasPending
                ? c.tasksNoneToday
                : tasks!.isEmpty
                ? c.tasksNoneInView
                : c.tasksCaughtUp,
            action: hasPending
                ? FilledButton(
                    onPressed: () =>
                        setState(() => _period = TaskPeriod.pending),
                    child: Text(c.tasksSeePending),
                  )
                : widget.openReviews == null
                ? null
                : FilledButton(
                    onPressed: widget.openReviews,
                    child: Text(c.tasksOpenReviews),
                  ),
          ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            if (todo.length > 1)
              Text(c.taskUpNext, style: context.type.titleMedium),
            TaskFilterChips(
              value: period,
              onChanged: (value) => setState(() => _period = value),
            ),
          ],
        ),
        if (todo.length > 1 || done.isNotEmpty)
          Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final task in todo.skip(1)) _row(context, task),
                if (done.isNotEmpty) ...[
                  ListTile(
                    leading: Icon(
                      Icons.check_circle_outline,
                      color: successColor(context),
                    ),
                    title: Text('${c.done} · ${done.length}'),
                  ),
                  for (final task in done) _row(context, task),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _row(BuildContext context, AssignedTask task) => ListTile(
    leading: IconTile.subject(context, task.subject),
    title: Text(task.title, style: context.type.titleMedium),
    subtitle: Text(assignmentDetails(context, task)),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => _open(context, task),
  );

  Widget _nextTask(
    BuildContext context,
    AssignedTask task,
    int done,
    int total,
  ) {
    final c = context.copy;
    final large = MediaQuery.textScalerOf(context).scale(14) > 20;
    return Panel(
      tinted: true,
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: () => _open(context, task),
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Row(
                spacing: 12,
                children: [
                  if (!large) IconTile.subject(context, task.subject),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          task.title,
                          style: large || MediaQuery.sizeOf(context).width < 360
                              ? context.type.titleLarge
                              : context.type.headlineSmall,
                        ),
                        Text(
                          assignmentDetails(context, task),
                          style: context.type.bodyMedium?.copyWith(
                            color: context.color.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
              if (total > 1 && done > 0)
                Row(
                  spacing: 12,
                  children: [
                    Expanded(
                      child: LinearProgressIndicator(value: done / total),
                    ),
                    Flexible(
                      child: Text(
                        large
                            ? '$done / $total'
                            : c.taskCompletedCount(done, total),
                        semanticsLabel: c.taskCompletedCount(done, total),
                        style: context.type.labelLarge,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
