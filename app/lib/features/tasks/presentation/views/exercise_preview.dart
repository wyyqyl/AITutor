import 'dart:typed_data';

import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/core/ui/question_navigator.dart';
import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_audio.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_question_view.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';

class ExercisePreview extends StatefulWidget {
  const ExercisePreview({
    super.key,
    required this.draft,
    required this.saved,
    required this.subject,
    required this.start,
    required this.loadAudio,
  });

  final HouseholdTask draft, saved;
  final String subject;
  final int start;
  final Future<Uint8List> Function(AudioIssue clip) loadAudio;

  @override
  State<ExercisePreview> createState() => _ExercisePreviewState();
}

class _ExercisePreviewState extends State<ExercisePreview> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _responses = <int, String?>{};
  late int _index = widget.start;

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _jump(int position) {
    if (position == _index) return;
    setState(() => _index = position);
    _input.text = _responses[position] ?? '';
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final draft = widget.draft;
    final question = _question(context, draft, _index);
    final total = draft.questions.length;
    final last = _index == total - 1;
    final savedIndex =
        question.format == AnswerFormat.dictation &&
            draft.subject == widget.saved.subject
        ? widget.saved.questions.indexWhere(
            (saved) =>
                saved.format == 'dictation' &&
                saved.answer == draft.questions[_index].answer,
          )
        : -1;
    final savedClips = {
      for (final clip in widget.saved.audioClips)
        if (savedIndex >= 0 && savedIndex == clip.position)
          for (final voice in PracticeVoice.values)
            if (voice.name == clip.voice) voice: clip,
    };

    return Scaffold(
      appBar: AppBar(
        leading: const CloseButton(),
        title: Text(c.exercisePreview),
        shape: Border(bottom: BorderSide(color: context.color.outlineVariant)),
      ),
      body: PracticeViewport(
        scroll: _scroll,
        action: last ? c.exerciseDone : c.practiceNext,
        onAction: last ? () => Navigator.pop(context) : () => _jump(_index + 1),
        body: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            PracticeMetadata(
              subject: widget.subject,
              question: question,
              timed: draft.examMinutes != null,
            ),
            QuestionNavigator(
              position: _index + 1,
              total: total,
              onJump: (position) => _jump(position - 1),
            ),
            PracticeQuestionView(
              question: question,
              controller: _input,
              selection: _responses[_index],
              panelPrompt: practicePromptPanel(context, question),
              audio: question.format != AnswerFormat.dictation
                  ? null
                  : savedClips.isEmpty
                  ? Text(c.progressAudioUnavailable)
                  : PracticeAudio(
                      key: ValueKey(question.id),
                      voices: savedClips.keys.toList(),
                      load: (voice) => widget.loadAudio(savedClips[voice]!),
                    ),
              onChoice: (value) => setState(() => _responses[_index] = value),
              onText: (value) => _responses[_index] = value,
            ),
          ],
        ),
      ),
    );
  }
}

PracticeQuestion _question(
  BuildContext context,
  HouseholdTask exercise,
  int index,
) {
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
      if (passage != null) passage.text,
      prompt.isEmpty ? context.copy.exerciseQuestionText : prompt,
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
