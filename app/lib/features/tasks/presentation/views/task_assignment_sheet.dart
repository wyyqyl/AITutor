import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:ai_tutor/features/settings/presentation/view_models/family_view_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';
import '../view_models/task_view_models.dart';
import 'task_filters.dart';

class TaskAssignmentSheet extends ConsumerStatefulWidget {
  const TaskAssignmentSheet({
    super.key,
    required this.session,
    this.task,
    this.assignment,
  }) : assert((task == null) != (assignment == null));
  final IdentitySession session;
  final HouseholdTask? task;
  final AssignedTask? assignment;
  @override
  ConsumerState<TaskAssignmentSheet> createState() =>
      _TaskAssignmentSheetState();
}

class _TaskAssignmentSheetState extends ConsumerState<TaskAssignmentSheet> {
  late final _selected = {
    if (widget.assignment case final value?) value.childId,
  };
  late String? _date = widget.assignment?.dueOn;
  bool _busy = false;
  Object? _error;
  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final assignment = widget.assignment;
    final provider = familyChildrenProvider(widget.session);
    final profiles = ref.watch(provider);
    final libraryProvider = householdTasksProvider(widget.session);
    final library = ref.watch(libraryProvider);
    final taskId = assignment?.taskId ?? widget.task!.id;
    final task = library.value?.where((item) => item.id == taskId).firstOrNull;
    final children = profiles.value
        ?.where(
          (child) =>
              child.id == assignment?.childId ||
              (task != null &&
                  (assignment != null ||
                      (task.readyToAssign &&
                          task.version == widget.task!.version)) &&
                  canAssignTo(task, child, original: assignment)),
        )
        .toList();
    final recipients = children
        ?.where((child) => _selected.contains(child.id))
        .toList();
    final valid =
        recipients != null &&
        recipients.isNotEmpty &&
        !profiles.isLoading &&
        !library.isLoading;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            DefaultTextStyle.merge(
              style: context.type.titleLarge,
              child: CloseSheetTitle(
                assignment?.title ?? widget.task!.title,
                enabled: !_busy,
              ),
            ),
            if (widget.task?.englishPack == 'spelling') ...[
              Text(c.enManualHelp),
              Text(widget.task!.words.join(' · ')),
            ] else if (widget.task?.englishPack == 'custom')
              Text(c.exerciseCount(widget.task!.sentences.length)),
            if ((profiles.error ?? library.error) case final error?)
              IdentityLoadError(
                error: error,
                retry: () {
                  ref.invalidate(provider);
                  ref.invalidate(libraryProvider);
                },
              )
            else if (!profiles.hasValue || !library.hasValue)
              const LoadingSkeleton.rows(rows: 2)
            else if (children == null || children.isEmpty)
              Text(c.taskNoRecipients)
            else ...[
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(c.recipients, style: context.type.titleMedium),
                  for (final child in children)
                    FilterChip(
                      label: Text(child.alias),
                      selected: _selected.contains(child.id),
                      onSelected:
                          _busy ||
                              (assignment == null &&
                                  !_selected.contains(child.id) &&
                                  recipients!.length >= 20)
                          ? null
                          : (value) => setState(() {
                              if (value) {
                                if (assignment != null) _selected.clear();
                                _selected.add(child.id);
                              } else {
                                _selected.remove(child.id);
                              }
                            }),
                    ),
                ],
              ),
              TaskDateButton(
                label: c.taskDueDate,
                value: _date,
                enabled: !_busy,
                change: (value) => setState(() => _date = value),
              ),
              if (_error case final error?)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    identityMessage(context, error),
                    style: TextStyle(color: context.color.error),
                  ),
                ),
              FilledButton.icon(
                icon: _busy
                    ? const ActionSpinner()
                    : const Icon(Icons.assignment_ind_outlined),
                label: Text(assignment == null ? c.taskAssign : c.planSave),
                onPressed: _busy || !valid
                    ? null
                    : () async {
                        setState(() {
                          _busy = true;
                          _error = null;
                        });
                        try {
                          final commands = ref.read(
                            taskCommandsProvider(widget.session),
                          );
                          if (assignment == null) {
                            await commands.assignMany(
                              task!,
                              recipients.map((child) => child.id).toList(),
                              dueOn: _date,
                            );
                          } else {
                            await commands.editAssignment(
                              assignment,
                              recipients.single.id,
                              _date,
                            );
                          }
                          if (context.mounted) Navigator.pop(context);
                        } catch (error) {
                          if (mounted) setState(() => _error = error);
                        } finally {
                          if (mounted) setState(() => _busy = false);
                        }
                      },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
