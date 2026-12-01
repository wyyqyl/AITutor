import 'package:ai_tutor/core/service_providers.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'dart:typed_data';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';
import 'package:ai_tutor/features/learning/data/services/learning_api.dart';

import '../models/learning_dto.dart';

part 'learning_repository.g.dart';

abstract interface class LearningRepository {
  Future<PracticeExercise> openAssigned(
    String child,
    AssignedSet assignment, {
    int? position,
  });
  Future<PracticeExercise> updateExam(
    String child,
    AssignedSet assignment,
    ExamAction action,
    int round, {
    int? position,
  });
  Future<PracticeExercise> openPractice(
    String child,
    PracticeDeck deck,
    String language, {
    int? position,
  });
  Future<List<PracticeExercise>> openReviews(String child, String language);
  Future<List<PracticeResult>> submitReviews(
    String child,
    List<ReviewAnswer> answers,
  );
  Future<void> startDictationRound(String child, int round);
  Future<void> saveAnswerDraft(String child, String exercise, String answer);
  Future<PracticeResult> submitPractice(
    String child,
    String exercise,
    String answer, {
    PracticeResponseMode mode = PracticeResponseMode.typed,
  });
  Future<Uint8List> practiceAudio(
    String child,
    String exercise,
    PracticeVoice voice,
  );
  Future<Uint8List> evidenceAudio(
    String child,
    String attempt,
    PracticeVoice voice,
  );
  Future<HintDto> practiceHint(
    String child,
    String exercise,
    String language,
    int level,
  );
  Future<List<String>> practiceSolution(
    String child,
    String exercise,
    String language,
  );
}

@Riverpod(keepAlive: true)
Future<LearningRepository> learningRepository(Ref ref) async {
  final transport = await ref.watch(apiTransportProvider.future);
  return ApiLearningRepository(transport, LearningApi(transport.dio));
}

class ApiLearningRepository implements LearningRepository {
  ApiLearningRepository(this._transport, this._learning);

  final ApiTransport _transport;
  final LearningApi _learning;

  @override
  Future<PracticeExercise> openAssigned(
    String child,
    AssignedSet assignment, {
    int? position,
  }) async {
    final response = await _transport.read(
      () => _learning.assigned(
        child,
        assignment.id,
        PracticeVersion(version: assignment.version, position: position),
      ),
    );
    return _assignedExercise(response);
  }

  @override
  Future<PracticeExercise> updateExam(
    String child,
    AssignedSet assignment,
    ExamAction action,
    int round, {
    int? position,
  }) async {
    final response = await _transport.read(
      () => _learning.exam(
        child,
        assignment.id,
        ExamCommand(
          version: assignment.version,
          round: round,
          action: action,
          position: position,
        ),
      ),
    );
    return _assignedExercise(response);
  }

  PracticeExercise _assignedExercise(AssignedPracticeDto response) =>
      _exercise(
        response.item,
        response.exercise,
        response.completed,
        response.total,
        null,
        exam: response.exam,
        position: response.position,
      ).copyWith(
        section: response.section,
        marks: response.marks,
        instructions: response.instructions,
        paperQuestions: [
          for (final page in response.paperQuestions)
            _exercise(
              page.item,
              page.exercise,
              0,
              0,
              null,
              position: page.position,
            ).copyWith(section: page.section, marks: page.marks),
        ],
      );

  @override
  Future<PracticeExercise> openPractice(
    String child,
    PracticeDeck deck,
    String language, {
    int? position,
  }) async {
    if (deck == PracticeDeck.review) {
      final review = await _transport.write(
        'review:$child:$language',
        (key) => _learning.dueReview(child, language, key),
      );
      return _exercise(review.item, review.exercise, 0, 0, null);
    }
    final practice = await _transport.read(
      () => deck == PracticeDeck.maths
          ? _learning.math(child, language, position)
          : _learning.subject(child, deck.name, language, position),
    );
    final item = practice.item;
    ExerciseDto? exercise;
    if (item != null) {
      final body = OpenExercise(
        itemVersionId: item.id,
        dictationRound: practice.dictationRound,
      );
      exercise = await _transport.write(
        'exercise:$child',
        (key) => _learning.open(child, key, body),
        body: body,
      );
    }
    return _exercise(
      item,
      exercise,
      practice.completed,
      practice.total,
      practice.dictationRound,
      position: practice.position,
    );
  }

  PracticeExercise _exercise(
    PracticeQuestion? item,
    ExerciseDto? exercise,
    int completed,
    int total,
    int? round, {
    ExamProgress? exam,
    int? position,
  }) {
    return PracticeExercise(
      question: item,
      id: exercise?.id,
      assisted: exercise?.assisted ?? false,
      submitted: exercise?.submitted ?? false,
      answer: exercise?.answer,
      draftResponse: exercise?.draftResponse,
      completed: completed,
      total: total,
      dictationRound: round,
      exam: exam,
      position: position,
    );
  }

  @override
  Future<void> saveAnswerDraft(String child, String exercise, String answer) =>
      _transport.read(
        () =>
            _learning.saveDraft(child, exercise, AnswerDraft(response: answer)),
      );

  @override
  Future<List<PracticeExercise>> openReviews(
    String child,
    String language,
  ) async {
    final cards = await _transport.read(
      () => _learning.openReviews(child, language),
    );
    return [
      for (final card in cards)
        _exercise(card.item, card.exercise, 0, cards.length, null),
    ];
  }

  @override
  Future<List<PracticeResult>> submitReviews(
    String child,
    List<ReviewAnswer> answers,
  ) => _transport.write(
    'review-answers:$child',
    (key) => _learning.submitReviews(child, key, answers),
    body: [for (final answer in answers) answer.toJson()],
  );

  @override
  Future<void> startDictationRound(String child, int round) =>
      _transport.read(() => _learning.dictationRound(child, round));

  @override
  Future<PracticeResult> submitPractice(
    String child,
    String exercise,
    String answer, {
    PracticeResponseMode mode = PracticeResponseMode.typed,
  }) {
    final body = SubmitAnswer(response: answer, responseMode: mode.apiValue);
    return _transport.write(
      'answer:$child:$exercise',
      (key) => _learning.submit(child, exercise, key, body),
      body: body,
    );
  }

  @override
  Future<Uint8List> practiceAudio(
    String child,
    String exercise,
    PracticeVoice voice,
  ) => _transport.read(() => _learning.audio(child, exercise, voice.name));

  @override
  Future<Uint8List> evidenceAudio(
    String child,
    String attempt,
    PracticeVoice voice,
  ) => _transport.read(
    () => _learning.evidenceAudio(child, attempt, voice.name),
  );

  @override
  Future<HintDto> practiceHint(
    String child,
    String exercise,
    String language,
    int level,
  ) => _transport.write(
    'hint:$child:$exercise:$language:$level',
    (key) => _learning.hint(child, exercise, language, level, key),
  );

  @override
  Future<List<String>> practiceSolution(
    String child,
    String exercise,
    String language,
  ) async => (await _transport.read(
    () => _learning.solution(child, exercise, language),
  )).steps;
}
