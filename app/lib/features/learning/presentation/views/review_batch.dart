import 'package:ai_tutor/core/navigation/workspace_actions.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/learning_dto.dart';
import '../../data/models/practice_contract.dart';
import '../view_models/review_batch_view_model.dart';
import 'practice_answers.dart';
import 'practice_audio.dart';
import 'practice_question_view.dart';

class ReviewBatchView extends ConsumerWidget {
  const ReviewBatchView({
    super.key,
    required this.session,
    required this.child,
    required this.active,
  });
  final IdentitySession session;
  final String child;
  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final language = Localizations.localeOf(context).languageCode == 'zh'
        ? 'zh-HK'
        : 'en';
    final provider = reviewBatchViewModelProvider(session, child, language);
    final model = ref.read(provider.notifier);
    return ref
        .watch(provider)
        .when(
          loading: () => const LoadingSkeleton.question(),
          error: (error, _) =>
              IdentityLoadError(error: error, retry: model.reload),
          data: (batch) => batch.cards.isEmpty
              ? Panel(child: Text(context.copy.reviewEmpty))
              : _ReviewQuestions(
                  key: ObjectKey(batch.cards),
                  batch: batch,
                  model: model,
                  active: active,
                ),
        );
  }
}

class _ReviewQuestions extends StatefulWidget {
  const _ReviewQuestions({
    super.key,
    required this.batch,
    required this.model,
    required this.active,
  });
  final ReviewBatch batch;
  final ReviewBatchViewModel model;
  final bool active;

  @override
  State<_ReviewQuestions> createState() => _ReviewQuestionsState();
}

class _ReviewQuestionsState extends State<_ReviewQuestions> {
  late final _controllers = [
    for (final (index, _) in widget.batch.cards.indexed)
      TextEditingController(text: widget.batch.results?[index].response),
  ];
  final _answers = <int, String>{};
  final _skipped = <int>{};

  String _answer(int index, PracticeQuestion question) =>
      _answers[index]?.trim() ??
      (question.format == AnswerFormat.ordering
          ? question.choices
                .where((choice) => choice.group == null)
                .map((choice) => choice.id)
                .join(',')
          : '');

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final batch = widget.batch;
    final editable = !batch.submitting && batch.results == null;
    final ready =
        editable &&
        batch.cards.indexed.every(
          (row) =>
              _skipped.contains(row.$1) ||
              row.$2.question!.completeAnswer(
                _answer(row.$1, row.$2.question!),
              ),
        );
    final showSubmit = widget.active && batch.results == null;
    return WorkspaceActions(
      floatingAction: showSubmit
          ? FloatingActionButton.extended(
              heroTag: null,
              backgroundColor: ready || batch.submitting
                  ? null
                  : context.color.surfaceContainerHigh,
              foregroundColor: ready || batch.submitting
                  ? null
                  : context.color.onSurfaceVariant,
              onPressed: ready
                  ? () => widget.model.submit([
                      for (final (index, card) in batch.cards.indexed)
                        ReviewAnswer(
                          exerciseId: card.id!,
                          response: _skipped.contains(index)
                              ? 'audio_unavailable'
                              : _answer(index, card.question!),
                          responseMode: _skipped.contains(index)
                              ? 'audio_skip'
                              : 'typed',
                        ),
                    ])
                  : null,
              icon: batch.submitting
                  ? const ActionSpinner()
                  : const Icon(Icons.check),
              label: Text(c.exerciseSubmit),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          for (final (index, card) in batch.cards.indexed)
            _card(context, index, card, editable),
          if (batch.error case final error?)
            IdentityLoadError(error: error, retry: widget.model.reload),
          if (showSubmit) const SizedBox(height: 44),
        ],
      ),
    );
  }

  Widget _card(
    BuildContext context,
    int index,
    PracticeExercise card,
    bool editable,
  ) {
    final c = context.copy;
    final question = card.question!;
    final result = widget.batch.results?[index];
    final selection = result?.response ?? _answer(index, question);
    final skipped = _skipped.contains(index) || result?.skippedAudio == true;
    return Panel(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          PracticeMetadata(
            subject: question.subject == null
                ? null
                : subjectLabel(context, question.subject!),
            question: question,
            number: index + 1,
          ),
          PracticeQuestionView(
            question: question,
            controller: _controllers[index],
            selection: selection.isEmpty ? null : selection,
            submitted: result != null,
            result: result,
            audio: question.voices.isEmpty
                ? null
                : PracticeAudio(
                    voices: question.voices,
                    load: (voice) => widget.model.audio(card.id!, voice),
                  ),
            responseStatus: skipped ? const SizedBox.shrink() : null,
            onChoice: editable
                ? (answer) => setState(() => _answers[index] = answer ?? '')
                : null,
            onText: editable
                ? (answer) => setState(() => _answers[index] = answer)
                : null,
          ),
          if (editable && question.voices.isNotEmpty)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilterChip(
                label: Text(c.practiceSkipQuestion),
                selected: skipped,
                onSelected: (skip) => setState(() {
                  if (skip) {
                    _skipped.add(index);
                  } else {
                    _skipped.remove(index);
                  }
                }),
              ),
            ),
          if (result != null)
            PracticeFeedback(
              result: result,
              question: question,
              selection: selection,
            ),
        ],
      ),
    );
  }
}
