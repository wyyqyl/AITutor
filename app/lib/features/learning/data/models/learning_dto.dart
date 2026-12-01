import 'package:freezed_annotation/freezed_annotation.dart';

import 'practice_contract.dart';
part 'learning_dto.freezed.dart';
part 'learning_dto.g.dart';

@Freezed(toStringOverride: false)
abstract class ReviewPracticeDto with _$ReviewPracticeDto {
  const factory ReviewPracticeDto({
    PracticeQuestion? item,
    ExerciseDto? exercise,
  }) = _ReviewPracticeDto;
  factory ReviewPracticeDto.fromJson(Map<String, dynamic> json) =>
      _$ReviewPracticeDtoFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class PracticeDeckDto with _$PracticeDeckDto {
  const factory PracticeDeckDto({
    PracticeQuestion? item,
    required int completed,
    required int total,
    int? position,
    int? dictationRound,
  }) = _PracticeDeckDto;
  factory PracticeDeckDto.fromJson(Map<String, dynamic> json) =>
      _$PracticeDeckDtoFromJson(json);
}

@freezed
abstract class ExerciseDto with _$ExerciseDto {
  const factory ExerciseDto({
    required String id,
    required bool assisted,
    required bool submitted,
    PracticeResult? answer,
    String? draftResponse,
  }) = _ExerciseDto;
  factory ExerciseDto.fromJson(Map<String, dynamic> json) =>
      _$ExerciseDtoFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class AssignedPracticeDto with _$AssignedPracticeDto {
  const factory AssignedPracticeDto({
    PracticeQuestion? item,
    ExerciseDto? exercise,
    required int completed,
    required int total,
    int? position,
    ExamProgress? exam,
  }) = _AssignedPracticeDto;
  factory AssignedPracticeDto.fromJson(Map<String, dynamic> json) =>
      _$AssignedPracticeDtoFromJson(json);
}

@Freezed(toJson: true)
abstract class PracticeVersion with _$PracticeVersion {
  const factory PracticeVersion({required int version, int? position}) =
      _PracticeVersion;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toJson: true)
abstract class ExamCommand with _$ExamCommand {
  const factory ExamCommand({
    required int version,
    required int round,
    required ExamAction action,
    int? position,
  }) = _ExamCommand;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toStringOverride: false)
abstract class HintDto with _$HintDto {
  const factory HintDto({required String text}) = _HintDto;
  factory HintDto.fromJson(Map<String, dynamic> json) =>
      _$HintDtoFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class SolutionDto with _$SolutionDto {
  const factory SolutionDto({required List<String> steps}) = _SolutionDto;
  factory SolutionDto.fromJson(Map<String, dynamic> json) =>
      _$SolutionDtoFromJson(json);
}

@Freezed(toJson: true)
abstract class OpenExercise with _$OpenExercise {
  const factory OpenExercise({
    required String itemVersionId,
    int? dictationRound,
  }) = _OpenExercise;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toJson: true, toStringOverride: false)
abstract class SubmitAnswer with _$SubmitAnswer {
  const factory SubmitAnswer({
    required String response,
    required String responseMode,
  }) = _SubmitAnswer;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toJson: true, toStringOverride: false)
abstract class AnswerDraft with _$AnswerDraft {
  const factory AnswerDraft({required String response}) = _AnswerDraft;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toJson: true, toStringOverride: false)
abstract class ReviewAnswer with _$ReviewAnswer {
  const factory ReviewAnswer({
    required String exerciseId,
    required String response,
    @Default('typed') String responseMode,
  }) = _ReviewAnswer;
  @override
  Map<String, dynamic> toJson();
}
