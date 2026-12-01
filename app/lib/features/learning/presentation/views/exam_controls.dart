import 'package:ai_tutor/core/ui/design.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/practice_contract.dart';

Future<bool> confirmExamAction(
  BuildContext context,
  PracticeExercise paper,
  ExamAction action,
) async {
  final copy = context.copy;
  final retake = action == ExamAction.retake;
  final label = retake ? copy.timedPaperRetake : copy.timedPaperSubmit;
  final answered = paper.exam!.answered.toSet();
  final unanswered = [
    for (var i = 1; i <= paper.total; i++)
      if (!answered.contains(i)) i,
  ];
  return await showConfirmationDialog(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: Text(label),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Text(
                retake ? copy.timedPaperRetakeConfirm : copy.timedPaperConfirm,
              ),
              if (!retake && unanswered.isNotEmpty)
                Text(copy.timedPaperUnanswered(unanswered.join(', '))),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(label),
            ),
          ],
        ),
      ) ==
      true;
}

Future<int?> pickExamQuestion(BuildContext context, PracticeExercise paper) {
  final exam = paper.exam!;
  final copy = context.copy;
  return showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Text(copy.timedPaperNavigator, style: sheet.type.titleMedium),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var number = 1; number <= paper.total; number++)
                  Tooltip(
                    message: copy.timedPaperQuestionStatus(
                      copy.practiceSetQuestion(number),
                      [
                        exam.answered.contains(number)
                            ? copy.timedPaperAnswered
                            : copy.exerciseUnanswered,
                        if (exam.flagged.contains(number))
                          copy.timedPaperFlagged,
                      ].join(', '),
                    ),
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.pop(sheet, number),
                      icon: Icon(
                        exam.flagged.contains(number)
                            ? Icons.flag
                            : exam.answered.contains(number)
                            ? Icons.check
                            : Icons.circle_outlined,
                      ),
                      label: Text('$number'),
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
