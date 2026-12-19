import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/core/ui/date_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';

String familyToday() => DateTime.now()
    .toUtc()
    .add(const Duration(hours: 8))
    .toIso8601String()
    .substring(0, 10);
String dateValue(DateTime value) =>
    '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

String assignmentDetails(BuildContext context, AssignedTask task) {
  final c = context.copy;
  return [
    subjectLabel(context, task.subject),
    if (task.examMinutes case final minutes?)
      c.timedPaperMinutes(minutes)
    else
      task.kind == 'dictation' ? c.dictation : c.practice,
    if (task.dueOn case final date?)
      date == familyToday()
          ? c.taskDueToday
          : c.taskDueOn(
              MaterialLocalizations.of(context)
                  .formatShortDate(DateTime.parse(date)),
            ),
  ].join(' · ');
}

enum TaskPeriod { all, today, pending }

List<AssignedTask> filterTasks(List<AssignedTask> tasks, TaskPeriod period) {
  final today = familyToday();
  return tasks
      .where(
        (task) => switch (period) {
          TaskPeriod.all => true,
          TaskPeriod.today => task.dueOn == today,
          TaskPeriod.pending => task.completedAt == null,
        },
      )
      .toList();
}

class TaskFilterChips extends StatelessWidget {
  const TaskFilterChips({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final TaskPeriod value;
  final ValueChanged<TaskPeriod> onChanged;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 4,
    children: [
      for (final (period, label) in [
        (TaskPeriod.all, context.copy.reportAll),
        (TaskPeriod.today, context.copy.today),
        (TaskPeriod.pending, context.copy.tasksPending),
      ])
        ChoiceChip(
          label: Text(label),
          showCheckmark: false,
          selected: period == value,
          onSelected: (_) => onChanged(period),
        ),
    ],
  );
}

class TaskDateButton extends StatelessWidget {
  const TaskDateButton({
    super.key,
    required this.label,
    required this.value,
    required this.change,
    this.enabled = true,
  });
  final String label;
  final String? value;
  final ValueChanged<String?> change;
  final bool enabled;
  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(label, style: context.type.titleSmall),
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          TextButton.icon(
            icon: const Icon(Icons.event_outlined),
            label: Text(
              value == null
                  ? context.copy.taskSetDate
                  : MaterialLocalizations.of(context)
                        .formatShortDate(DateTime.parse(value!)),
            ),
            onPressed: !enabled
                ? null
                : () async {
                    final date = await showDateSheet(
                      context: context,
                      initialDate: DateTime.parse(value ?? familyToday()),
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (date != null) change(dateValue(date));
                  },
          ),
          if (value != null)
            IconButton(
              tooltip: context.copy.taskClearDate,
              icon: const Icon(Icons.close),
              onPressed: enabled ? () => change(null) : null,
            ),
        ],
      ),
    ],
  );
}
