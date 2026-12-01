import 'package:freezed_annotation/freezed_annotation.dart';

part 'practice_set_models.freezed.dart';
part 'practice_set_models.g.dart';

const maxExerciseQuestions = 50;

@freezed
abstract class PaperSection with _$PaperSection {
  const factory PaperSection({
    required String title,
    @Default('') String instructions,
  }) = _PaperSection;
  factory PaperSection.fromJson(Map<String, dynamic> json) =>
      _$PaperSectionFromJson(json);
}

@freezed
abstract class ExercisePassage with _$ExercisePassage {
  const factory ExercisePassage({required String id, required String text}) =
      _ExercisePassage;
  factory ExercisePassage.fromJson(Map<String, dynamic> json) =>
      _$ExercisePassageFromJson(json);
}

@freezed
abstract class PracticeCalculation with _$PracticeCalculation {
  const factory PracticeCalculation({
    required String operation,
    required List<int> operands,
  }) = _PracticeCalculation;
  factory PracticeCalculation.fromJson(Map<String, dynamic> json) =>
      _$PracticeCalculationFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class PracticeQuestionDraft with _$PracticeQuestionDraft {
  const factory PracticeQuestionDraft({
    required String format,
    PaperSection? section,
    String? primarySkill,
    String? secondarySkill,
    String? prompt,
    @Default([]) List<String> choices,
    int? correctChoice,
    PracticeCalculation? calculation,
    String? answer,
    @Default([]) List<int> correctChoices,
    @Default([]) List<String> targets,
    @Default([]) List<String> variants,
    @Default([]) List<List<String>> blankAnswers,
    String? hint,
    @Default([]) List<String> moreHints,
    String? explanation,
    @Default([]) List<String> rubric,
    @Default([]) List<int> rubricMarks,
    String? passageId,
    @Default(1) int marks,
    @Default(false) bool partialCredit,
    @Default([]) List<int> partMarks,
    String? sourceQuote,
  }) = _PracticeQuestionDraft;
  factory PracticeQuestionDraft.fromJson(Map<String, dynamic> json) =>
      _$PracticeQuestionDraftFromJson(json);
}
