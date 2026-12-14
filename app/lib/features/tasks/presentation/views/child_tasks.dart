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
    final done = visible?.where((task) => task.completedAt != null).length ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TaskFilterChips(
              value: period,
              onChanged: (value) => setState(() => _period = value),
            ),
            if (done > 0)
              StatusLabel(
                c.taskCompletedCount(done, visible!.length),
                Icons.check_circle_outline,
                accent: successColor(context),
              ),
          ],
        ),
        if (assigned.error case final error?)
          IdentityLoadError(error: error, retry: refresh),
        if (assigned.isLoading && !assigned.hasValue && !assigned.hasError)
          const LoadingSkeleton.rows(),
        if (visible case final list?) ...[
          if (list.isEmpty && !assigned.hasError)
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
          for (final (index, task) in list.indexed)
            if (index == 0 && task.completedAt == null)
              _nextTask(context, task)
            else
              Panel(
                padding: EdgeInsets.zero,
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  leading: IconTile.subject(context, task.subject),
                  title: Text(task.title, style: context.type.titleMedium),
                  subtitle: Text(assignmentDetails(context, task)),
                  trailing: task.completedAt == null
                      ? const Icon(Icons.chevron_right)
                      : Tooltip(
                          message: c.done,
                          child: Icon(
                            Icons.check_circle,
                            color: successColor(context),
                          ),
                        ),
                  onTap: () => _open(context, task),
                ),
              ),
        ],
      ],
    );
  }

  Widget _nextTask(BuildContext context, AssignedTask task) {
    final c = context.copy;
    const blue = Color(0xFF213E8A);
    return Material(
      color: blue,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final art =
              bounds.maxWidth < MediaQuery.textScalerOf(context).scale(320)
              ? 0.0
              : bounds.maxWidth * .4;
          return Stack(
            children: [
              if (art > 0)
                Positioned(
                  top: 0,
                  bottom: 0,
                  right: 0,
                  width: art,
                  child: Ink(
                    decoration: const BoxDecoration(
                      image: DecorationImage(
                        image: readingArt,
                        fit: BoxFit.cover,
                      ),
                    ),
                    child: Ink(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [blue, Color(0x00213E8A)],
                          stops: [0, .48],
                        ),
                      ),
                    ),
                  ),
                ),
              ListTile(
                contentPadding: EdgeInsets.fromLTRB(20, 12, 16 + art * .78, 12),
                textColor: Colors.white,
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Text(
                      c.taskUpNext,
                      style: context.type.labelLarge?.copyWith(
                        color: const Color(0xFFFFD794),
                      ),
                    ),
                    Text(
                      task.title,
                      style: context.type.headlineSmall?.copyWith(
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 16,
                  children: [
                    Text(assignmentDetails(context, task)),
                    StatusLabel(
                      c.taskOpen,
                      Icons.play_circle_fill_rounded,
                      accent: Colors.white,
                    ),
                  ],
                ),
                onTap: () => _open(context, task),
              ),
            ],
          );
        },
      ),
    );
  }
}
