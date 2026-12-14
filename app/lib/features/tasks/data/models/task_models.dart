import 'package:ai_tutor/features/practice_sets/data/models/practice_set_models.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'task_models.freezed.dart';
part 'task_models.g.dart';

typedef RevisionSeed = ({
  String subject,
  String prompt,
  String difficulty,
  String? original,
  String? format,
});

@Freezed(toStringOverride: false)
abstract class HouseholdTask with _$HouseholdTask {
  const HouseholdTask._();
  const factory HouseholdTask({
    @JsonKey(includeToJson: false) String? id,
    @Default('') String title,
    required String kind,
    required String subject,
    @Default('en') String language,
    @Default('') String instructions,
    @Default([]) List<PracticeQuestionDraft> questions,
    @Default([]) List<ExercisePassage> passages,
    int? grade,
    @Default(false) bool shuffleOptions,
    @Default([]) List<String> words,
    String? voice,
    String? dictationDate,
    int? examMinutes,
    @Default(true) bool enabled,
    @Default(0) int version,
    @JsonKey(includeToJson: false) @Default(0) int audioReady,
    @JsonKey(includeToJson: false) @Default(0) int audioTotal,
    @JsonKey(includeToJson: false) @Default([]) List<AudioIssue> audioIssues,
    @JsonKey(includeToJson: false) @Default([]) List<AudioIssue> audioClips,
    @JsonKey(includeToJson: false) @Default(true) bool reviewed,
    @JsonKey(includeToJson: false) @Default(true) bool canEdit,
  }) = _HouseholdTask;

  factory HouseholdTask.fromJson(Map<String, dynamic> json) =>
      _$HouseholdTaskFromJson(json);

  bool get readyToAssign => enabled && reviewed && audioReady == audioTotal;

  String spokenWord(int position) => kind == 'dictation'
      ? words[position]
      : questions[position].audioScript ?? questions[position].answer ?? '';
}

@freezed
abstract class AudioIssue with _$AudioIssue {
  const factory AudioIssue({required int position, required String voice}) =
      _AudioIssue;
  factory AudioIssue.fromJson(Map<String, dynamic> json) =>
      _$AudioIssueFromJson(json);
}

@Freezed(toStringOverride: false, toJson: true)
abstract class TaskDraft with _$TaskDraft {
  const factory TaskDraft({
    required String prompt,
    @JsonKey(includeIfNull: false) String? avoidQuestion,
    required String language,
    required String subject,
    required int grade,
    @Default('mixed') String difficulty,
    required Map<String, int> counts,
    @Default([]) List<String> words,
    int? examMinutes,
    int? questionCount,
    @Default(false) bool guidance,
    @Default(false) bool shuffleOptions,
    @JsonKey(includeIfNull: false) List<DraftAttachment>? attachments,
    @JsonKey(includeIfNull: false) bool? referencesAreNonPersonal,
    @JsonKey(includeIfNull: false) ExerciseNotice? notification,
  }) = _TaskDraft;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toStringOverride: false, toJson: true)
abstract class ExerciseNotice with _$ExerciseNotice {
  const factory ExerciseNotice({
    required String installationId,
    required String language,
  }) = _ExerciseNotice;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toStringOverride: false, toJson: true)
abstract class ExerciseDraftRetry with _$ExerciseDraftRetry {
  const factory ExerciseDraftRetry({
    required int version,
    @JsonKey(includeIfNull: false) ExerciseNotice? notification,
  }) = _ExerciseDraftRetry;
  @override
  Map<String, dynamic> toJson();
}

@freezed
abstract class ExerciseDraftJob with _$ExerciseDraftJob {
  const ExerciseDraftJob._();
  const factory ExerciseDraftJob({
    required String id,
    String? taskId,
    required String subject,
    required String state,
    required int version,
    required int requested,
    required int saved,
    required bool canRetry,
    required bool notify,
  }) = _ExerciseDraftJob;

  factory ExerciseDraftJob.fromJson(Map<String, dynamic> json) =>
      _$ExerciseDraftJobFromJson(json);

  bool get active => state == 'queued' || state == 'running';
}

@freezed
abstract class ExerciseDraftJobs with _$ExerciseDraftJobs {
  const factory ExerciseDraftJobs({
    @Default([]) List<ExerciseDraftJob> jobs,
    @Default(false) bool notificationsAvailable,
  }) = _ExerciseDraftJobs;

  factory ExerciseDraftJobs.fromJson(Map<String, dynamic> json) =>
      _$ExerciseDraftJobsFromJson(json);
}

@Freezed(toStringOverride: false, toJson: true)
abstract class DraftAttachment with _$DraftAttachment {
  const factory DraftAttachment({required String mime, required String data}) =
      _DraftAttachment;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toStringOverride: false, toJson: true)
abstract class DictationReferenceRequest with _$DictationReferenceRequest {
  const factory DictationReferenceRequest({
    required List<String> words,
    required List<DraftAttachment> attachments,
    required bool referencesAreNonPersonal,
  }) = _DictationReferenceRequest;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toStringOverride: false)
abstract class DictationWords with _$DictationWords {
  const factory DictationWords({required List<String> words}) = _DictationWords;
  factory DictationWords.fromJson(Map<String, dynamic> json) =>
      _$DictationWordsFromJson(json);
}

@Freezed(toJson: true)
abstract class TaskAssignment with _$TaskAssignment {
  const factory TaskAssignment({
    required int version,
    required List<String> children,
    @JsonKey(includeIfNull: false) String? dueOn,
  }) = _TaskAssignment;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toJson: true)
abstract class AssignmentEdit with _$AssignmentEdit {
  const factory AssignmentEdit({required String childId, String? dueOn}) =
      _AssignmentEdit;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toStringOverride: false)
abstract class AssignedTask with _$AssignedTask {
  const factory AssignedTask({
    required String id,
    required String taskId,
    required int taskVersion,
    required String childId,
    required String kind,
    required String subject,
    required String title,
    @Default('') String instructions,
    String? practiceId,
    int? examMinutes,
    DateTime? completedAt,
    String? dueOn,
    DateTime? assignedAt,
    String? dictationDate,
    @Default([]) List<String> voices,
  }) = _AssignedTask;
  factory AssignedTask.fromJson(Map<String, dynamic> json) =>
      _$AssignedTaskFromJson(json);
}

@Freezed(toJson: true)
abstract class StartDictation with _$StartDictation {
  const factory StartDictation({
    required String mode,
    String? voice,
    @Default(2) int repetitions,
    @Default(2) int secondsPerCharacter,
    @JsonKey(includeIfNull: false) List<int>? positions,
  }) = _StartDictation;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toStringOverride: false)
abstract class DictationSetup with _$DictationSetup {
  const factory DictationSetup({
    @Default([]) List<String> words,
    required int total,
    @Default(false) bool examActive,
  }) = _DictationSetup;
  factory DictationSetup.fromJson(Map<String, dynamic> json) =>
      _$DictationSetupFromJson(json);
}

@Freezed(toJson: true)
abstract class DictationModeOptions with _$DictationModeOptions {
  const factory DictationModeOptions({
    String? voice,
    @Default(true) bool autoplay,
    @Default(false) bool automaticNext,
    @Default(2) int repetitions,
    @Default(2) int secondsPerCharacter,
  }) = _DictationModeOptions;
  factory DictationModeOptions.fromJson(Map<String, dynamic> json) =>
      _$DictationModeOptionsFromJson(json);
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toJson: true)
abstract class DictationPreferences with _$DictationPreferences {
  const factory DictationPreferences({
    @Default('learn') String mode,
    String? voice,
    @Default(dictationNormalRate) double rate,
    @Default({}) Map<String, DictationModeOptions> modes,
  }) = _DictationPreferences;
  factory DictationPreferences.fromJson(Map<String, dynamic> json) =>
      _$DictationPreferencesFromJson(json);
  @override
  Map<String, dynamic> toJson();
}

const dictationNormalRate = 0.8;
const dictationPlaybackRates = [0.6, dictationNormalRate, 1.0];

@Freezed(toJson: true)
abstract class UpdateDictationOptions with _$UpdateDictationOptions {
  const factory UpdateDictationOptions({
    required int position,
    required String? voice,
    required int repetitions,
    required int secondsPerCharacter,
  }) = _UpdateDictationOptions;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toJson: true)
abstract class ReviewAudio with _$ReviewAudio {
  const factory ReviewAudio({
    required int position,
    required int start,
    required int length,
    required String voice,
  }) = _ReviewAudio;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toJson: true)
abstract class WordPosition with _$WordPosition {
  const factory WordPosition({required int position}) = _WordPosition;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toJson: true)
abstract class DictationPause with _$DictationPause {
  const factory DictationPause({required int position, required bool paused}) =
      _DictationPause;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toStringOverride: false)
abstract class DictationTurn with _$DictationTurn {
  const factory DictationTurn({
    required String id,
    required String mode,
    required String voice,
    required int position,
    required int total,
    required int repetitions,
    required int pauseSeconds,
    double? secondsLeft,
    String? word,
    required bool finished,
    @Default(false) bool paused,
  }) = _DictationTurn;
  factory DictationTurn.fromJson(Map<String, dynamic> json) =>
      _$DictationTurnFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class ExercisePdfPreview with _$ExercisePdfPreview {
  const factory ExercisePdfPreview({
    required String image,
    required int pages,
  }) = _ExercisePdfPreview;

  factory ExercisePdfPreview.fromJson(Map<String, dynamic> json) =>
      _$ExercisePdfPreviewFromJson(json);
}
