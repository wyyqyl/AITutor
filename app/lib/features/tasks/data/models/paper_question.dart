import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';

import 'task_models.dart';

PracticeQuestion previewQuestion(
  HouseholdTask exercise,
  int index, {
  String placeholder = '',
  bool includePassage = true,
}) {
  final item = exercise.questions[index];
  final calculation = item.calculation;
  final code = item.format;
  final format = switch (code) {
    'single_choice' || 'true_false' => AnswerFormat.choice,
    'numeric_answer' =>
      calculation?.operation == 'add_fractions'
          ? AnswerFormat.fraction
          : AnswerFormat.number,
    'dictation' => AnswerFormat.dictation,
    'multiple_choice' => AnswerFormat.multipleChoice,
    'matching' => AnswerFormat.matching,
    'ordering' => AnswerFormat.ordering,
    'word_bank' => AnswerFormat.wordBank,
    'fill_blank' when item.blankAnswers.isNotEmpty => AnswerFormat.fillBlanks,
    'classification' => AnswerFormat.classification,
    'long_answer' => AnswerFormat.longAnswer,
    _ => AnswerFormat.text,
  };
  final args = calculation?.operands;
  final operator = switch (calculation?.operation) {
    'subtract' => '−',
    'multiply' => '×',
    'divide' => '÷',
    _ => '+',
  };
  final passage = exercise.passages
      .where((passage) => passage.id == item.passageId)
      .firstOrNull;
  final prompt = format == AnswerFormat.dictation
      ? exercise.language.startsWith('zh')
            ? '聆聽並默寫。'
            : 'Listen and write.'
      : format == AnswerFormat.fraction && args != null && args.length >= 4
      ? '${args[0]}/${args[1]} + ${args[2]}/${args[3]} = ?'
      : args != null && args.length >= 2
      ? '${args[0]} $operator ${args[1]} = ?'
      : item.prompt?.trim() ?? '';
  return PracticeQuestion(
    id: 'preview-$index',
    prompt: [
      if (includePassage && passage != null) passage.text,
      prompt.isEmpty ? placeholder : prompt,
    ].join('\n\n'),
    format: format,
    questionType: code,
    choices: [
      for (final (index, value) in item.choices.indexed)
        AnswerChoice(id: '$index', label: value),
      for (final (index, value) in item.targets.indexed)
        AnswerChoice(id: 't$index', label: value, group: 'target'),
    ],
  );
}
