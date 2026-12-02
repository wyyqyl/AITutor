import 'package:ai_tutor/core/ui/design.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/practice_contract.dart';
import 'practice_audio.dart';
import 'practice_answers.dart';
import 'practice_question_view.dart';

import 'dart:typed_data';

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

class ExamPaperQuestion extends HookWidget {
  const ExamPaperQuestion({
    super.key,
    required this.exercise,
    required this.editable,
    required this.save,
    required this.audio,
    required this.revealed,
  });

  final PracticeExercise exercise;
  final bool editable;
  final bool revealed;
  final void Function(String id, String answer) save;
  final Future<Uint8List> Function(String id, PracticeVoice voice) audio;

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final id = exercise.id;
    final question = exercise.question!;
    final writable = editable && id != null && !exercise.submitted;
    final response = exercise.answer?.response ?? exercise.draftResponse;
    final controller = useTextEditingController(text: response);
    final selection = useState(response);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        if (exercise.section case final section?) ...[
          Text(section.title, style: context.type.titleLarge),
          if (section.instructions.isNotEmpty) Text(section.instructions),
        ],
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              PracticeMetadata(
                subject: null,
                number: exercise.position,
                question: question,
                trailing: exercise.marks == null
                    ? null
                    : Text(c.exerciseQuestionMarks(exercise.marks!)),
              ),
              PracticeQuestionView(
                question: question,
                controller: controller,
                selection: selection.value,
                submitted: exercise.submitted,
                result: editable ? null : exercise.answer,
                audio: writable && question.voices.isNotEmpty
                    ? PracticeAudio(
                        voices: question.voices,
                        load: (voice) => audio(id, voice),
                      )
                    : null,
                onText: writable ? (answer) => save(id, answer) : null,
                onChoice: writable
                    ? (answer) {
                        selection.value = answer;
                        save(id, answer ?? '');
                      }
                    : null,
              ),
              if (revealed)
                if (exercise.answer case final result?)
                  PracticeFeedback(
                    result: result,
                    question: question,
                    selection: result.response,
                    maxMarks: exercise.marks,
                  )
                else
                  Text(c.exerciseUnanswered),
            ],
          ),
        ),
      ],
    );
  }
}
