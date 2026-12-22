import 'dart:io';

import 'package:ai_tutor/features/practice_sets/data/models/practice_set_models.dart';
import 'package:ai_tutor/features/tasks/data/models/task_models.dart';
import 'package:ai_tutor/features/tasks/data/services/exercise_paper_pdf.dart';
import 'package:ai_tutor/features/tasks/presentation/view_models/passage_draft.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Families use observed spellings and keep possible names out', () {
    expect(
      passageFamilies(
        vocabulary(
          'Mia tried to try. We carry, carried and are carrying. Run ran running. I painted a boat.',
        ),
      ),
      [
        ['tried', 'try'],
        ['carry', 'carried', 'carrying'],
        ['ran', 'running'],
      ],
    );
    expect(GrammarGroup.doVerb.forms, contains("didn't"));
  });
  test('Phrase practice needs readings that can join into a sentence', () {
    expect(hasPhraseBreaks('Mia painted| a boat.'), isTrue);
    expect(hasPhraseBreaks('“Really?”| Yes!'), isFalse);
    expect(hasPhraseBreaks('Mia painted\nA boat'), isFalse);
    expect(hasPhraseBreaks('${'a' * 158}| b'), isTrue);
    expect(hasPhraseBreaks('${'a' * 159}| b'), isFalse);
  });

  test('Passage word groups keep contractions and omit possible names', () {
    final groups = passagePatterns(
      vocabulary("Mia painted in the rain. She didn't stop. Ed waited."),
    );
    expect(groups['ai'], ['painted', 'rain', 'waited']);
    expect(groups['-ed'], ['painted', 'waited']);
    expect(groups["'"], ["didn't"]);
  });
  testWidgets(
    'Passage papers keep every reading and hide all text from the child',
    (tester) async {
      final text =
          "We can't wait. We can't wait.\n\n${'The waves rolled on and on, ' * 8}then stopped.";
      final task = passageDraft('Private script', text);
      expect(markedScript(task).replaceAll('|', ''), text);
      expect(task.words.every((word) => word.length <= 160), isTrue);
      expect(task.words.length, greaterThan(3));
      final key = exercisePaperBlocks(task, answerKey: true);
      expect(key.skip(1).map((row) => row.single.text), task.words);
      final sheet = exercisePaperBlocks(
        task,
        answerKey: false,
      ).expand((group) => group);
      expect(
        sheet.where((b) => b.style == PaperStyle.writing).length,
        task.words.length,
      );
      expect(sheet.map((b) => b.text).join(), 'English dictation');
      await tester.runAsync(() async {
        for (final answers in [false, true]) {
          final bytes = await exportExercisePdf(task, answerKey: answers);
          expect(String.fromCharCodes(bytes.take(4)), '%PDF');
        }
      });
    },
  );

  testWidgets('printable paper and compact numbered answers stay separate', (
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
        PracticeQuestionDraft(
          format: 'table_completion',
          prompt: 'Complete the table.',
          interaction: ExerciseInteraction(
            table: [
              ['Length (cm)', 'Width (cm)'],
              ['____', '4'],
              ['8', '____'],
            ],
          ),
          blankAnswers: [
            ['5', 'five'],
            ['2'],
          ],
        ),
        PracticeQuestionDraft(
          format: 'single_choice',
          prompt: 'Which material absorbs water most readily?',
          choices: ['Glass', 'A dry cotton cloth', 'Aluminium foil'],
          correctChoice: 1,
          explanation: 'This explanation belongs in the app.',
        ),
      ],
    );
    String text(bool answerKey) => exercisePaperBlocks(
      task,
      answerKey: answerKey,
    ).expand((group) => group).map((block) => block.text).join('\n');
    expect(text(false), contains('Writing'));
    expect(text(false), contains('7 marks'));
    expect(text(false), contains('B. A dry cotton cloth'));
    expect(text(false), isNot(contains('waterfall')));
    expect(text(false), isNot(contains('(3, 6)')));
    final keyRows = exercisePaperBlocks(
      task,
      answerKey: true,
    ).map((group) => (group.single.number, group.single.text));
    expect(keyRows, [
      (1, 'waterfall'),
      (2, 'I like the park because I can play there.'),
      (3, '(3, 6)'),
      (4, '1) 5 / five\n2) 2'),
      (5, 'B. A dry cotton cloth'),
    ]);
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
