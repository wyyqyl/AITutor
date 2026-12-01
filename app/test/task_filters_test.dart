import 'package:ai_tutor/features/practice_sets/data/models/practice_set_models.dart';
import 'package:ai_tutor/features/tasks/data/models/task_models.dart';
import 'package:ai_tutor/features/tasks/presentation/views/task_filters.dart';
import 'package:ai_tutor/features/tasks/presentation/views/task_library_filters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const practice = HouseholdTask(
    id: 'p',
    title: 'Market maths',
    kind: 'practice',
    subject: 'math',
    questions: [
      PracticeQuestionDraft(
        format: 'numeric_answer',
        prompt: 'Find the total cost',
      ),
    ],
  );
  const dictation = HouseholdTask(
    id: 'd',
    title: 'Weather words',
    kind: 'dictation',
    subject: 'english',
    words: ['rain'],
  );
  test('Library combines subject, title, mode and content filters', () {
    expect(
      const LibraryFilter(
        subject: 'math',
        type: 'practice',
        title: 'MARKET',
        content: 'TOTAL',
      ).matches(practice),
      isTrue,
    );
    expect(const LibraryFilter(type: 'exam').matches(practice), isFalse);
    expect(
      const LibraryFilter(type: 'exam')
          .matches(practice.copyWith(examMinutes: 10)),
      isTrue,
    );
    expect(
      const LibraryFilter(
        content: 'RAIN',
        type: 'dictation',
      ).matches(dictation),
      isTrue,
    );
    expect(const LibraryFilter(subject: 'chinese').matches(dictation), isFalse);
  });
  test(
    'Today uses the exact due date and Pending includes all unfinished tasks',
    () {
      const base = AssignedTask(
        id: 'task',
        taskId: 'p',
        childId: 'child',
        taskVersion: 1,
        title: 'Market maths',
        kind: 'practice',
        subject: 'math',
      );
      final today = familyToday();
      final yesterday = dateValue(
        DateTime.parse(today).subtract(const Duration(days: 1)),
      );
      final tomorrow = dateValue(
        DateTime.parse(today).add(const Duration(days: 1)),
      );
      final tasks = [
        base,
        base.copyWith(id: 'late', dueOn: yesterday),
        base.copyWith(id: 'future', dueOn: tomorrow),
        base.copyWith(
          id: 'done',
          dueOn: today,
          completedAt: DateTime.utc(2026),
        ),
      ];
      expect(filterTasks(tasks, TaskPeriod.today).map((e) => e.id), ['done']);
      expect(filterTasks(tasks, TaskPeriod.pending).map((e) => e.id), [
        'task',
        'late',
        'future',
      ]);
      expect(filterTasks(tasks, TaskPeriod.all), tasks);
    },
  );
}
