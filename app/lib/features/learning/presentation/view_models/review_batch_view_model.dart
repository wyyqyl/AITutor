import 'dart:typed_data';

import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/features/learning/data/models/learning_dto.dart';
import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';
import 'package:ai_tutor/features/learning/data/repositories/learning_repository.dart';
import 'package:ai_tutor/features/progress/presentation/view_models/progress_view_models.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'practice_view_model.dart';

part 'review_batch_view_model.g.dart';

typedef ReviewBatch = ({
  List<PracticeExercise> cards,
  List<PracticeResult>? results,
  bool submitting,
  Object? error,
});

@riverpod
class ReviewBatchViewModel extends _$ReviewBatchViewModel {
  @override
  Future<ReviewBatch> build(
    IdentitySession session,
    String child,
    String language,
  ) async {
    final cards = await session.request(
      ref.watch(learningRepositoryProvider.future),
      (repo) => repo.openReviews(child, language),
    );
    return (cards: cards, results: null, submitting: false, error: null);
  }

  void reload() => ref.invalidateSelf();

  Future<Uint8List> audio(String exercise, PracticeVoice voice) =>
      session.request(
        ref.read(learningRepositoryProvider.future),
        (repo) => repo.practiceAudio(child, exercise, voice),
      );

  Future<void> submit(List<ReviewAnswer> answers) async {
    final batch = state.value;
    if (batch == null || batch.submitting || batch.results != null) return;
    state = AsyncData((
      cards: batch.cards,
      results: null,
      submitting: true,
      error: null,
    ));
    try {
      final results = await session.request(
        ref.read(learningRepositoryProvider.future),
        (repo) => repo.submitReviews(child, answers),
      );
      if (!ref.mounted) return;
      state = AsyncData((
        cards: batch.cards,
        results: [
          for (final (index, result) in results.indexed)
            result.copyWith(response: answers[index].response),
        ],
        submitting: false,
        error: null,
      ));
      ref.invalidate(reviewQueueProvider(session, child));
      ref.invalidate(progressActivityProvider);
    } catch (error) {
      if (ref.mounted) {
        state = AsyncData((
          cards: batch.cards,
          results: null,
          submitting: false,
          error: error,
        ));
      }
    }
  }
}
