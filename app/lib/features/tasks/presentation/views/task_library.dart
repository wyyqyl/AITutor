import 'package:ai_tutor/core/navigation/workspace_actions.dart';
import 'package:ai_tutor/core/navigation/workspace_screen.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:ai_tutor/features/practice_sets/presentation/views/practice_set_error.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';
import '../view_models/task_view_models.dart';
import 'task_audio_status.dart';
import 'task_assignment_sheet.dart';
import 'task_library_filters.dart';

class TaskLibrary extends ConsumerStatefulWidget {
  const TaskLibrary({super.key, required this.session});
  final IdentitySession session;

  @override
  ConsumerState<TaskLibrary> createState() => _TaskLibraryState();
}

class _TaskLibraryState extends ConsumerState<TaskLibrary> {
  String? _busyId;
  bool get _busy => _busyId != null;
  Object? _error;
  LibraryFilter _filter = const LibraryFilter();
  IdentitySession get _session => widget.session;

  Future<void> _open([HouseholdTask? task]) => context.push(
    Uri(
      path: WorkspaceScreen.exercise.path,
      queryParameters: {if (task != null) 'id': task.id},
    ).toString(),
  );

  Future<void> _mutate(String id, Future<void> Function() action) async {
    setState(() {
      _busyId = id;
      _error = null;
    });
    try {
      await action();
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _delete(HouseholdTask task, TaskCommands commands) async {
    final c = context.copy;
    final confirmed = await showConfirmationDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(c.taskDelete),
        content: Text(c.taskDeleteConfirm(task.title)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(c.taskDelete),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) {
      await _mutate(task.id!, () => commands.delete(task.id!));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final provider = householdTasksProvider(_session);
    final tasks = ref.watch(provider);
    final jobProvider = exerciseDraftJobsProvider(_session);
    final jobs = ref.watch(jobProvider);
    ref.listen(jobProvider, (before, after) {
      final recorded = {
        for (final job in before?.value?.jobs ?? <ExerciseDraftJob>[])
          job.id: job,
      };
      if (after.value?.jobs.any((job) {
            final old = recorded[job.id];
            return job.taskId != null &&
                !job.active &&
                (old == null || old.active || old.saved != job.saved);
          }) ??
          false) {
        ref.invalidate(provider);
      }
    });
    final commands = ref.watch(taskCommandsProvider(_session));
    final generation = jobs.value?.jobs ?? const <ExerciseDraftJob>[];
    final openDrafts = tasks.value
        ?.where((task) => !task.reviewed)
        .map((task) => task.id)
        .toSet();
    final indexedJobs = {
      for (final job in generation)
        if (openDrafts?.contains(job.taskId) ?? false) ?job.taskId: job,
    };
    final queued = generation.where(
      (job) => job.taskId == null && (job.active || job.canRetry),
    );
    final loading = tasks.isLoading && !tasks.hasValue && !tasks.hasError;
    return WorkspaceActions(
      actions: [
        IconButton(
          tooltip: c.taskFilters,
          icon: Icon(
            _filter.active ? Icons.filter_alt : Icons.filter_alt_outlined,
          ),
          onPressed: () async {
            final value = await showModalBottomSheet<LibraryFilter>(
              context: context,
              isScrollControlled: true,
              builder: (_) => LibraryFilterSheet(value: _filter),
            );
            if (mounted && value != null) setState(() => _filter = value);
          },
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          const LibrarySections(),
          if (loading) const LoadingSkeleton.rows(),
          if (tasks.error case final error?)
            IdentityLoadError(
              error: error,
              retry: () => ref.invalidate(provider),
            ),
          if (jobs.error case final error? when tasks.error == null)
            IdentityLoadError(
              error: error,
              retry: () => ref.invalidate(jobProvider),
            ),
          if (_error case final error?) PracticeSetError(error: error),
          if (queued.isNotEmpty)
            Panel(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Column(
                children: [
                  for (final (index, job) in queued.indexed) ...[
                    if (index > 0) const Divider(height: 1),
                    ListTile(
                      leading: const IconTile(Icons.auto_awesome_outlined),
                      title: Text(subjectLabel(context, job.subject)),
                      subtitle: _activityDetails(
                        switch (job.state) {
                          'queued' => c.exerciseQueued,
                          'running' => c.exerciseGenerating,
                          _ => c.exerciseGenerationFailed,
                        },
                        [?_jobAction(job, commands)],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          if (tasks.value?.where(_filter.matches).toList() case final list?)
            if (list.isEmpty)
              EmptyPanel(
                _filter.active ? Icons.search_off : Icons.auto_stories_outlined,
                _filter.active ? c.libraryNoMatches : c.exerciseEmpty,
                action: _filter.active
                    ? OutlinedButton(
                        onPressed: () =>
                            setState(() => _filter = const LibraryFilter()),
                        child: Text(c.libraryClearFilters),
                      )
                    : FilledButton.icon(
                        onPressed: _open,
                        icon: const Icon(Icons.add),
                        label: Text(c.exerciseCreate),
                      ),
              )
            else
              Panel(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (index, task) in list.indexed) ...[
                      if (index > 0) const Divider(height: 1),
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 2,
                        ),
                        leading: IconTile.subject(context, task.subject),
                        title: Text(
                          task.title,
                          style: context.type.titleMedium,
                        ),
                        subtitle: _activityDetails(
                          [
                            subjectLabel(context, task.subject),
                            if (task.kind == 'dictation') c.dictation,
                            if (task.dictationDate case final date?)
                              MaterialLocalizations.of(context)
                                  .formatShortDate(DateTime.parse(date)),
                            if (indexedJobs[task.id] case final job?
                                when job.active)
                              job.state == 'queued'
                                  ? c.exerciseQueued
                                  : c.exerciseGenerating,
                            if (indexedJobs[task.id] case final job?
                                when job.saved < job.requested)
                              c.exerciseReadyCount(job.saved, job.requested)
                            else if (task.kind == 'practice')
                              c.exerciseCount(task.questions.length),
                            if (task.examMinutes case final minutes?)
                              c.timedPaperMinutes(minutes),
                            if (task.audioTotal > task.audioReady)
                              taskAudioStatus(context, task),
                            if (!task.enabled) c.childDisabled,
                            if (!task.reviewed) c.planDraft,
                          ].join(' · '),
                          [
                            if (indexedJobs[task.id] case final job?)
                              ?_jobAction(job, commands),
                            if (task.readyToAssign)
                              TextButton.icon(
                                label: Text(c.taskAssign),
                                icon: const Icon(Icons.assignment_ind_outlined),
                                onPressed: _busy
                                    ? null
                                    : () => showModalBottomSheet<void>(
                                        context: context,
                                        isScrollControlled: true,
                                        builder: (_) => TaskAssignmentSheet(
                                          session: _session,
                                          task: task,
                                        ),
                                      ),
                              ),
                            if (task.canEdit)
                              PopupMenuButton<String>(
                                enabled: !_busy,
                                icon: _busy && _busyId == task.id
                                    ? const ActionSpinner(size: 20)
                                    : null,
                                onSelected: (action) {
                                  switch (action) {
                                    case 'state':
                                      _mutate(task.id!, () async {
                                        await commands.save(
                                          task.copyWith(enabled: !task.enabled),
                                        );
                                      });
                                    case 'delete':
                                      _delete(task, commands);
                                  }
                                },
                                itemBuilder: (_) => [
                                  if (task.reviewed)
                                    PopupMenuItem(
                                      value: 'state',
                                      child: Text(
                                        task.enabled
                                            ? c.childDisable
                                            : c.childEnable,
                                      ),
                                    ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text(c.taskDelete),
                                  ),
                                ],
                              ),
                          ],
                        ),
                        onTap: _busy || indexedJobs[task.id]?.active == true
                            ? null
                            : () => _open(task),
                      ),
                    ],
                  ],
                ),
              ),
        ],
      ),
    );
  }

  Widget _activityDetails(String details, List<Widget> actions) =>
      LayoutBuilder(
        builder: (context, constraints) {
          final text = Text(details);
          if (constraints.maxWidth <
              MediaQuery.textScalerOf(context).scale(440)) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                text,
                if (actions.isNotEmpty) Wrap(children: actions),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: text),
              ...actions,
            ],
          );
        },
      );

  Widget? _jobAction(ExerciseDraftJob job, TaskCommands commands) {
    final c = context.copy;
    if (job.canRetry) {
      return IconButton(
        tooltip: job.saved == 0
            ? c.exerciseRetryGeneration
            : c.exerciseRetryMissing,
        onPressed: _busy
            ? null
            : () => _mutate(job.id, () async {
                await commands.retryDraft(job);
              }),
        icon: _busyId == job.id
            ? const ActionSpinner(size: 20)
            : const Icon(Icons.refresh),
      );
    }
    if (job.notify) {
      return IconButton(
        tooltip: c.exerciseMute,
        onPressed: _busy
            ? null
            : () => _mutate(job.id, () => commands.muteDraft(job)),
        icon: _busyId == job.id
            ? const ActionSpinner(size: 20)
            : const Icon(Icons.notifications_off_outlined),
      );
    }
    return null;
  }
}

class LibrarySections extends StatelessWidget {
  const LibrarySections({super.key, this.selected = WorkspaceScreen.tasks});

  final WorkspaceScreen selected;

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final active = selected == WorkspaceScreen.tasks ? 0 : 1;
    return DefaultTabController(
      key: ValueKey(selected),
      length: 2,
      initialIndex: active,
      child: Builder(
        builder: (tabContext) => TabBar(
          tabs: [
            Tab(text: c.exerciseActivities),
            Tab(text: c.libraryAssignments),
          ],
          onTap: (index) {
            if (index == active) return;
            DefaultTabController.of(tabContext).index = active;
            context.go(
              index == 0
                  ? WorkspaceScreen.tasks.path
                  : WorkspaceScreen.libraryAssignments.path,
            );
          },
        ),
      ),
    );
  }
}
