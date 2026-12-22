import 'package:ai_tutor/features/settings/data/models/family.dart';
import 'package:ai_tutor/features/settings/presentation/view_models/family_view_models.dart';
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
  final _search = TextEditingController();
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _assign(HouseholdTask task) => showWorkspaceDialog<void>(
    context: context,
    builder: (_) => TaskAssignmentSheet(session: _session, task: task),
  );

  IdentitySession get _session => widget.session;

  Future<void> _open(HouseholdTask task) => context.push(
    Uri(
      path: WorkspaceScreen.exercise.path,
      queryParameters: {'id': task.id},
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
    final people = familyChildrenProvider(_session);
    final profiles = ref.watch(people);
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        const LibrarySections(),
        if (tasks.value?.isNotEmpty == true || _filter.active)
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  onChanged: (title) => setState(
                    () => _filter = LibraryFilter(
                      subject: _filter.subject,
                      type: _filter.type,
                      title: title,
                      content: _filter.content,
                    ),
                  ),
                  decoration: InputDecoration(
                    labelText: c.searchActivities,
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _filter.title.isEmpty
                        ? null
                        : IconButton(
                            tooltip: c.clearSearch,
                            icon: const Icon(Icons.close),
                            onPressed: () => setState(() {
                              _search.clear();
                              _filter = LibraryFilter(
                                subject: _filter.subject,
                                type: _filter.type,
                                content: _filter.content,
                              );
                            }),
                          ),
                  ),
                ),
              ),
              IconButton.filledTonal(
                tooltip: c.taskFilters,
                icon: Icon(
                  _filter.active ? Icons.filter_alt : Icons.filter_alt_outlined,
                ),
                onPressed: () async {
                  final value = await showWorkspaceDialog<LibraryFilter>(
                    context: context,
                    builder: (_) => LibraryFilterSheet(value: _filter),
                  );
                  if (mounted && value != null) {
                    setState(() {
                      _filter = value;
                      _search.text = value.title;
                    });
                  }
                },
              ),
            ],
          ),
        if (loading) const LoadingSkeleton.rows(),
        if (tasks.error case final error?)
          IdentityLoadError(
            error: error,
            retry: () => ref.invalidate(provider),
          ),
        if (profiles.error case final error? when tasks.error == null)
          IdentityLoadError(error: error, retry: () => ref.invalidate(people)),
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
                    subtitle: Text(switch (job.state) {
                      'queued' => c.exerciseQueued,
                      'running' => c.exerciseGenerating,
                      _ => c.exerciseGenerationFailed,
                    }),
                    trailing: _jobAction(job, commands),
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
                      onPressed: () => setState(() {
                        _search.clear();
                        _filter = const LibraryFilter();
                      }),
                      child: Text(c.libraryClearFilters),
                    )
                  : null,
            )
          else
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, task) in list.indexed) ...[
                    if (index > 0)
                      const Divider(height: 1, indent: 12, endIndent: 12),
                    _activity(
                      task,
                      indexedJobs[task.id],
                      commands,
                      profiles.asData?.value,
                    ),
                  ],
                ],
              ),
            ),
      ],
    );
  }

  Widget _activity(
    HouseholdTask task,
    ExerciseDraftJob? job,
    TaskCommands commands,
    List<Child>? children,
  ) {
    final c = context.copy;
    final assigned = [
      for (final child in children ?? const <Child>[])
        if (task.assignedChildIds.contains(child.id)) child.alias,
    ];
    final canAssign =
        children?.any((child) => canAssignTo(task, child)) ?? false;
    final details = [
      subjectLabel(context, task.subject),
      if (task.script != null)
        '${c.enChunks} · ${task.words.length}'
      else if (task.kind == 'dictation')
        c.dictationPaperWordCount(task.words.length),
      if (task.dictationDate case final date?)
        MaterialLocalizations.of(context).formatShortDate(DateTime.parse(date)),
      if (job case final draft? when draft.active)
        draft.state == 'queued' ? c.exerciseQueued : c.exerciseGenerating,
      if (job case final draft? when draft.saved < draft.requested)
        c.exerciseReadyCount(draft.saved, draft.requested)
      else if (task.englishPack == 'spelling') ...[
        if (task.title != c.enManualTitle) c.enManualTitle,
        if (task.script == null) c.dictationPaperWordCount(task.words.length),
      ] else if (task.sentences.isNotEmpty)
        '${c.enPack} · ${c.exerciseCount(task.sentences.length)}'
      else if (task.kind == 'practice')
        c.exerciseCount(task.questions.length),
      if (task.examMinutes case final minutes?) c.timedPaperMinutes(minutes),
      if (task.audioTotal > task.audioReady) taskAudioStatus(context, task),
      if (!task.enabled) c.childDisabled,
      if (!task.reviewed) c.planDraft,
    ].join(' · ');
    final info = ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: IconTile.subject(context, task.subject),
      title: Text(task.title, style: context.type.titleMedium),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Text(details),
          if (children != null)
            Semantics(
              liveRegion: true,
              child: assigned.isEmpty
                  ? StatusLabel(c.taskUnassigned, Icons.person_outline)
                  : StatusLabel(
                      c.taskAssignedTo(assigned.join(', ')),
                      Icons.assignment_turned_in_outlined,
                      accent: context.color.primary,
                    ),
            ),
        ],
      ),
    );
    final actions = <Widget>[
      if (job != null) ?_jobAction(job, commands),
      if (task.readyToAssign && canAssign)
        FilledButton.tonalIcon(
          label: Text(c.taskAssign),
          icon: const Icon(Icons.assignment_ind_outlined),
          onPressed: _busy ? null : () => _assign(task),
        ),
      if (canAssign &&
          task.kind == 'dictation' &&
          task.subject == 'english' &&
          task.audioReady < task.audioTotal &&
          task.enabled &&
          task.reviewed)
        TextButton.icon(
          icon: const Icon(Icons.record_voice_over_outlined),
          label: Text(c.enReadToChild),
          onPressed: _busy
              ? null
              : () => _mutate(task.id!, () async {
                  final saved = await commands.save(
                    HouseholdTask(
                      kind: 'practice',
                      subject: 'english',
                      title: task.script == null ? c.enManualTitle : task.title,
                      englishPack: 'spelling',
                      script: task.script,
                      dictationDate: task.dictationDate,
                      words: task.words,
                    ),
                  );
                  if (mounted) await _assign(saved);
                }),
        ),
      if (task.canEdit && task.reviewed)
        IconButton(
          tooltip: task.enabled ? c.childDisable : c.childEnable,
          icon: _busy && _busyId == task.id
              ? const ActionSpinner(size: 20)
              : Icon(
                  task.enabled
                      ? Icons.block_outlined
                      : Icons.check_circle_outline,
                ),
          onPressed: _busy
              ? null
              : () => _mutate(task.id!, () async {
                  await commands.save(task.copyWith(enabled: !task.enabled));
                }),
        ),
      if (task.canEdit)
        IconButton(
          tooltip: c.taskDelete,
          icon: const Icon(Icons.delete_outline),
          color: context.color.error,
          onPressed: _busy ? null : () => _delete(task, commands),
        ),
    ];
    final row = LayoutBuilder(
      builder: (context, bounds) {
        final wide =
            bounds.maxWidth >= MediaQuery.textScalerOf(context).scale(550);
        final controls = Wrap(
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 4,
          children: actions,
        );
        return wide
            ? Row(
                children: [
                  Expanded(child: info),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: bounds.maxWidth * .55,
                    ),
                    child: controls,
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [info, controls],
              );
      },
    );
    return InkWell(
      onTap: _busy || job?.active == true ? null : () => _open(task),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: 12,
          vertical: actions.isEmpty ? 0 : 6,
        ),
        child: actions.isEmpty ? info : row,
      ),
    );
  }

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
          labelPadding: const EdgeInsets.symmetric(horizontal: 4),
          tabs: [
            Tab(text: c.exerciseActivities),
            Tab(text: c.libraryAssignments),
          ],
          onTap: (index) {
            if (index == active) return;
            DefaultTabController.of(tabContext).index = active;
            if (index == 1) {
              context.push(WorkspaceScreen.libraryAssignments.path);
            } else if (context.canPop()) {
              context.pop();
            } else {
              context.go(WorkspaceScreen.tasks.path);
            }
          },
        ),
      ),
    );
  }
}
