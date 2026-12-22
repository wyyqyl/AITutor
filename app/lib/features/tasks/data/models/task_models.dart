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
    String? englishPack,
    @JsonKey(includeIfNull: false) PassageScript? script,
    @Default([]) List<SentenceQuestion> sentences,
    required String subject,
    @Default('en') String language,
    @Default('') String instructions,
    @Default([]) List<PracticeQuestionDraft> questions,
    @Default([]) List<ExercisePassage> passages,
    int? grade,
    @Default(false) bool patterns,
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
    @JsonKey(includeToJson: false) @Default([]) List<String> assignedChildIds,
    @JsonKey(includeToJson: false) @Default(1) int minimumGrade,
  }) = _HouseholdTask;

  factory HouseholdTask.fromJson(Map<String, dynamic> json) =>
      _$HouseholdTaskFromJson(json);

  bool get readyToAssign => enabled && reviewed && audioReady == audioTotal;

  String spokenWord(int position) => kind == 'dictation'
      ? words[position]
      : questions[position].audioScript ?? questions[position].answer ?? '';
}

@Freezed(toStringOverride: false)
abstract class PassageScript with _$PassageScript {
  const factory PassageScript({
    @Default('') String text,
    @Default([]) List<String> targets,
    @Default('checkup') String start,
    @Default(2) int repetitions,
    @Default(2) int secondsPerCharacter,
    @Default(0.8) double rate,
    @Default(true) bool punctuation,
  }) = _PassageScript;
  factory PassageScript.fromJson(Map<String, dynamic> json) =>
      _$PassageScriptFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class SentenceQuestion with _$SentenceQuestion {
  const factory SentenceQuestion({
    @Default('write') String mode,
    @Default('') String prompt,
    @Default('') String answer,
    @Default([]) List<String> choices,
    @Default([]) List<String> variants,
  }) = _SentenceQuestion;
  factory SentenceQuestion.fromJson(Map<String, dynamic> json) =>
      _$SentenceQuestionFromJson(json);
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
    @Default(false) bool sentencePractice,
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

@Freezed(toStringOverride: false)
abstract class ExercisePrompt with _$ExercisePrompt {
  const factory ExercisePrompt({required String text}) = _ExercisePrompt;
  factory ExercisePrompt.fromJson(Map<String, dynamic> json) =>
      _$ExercisePromptFromJson(json);
}

@Freezed(toStringOverride: false, toJson: true)
abstract class DraftImport with _$DraftImport {
  const factory DraftImport({
    required TaskDraft draft,
    required String response,
  }) = _DraftImport;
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
    @JsonKey(includeIfNull: false) int? paperRows,
    @JsonKey(includeIfNull: false) bool? passage,
    required List<String> words,
    required List<DraftAttachment> attachments,
    required bool referencesAreNonPersonal,
  }) = _DictationReferenceRequest;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toStringOverride: false)
abstract class DictationWords with _$DictationWords {
  const factory DictationWords({
    @Default([]) List<String> words,
    @Default([]) List<ScannedRow> rows,
  }) = _DictationWords;
  factory DictationWords.fromJson(Map<String, dynamic> json) =>
      _$DictationWordsFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class ScannedRow with _$ScannedRow {
  const factory ScannedRow({
    required int number,
    required String status,
    String? response,
  }) = _ScannedRow;
  factory ScannedRow.fromJson(Map<String, dynamic> json) =>
      _$ScannedRowFromJson(json);
}

@Freezed(toStringOverride: false, toJson: true)
abstract class PassagePreview with _$PassagePreview {
  const factory PassagePreview({
    required String word,
    required String voice,
    required bool punctuation,
  }) = _PassagePreview;
  @override
  Map<String, dynamic> toJson();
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
    @Default([]) List<String> paperChunks,
    @Default(1) int minimumGrade,
    String? englishPack,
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
    @Default(false) bool randomOrder,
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
    PassageScript? passage,
    @Default([]) List<String> stages,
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
    @Default(false) bool typing,
    @Default(false) bool randomOrder,
    String? practiceStage,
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
  const DictationPreferences._();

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

  DictationModeOptions get options =>
      (modes[mode] ?? const DictationModeOptions()).copyWith(voice: voice);

  DictationPreferences withOptions(
    DictationModeOptions value, {
    double? rate,
  }) => copyWith(
    voice: value.voice,
    rate: rate ?? this.rate,
    modes: {...modes, mode: value.copyWith(voice: null)},
  );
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

typedef TypedPractice = ({
  EnglishAction open,
  DictationPreferences preferences,
  AssignedTask task,
});

@Freezed(toStringOverride: false)
abstract class EnglishAction with _$EnglishAction {
  const factory EnglishAction({
    @JsonKey(includeIfNull: false) int? reviewPosition,
    @Default(false) bool randomOrder,
    @JsonKey(includeIfNull: false) String? practiceStage,
    @JsonKey(includeIfNull: false) int? readings,
    required String action,
    List<int>? positions,
    String? promptId,
    int? revision,
    String? response,
    @Default([]) List<String> checks,
  }) = _EnglishAction;
  factory EnglishAction.fromJson(Map<String, dynamic> json) =>
      _$EnglishActionFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class EnglishTurn with _$EnglishTurn {
  const factory EnglishTurn({
    @Default(0) int gaps,
    @Default([]) List<String> gapResults,
    @Default(false) bool compare,
    @Default(false) bool comparison,
    @Default(1) int batch,
    @Default(1) int batches,
    String? suggested,
    int? readings,
    required String promptId,
    required int revision,
    required int position,
    required int total,
    required String stage,
    required String modality,
    required String context,
    required String prompt,
    @Default([]) List<String> choices,
    @Default(false) bool audio,
    @Default(false) bool manual,
    String? draft,
    String? original,
    String? checked,
    String? revised,
    String? status,
    String? target,
    @Default([]) List<int> highlight,
    String? hint,
    String? example,
    @Default([]) List<String> checks,
  }) = _EnglishTurn;
  factory EnglishTurn.fromJson(Map<String, dynamic> json) =>
      _$EnglishTurnFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class PaperObservation with _$PaperObservation {
  const factory PaperObservation({
    required String target,
    required String status,
    String? response,
  }) = _PaperObservation;
  factory PaperObservation.fromJson(Map<String, dynamic> json) =>
      _$PaperObservationFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class EnglishPaper with _$EnglishPaper {
  const factory EnglishPaper({
    @JsonKey(includeIfNull: false) String? assignmentId,
    @JsonKey(includeIfNull: false) double? schoolPercent,
    required List<PaperObservation> rows,
    required bool confirmed,
  }) = _EnglishPaper;
  factory EnglishPaper.fromJson(Map<String, dynamic> json) =>
      _$EnglishPaperFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class EnglishCorrection with _$EnglishCorrection {
  const factory EnglishCorrection({
    required int revision,
    required String reason,
    required String status,
    String? response,
  }) = _EnglishCorrection;
  factory EnglishCorrection.fromJson(Map<String, dynamic> json) =>
      _$EnglishCorrectionFromJson(json);
}

@freezed
abstract class EnglishCounts with _$EnglishCounts {
  const factory EnglishCounts({
    required String state,
    required int attempts,
    required int correct,
    required int practice,
    required int days,
    required int items,
    required int delayed,
  }) = _EnglishCounts;
  factory EnglishCounts.fromJson(Map<String, dynamic> json) =>
      _$EnglishCountsFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class EnglishRecord with _$EnglishRecord {
  const factory EnglishRecord({
    required String promptId,
    required int revision,
    required String day,
    required String target,
    required String targetId,
    String? skill,
    required String modality,
    required String context,
    required String source,
    String? original,
    String? checked,
    String? revised,
    String? observed,
    required String status,
    required bool independent,
    required bool held,
    required bool delayed,
    required List<String> support,
    required int plays,
    int? readings,
    required List<String> checks,
    required Map<String, dynamic> judgement,
    String? paperTitle,
    double? schoolPercent,
    int? paperWords,
    int? paperDistinct,
    Map<String, dynamic>? selfCheck,
    Map<String, dynamic>? revisionGrade,
    required EnglishCounts word,
    EnglishCounts? pattern,
    String? suggestion,
    @Default(false) bool corrected,
    String? reason,
  }) = _EnglishRecord;
  factory EnglishRecord.fromJson(Map<String, dynamic> json) =>
      _$EnglishRecordFromJson(json);
}
