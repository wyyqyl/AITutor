import 'dart:io';

import 'package:ai_tutor/features/practice_sets/data/models/practice_set_models.dart';
import 'package:ai_tutor/features/tasks/data/models/task_models.dart';
import 'package:ai_tutor/features/tasks/data/services/exercise_paper_pdf.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('printable paper keeps the dictation key in the marking guide', (
    tester,
  ) async {
    const task = HouseholdTask(
      kind: 'practice',
      subject: 'english',
      title: 'P4 English',
      instructions: 'Write neatly.',
      examMinutes: 15,
      questions: [
        PracticeQuestionDraft(format: 'dictation', answer: 'waterfall'),
        PracticeQuestionDraft(
          format: 'long_answer',
          section: PaperSection(
            title: 'Writing',
            instructions: 'Use complete sentences.',
          ),
          prompt: 'Describe a place you like.',
          answer: 'I like the park because I can play there.',
          rubric: ['Names a place.', 'Gives a reason.'],
          marks: 3,
        ),
        PracticeQuestionDraft(
          format: 'graph_plotting',
          prompt: 'Plot the point where x is 3 and y is twice x.',
          interaction: ExerciseInteraction(grid: [8, 8]),
          plotPoints: [
            [3, 6],
          ],
        ),
      ],
    );
    String text(bool answerKey) => exercisePaperBlocks(
      task,
      answerKey: answerKey,
    ).expand((group) => group).map((block) => block.text).join('\n');
    expect(text(false), contains('Writing'));
    expect(text(false), contains('5 marks'));
    expect(text(false), isNot(contains('waterfall')));
    expect(text(false), isNot(contains('(3, 6)')));
    expect(text(true), contains('waterfall'));
    expect(text(true), contains('Gives a reason.'));
    expect(text(true), contains('(3, 6)'));
    await tester.runAsync(() async {
      if (Platform.environment['AITUTOR_TEST_PDF_FONT'] case final path?) {
        final font = FontLoader('sans-serif');
        font.addFont(File(path).readAsBytes().then(ByteData.sublistView));
        await font.load();
      }
      final paper = await exportExercisePdf(task, answerKey: false);
      final key = await exportExercisePdf(task, answerKey: true);
      for (final bytes in [paper, key]) {
        expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      }
      if (Platform.environment['AITUTOR_TEST_PDF_DIR'] case final directory?) {
        await File('$directory/question-paper.pdf').writeAsBytes(paper);
        await File('$directory/answer-key.pdf').writeAsBytes(key);
      }
    });
  });
}
