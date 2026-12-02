import 'dart:convert';

import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:ai_tutor/features/practice_sets/data/models/practice_set_models.dart';

part 'practice_contract.freezed.dart';
part 'practice_contract.g.dart';

enum AnswerFormat {
  number,
  fraction,
  choice,
  quantity,
  text,
  dictation,
  @JsonValue('multiple_choice')
  multipleChoice,
  matching,
  ordering,
  @JsonValue('word_bank')
  wordBank,
  @JsonValue('fill_blanks')
  fillBlanks,
  @JsonValue('graph_plotting')
  graphPlotting,
  drawing,
  handwriting,
  @JsonValue('read_aloud')
  readAloud,
  @JsonValue('spoken_answer')
  spokenAnswer,
  classification,
  @JsonValue('long_answer')
  longAnswer;

  bool get isIndexed => switch (this) {
    multipleChoice ||
    matching ||
    ordering ||
    wordBank ||
    classification => true,
    _ => false,
  };
}

enum PracticeDeck {
  maths,
  chinese,
  dictation,
  english,
  general,
  review,
  assigned,
}

typedef AssignedSet = ({String id, int version});

enum ExamAction { submit, retake, flag, unflag, paper }

enum PracticeVoice { cmn, yue, en, uk }

enum PracticeResponseMode {
  typed('typed'),
  paper('paper'),
  audioSkip('audio_skip');

  const PracticeResponseMode(this.apiValue);
  final String apiValue;
}

enum PracticeOutcome { correct, incorrect, partial, unassessed }

enum AISuggestion { correct, partial, incorrect, uncertain }

typedef ReviewQueueStatus = ({int dueCount, DateTime? nextDueAt});

@Freezed(toStringOverride: false)
abstract class PracticeExercise with _$PracticeExercise {
  const factory PracticeExercise({
    PracticeQuestion? question,
    String? id,
    @Default(false) bool assisted,
    @Default(false) bool submitted,
    @Default(0) int completed,
    @Default(0) int total,
    int? position,
    int? dictationRound,
    ExamProgress? exam,
    PracticeResult? answer,
    String? draftResponse,
    PaperSection? section,
    int? marks,
    @Default('') String instructions,
    @Default([]) List<PracticeExercise> paperQuestions,
  }) = _PracticeExercise;
}

@freezed
abstract class ExamProgress with _$ExamProgress {
  const factory ExamProgress({
    required DateTime deadline,
    required int secondsLeft,
    required bool finished,
    num? marks,
    int? maxMarks,
    @Default(0) int pendingMarks,
    @Default(1) int round,
    @Default([]) List<int> flagged,
    @Default([]) List<int> answered,
  }) = _ExamProgress;
  factory ExamProgress.fromJson(Map<String, dynamic> json) =>
      _$ExamProgressFromJson(json);
}

@freezed
abstract class AnswerChoice with _$AnswerChoice {
  const factory AnswerChoice({
    required String id,
    required String label,
    String? group,
  }) = _AnswerChoice;
  factory AnswerChoice.fromJson(Map<String, dynamic> json) =>
      _$AnswerChoiceFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class PracticeQuestion with _$PracticeQuestion {
  const PracticeQuestion._();
  const factory PracticeQuestion({
    required String id,
    required String prompt,
    @JsonKey(name: 'answer_format') required AnswerFormat format,
    String? unit,
    @Default([]) List<PracticeVoice> voices,
    @Default(true) bool hasHint,
    @Default(true) bool hasSolution,
    @Default(false) bool hasExplanation,
    String? subject,
    @Default('en') String language,
    ExerciseInteraction? interaction,
    String? questionType,
    @Default([]) List<AnswerChoice> choices,
  }) = _PracticeQuestion;
  factory PracticeQuestion.fromJson(Map<String, dynamic> json) =>
      _$PracticeQuestionFromJson(json);

  String get typeCode =>
      questionType ??
      switch (format) {
        AnswerFormat.number ||
        AnswerFormat.fraction ||
        AnswerFormat.quantity => 'numeric_answer',
        AnswerFormat.choice => 'single_choice',
        AnswerFormat.text => 'short_answer',
        AnswerFormat.dictation => 'dictation',
        AnswerFormat.multipleChoice => 'multiple_choice',
        AnswerFormat.ordering => 'ordering',
        AnswerFormat.matching => 'matching',
        AnswerFormat.wordBank => 'word_bank',
        AnswerFormat.fillBlanks => 'fill_blank',
        AnswerFormat.graphPlotting => 'graph_plotting',
        AnswerFormat.drawing => 'drawing',
        AnswerFormat.handwriting => 'handwriting',
        AnswerFormat.readAloud => 'read_aloud',
        AnswerFormat.spokenAnswer => 'spoken_answer',
        AnswerFormat.classification => 'classification',
        AnswerFormat.longAnswer => 'long_answer',
      };

  int get answerSlots => switch (format) {
    AnswerFormat.wordBank =>
      '____'.allMatches(prompt.split('\n\n').last).length,
    AnswerFormat.fillBlanks => switch (interaction) {
      final content? when content.table.isNotEmpty =>
        content.table
            .expand((row) => row)
            .where((cell) => cell == '____')
            .length,
      final content? when content.steps.isNotEmpty => content.steps.length,
      _ => '____'.allMatches(prompt.split('\n\n').last).length,
    },
    AnswerFormat.matching ||
    AnswerFormat.classification ||
    AnswerFormat.ordering =>
      choices.where((choice) => choice.group == null).length,
    _ => 0,
  };

  bool completeAnswer(String answer) {
    if (answer.isEmpty) return false;
    if (format == AnswerFormat.fillBlanks) {
      final values = blankValues(answer);
      return values.length == answerSlots &&
          values.every((value) => value.trim().isNotEmpty);
    }
    if (!format.isIndexed || format == AnswerFormat.multipleChoice) return true;
    final values = answer.split(',');
    return values.length == answerSlots &&
        values.every((value) => value.isNotEmpty);
  }
}

List<String> blankValues(String? value) {
  if (value == null || value.isEmpty) return const [];
  try {
    final result = jsonDecode(value);
    if (result is List && result.every((value) => value is String)) {
      return List<String>.from(result);
    }
  } on FormatException {
    return const [];
  }
  return const [];
}

@freezed
abstract class RubricFeedback with _$RubricFeedback {
  const factory RubricFeedback({
    required String criterion,
    required int marks,
    required int maximum,
    required String feedback,
  }) = _RubricFeedback;
  factory RubricFeedback.fromJson(Map<String, dynamic> json) =>
      _$RubricFeedbackFromJson(json);
}

@freezed
abstract class PracticeResult with _$PracticeResult {
  const PracticeResult._();
  const factory PracticeResult({
    required PracticeOutcome outcome,
    required String responseMode,
    required String attemptKind,
    String? response,
    AISuggestion? aiSuggestion,
    List<RubricFeedback>? aiCriteria,
    num? earnedMarks,
    String? recognitionText,
    double? recognitionConfidence,
    ChoiceFeedback? feedback,
  }) = _PracticeResult;
  factory PracticeResult.fromJson(Map<String, dynamic> json) =>
      _$PracticeResultFromJson(json);

  bool get skippedAudio => responseMode == 'audio_skip';
  bool get assisted => attemptKind == 'assisted';
}

@Freezed(toStringOverride: false)
abstract class ChoiceFeedback with _$ChoiceFeedback {
  const factory ChoiceFeedback({
    required String correctResponse,
    String? explanation,
  }) = _ChoiceFeedback;
  factory ChoiceFeedback.fromJson(Map<String, dynamic> json) =>
      _$ChoiceFeedbackFromJson(json);
}
