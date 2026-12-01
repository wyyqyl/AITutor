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
            Text(
              assignment?.title ?? widget.task!.title,
              style: context.type.titleLarge,
            ),
            ref
                .watch(provider)
                .when(
                  loading: () => const LoadingSkeleton.rows(rows: 2),
                  error: (error, _) => IdentityLoadError(
                    error: error,
                    retry: () => ref.invalidate(provider),
                  ),
                  data: (children) => Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final child in children.where(
                        (child) =>
                            child.enabled || child.id == assignment?.childId,
                      ))
                        FilterChip(
                          label: Text(child.alias),
                          selected: _selected.contains(child.id),
                          onSelected: _busy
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
                      if (assignment == null &&
                          children.every((child) => !child.enabled))
                        Text(c.identityNoProfiles),
                    ],
                  ),
                ),
            TaskDateButton(
              label: c.taskDueDate,
              value: _date,
              enabled: !_busy,
              change: (value) => setState(() => _date = value),
            ),
            if (_error case final error?) Text(identityMessage(context, error)),
            FilledButton.icon(
              icon: _busy
                  ? const ActionSpinner()
                  : const Icon(Icons.assignment_ind_outlined),
              label: Text(assignment == null ? c.taskAssign : c.planSave),
              onPressed: _busy || _selected.isEmpty
                  ? null
                  : () async {
                      setState(() => _busy = true);
                      try {
                        final commands = ref.read(
                          taskCommandsProvider(widget.session),
                        );
                        if (assignment == null) {
                          await commands.assignMany(
                            widget.task!,
                            _selected.toList(),
                            dueOn: _date,
                          );
                        } else {
                          await commands.editAssignment(
                            assignment,
                            _selected.single,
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
        ),
      ),
    );
  }
}
