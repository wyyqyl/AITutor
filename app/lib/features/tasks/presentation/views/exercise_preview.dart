import 'dart:typed_data';

import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/core/ui/question_navigator.dart';
import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_audio.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_question_view.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/paper_question.dart';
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
    final question = previewQuestion(
      draft,
      _index,
      placeholder: c.exerciseQuestionText,
    );
    final total = draft.questions.length;
    final last = _index == total - 1;
    final usesAudio = {'dictation', 'listening'}.contains(question.typeCode);
    final savedIndex = usesAudio && draft.subject == widget.saved.subject
        ? widget.saved.questions.indexWhere(
            (saved) =>
                saved.format == question.typeCode &&
                (saved.audioScript ?? saved.answer) == draft.spokenWord(_index),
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
            if (_index == 0 && draft.instructions.isNotEmpty)
              Text(draft.instructions),
            if (draft.questions[_index].section case final section?) ...[
              Text(section.title, style: context.type.titleMedium),
              if (section.instructions.isNotEmpty) Text(section.instructions),
            ],
            PracticeQuestionView(
              question: question,
              controller: _input,
              selection: _responses[_index],
              panelPrompt: practicePromptPanel(context, question),
              audio: !usesAudio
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
