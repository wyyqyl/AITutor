import 'package:freezed_annotation/freezed_annotation.dart';

import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';
import 'package:ai_tutor/features/practice_sets/data/models/practice_set_models.dart';

part 'progress_contract.freezed.dart';
part 'progress_contract.g.dart';

@freezed
abstract class ProgressMap with _$ProgressMap {
  const factory ProgressMap({
    @JsonKey(name: 'due_count') required int due,
    DateTime? nextDueAt,
  }) = _ProgressMap;
  factory ProgressMap.fromJson(Map<String, dynamic> json) =>
      _$ProgressMapFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class EvidenceEntry with _$EvidenceEntry {
  const EvidenceEntry._();
  const factory EvidenceEntry({
    required String id,
    String? taskId,
    String? taskTitle,
    @Default(0) int taskAnswers,
    @Default(0) int taskCorrect,
    @Default(0) int taskWrong,
    required String itemVersionId,
    required String question,
    required AnswerFormat answerFormat,
    String? questionType,
    @Default([]) List<AnswerChoice> choices,
    String? unit,
    @Default([]) List<PracticeVoice> voices,
    required String response,
    @JsonKey(name: 'solution_steps') @Default([]) List<String> solution,
    required PracticeOutcome originalOutcome,
    @JsonKey(name: 'answer_label') required String answer,
    @JsonKey(name: 'response_mode') required String mode,
    @Default('verified') String reviewStatus,
    required String subject,
    @Default('en') String language,
    ExerciseInteraction? interaction,
    @JsonKey(name: 'source_reference') required String source,
    required int itemVersion,
    required int revision,
    @JsonKey(name: 'correction_reason') String? reason,
    required PracticeOutcome outcome,
    AISuggestion? aiSuggestion,
    List<RubricFeedback>? aiCriteria,
    num? earnedMarks,
    String? recognitionText,
    double? recognitionConfidence,
    int? maxMarks,
    String? primarySkill,
    @Default(0) int reviewAttempts,
    DateTime? lastReviewedAt,
    DateTime? nextReviewAt,
    ChoiceFeedback? feedback,
    @JsonKey(name: 'attempt_kind') required String kind,
    required bool fresh,
    required DateTime submittedAt,
  }) = _EvidenceEntry;
  factory EvidenceEntry.fromJson(Map<String, dynamic> json) =>
      _$EvidenceEntryFromJson(json);

  PracticeQuestion get item => PracticeQuestion(
    id: itemVersionId,
    prompt: question,
    format: answerFormat,
    questionType: questionType,
    subject: subject,
    language: language,
    interaction: interaction,
    unit: unit,
    choices: choices,
    voices: voices,
  );
  DateTime get submitted => submittedAt.toLocal();
}

enum LimitField {
  daily('daily_ai_minutes'),
  turns('session_turns'),
  redirects('redirect_limit'),
  younger('younger_block_minutes'),
  older('older_block_minutes'),
  voice('voice_minutes'),
  explore('explore_minutes'),
  game('game_minutes');

  const LimitField(this.key);
  final String key;
  bool get isCount => this == turns || this == redirects;
}

@freezed
abstract class StudyLimitsDto with _$StudyLimitsDto {
  const StudyLimitsDto._();
  const factory StudyLimitsDto({
    required int dailyAiMinutes,
    required int sessionTurns,
    required int redirectLimit,
    required int youngerBlockMinutes,
    required int olderBlockMinutes,
    required int voiceMinutes,
    required int exploreMinutes,
    required int gameMinutes,
    required List<String> exploreSubjects,
    @Default(false) bool homeworkSolutions,
  }) = _StudyLimitsDto;
  factory StudyLimitsDto.fromJson(Map<String, dynamic> json) =>
      _$StudyLimitsDtoFromJson(json);
  factory StudyLimitsDto.values(
    Map<LimitField, int> values,
    List<String> subjects, {
    bool homeworkSolutions = false,
  }) => StudyLimitsDto.fromJson({
    for (final field in LimitField.values) field.key: values[field],
    'explore_subjects': subjects,
    'homework_solutions': homeworkSolutions,
  });

  int operator [](LimitField field) => switch (field) {
    LimitField.daily => dailyAiMinutes,
    LimitField.turns => sessionTurns,
    LimitField.redirects => redirectLimit,
    LimitField.younger => youngerBlockMinutes,
    LimitField.older => olderBlockMinutes,
    LimitField.voice => voiceMinutes,
    LimitField.explore => exploreMinutes,
    LimitField.game => gameMinutes,
  };
}

@freezed
abstract class FocusPolicy with _$FocusPolicy {
  const FocusPolicy._();
  const factory FocusPolicy({
    required int version,
    required StudyLimitsDto limits,
  }) = _FocusPolicy;
  factory FocusPolicy.fromJson(Map<String, dynamic> json) =>
      _$FocusPolicyFromJson(json);

  Map<LimitField, int> get values => {
    for (final field in LimitField.values) field: limits[field],
  };
  List<String> get subjects => limits.exploreSubjects;
}

@freezed
abstract class FocusUsage with _$FocusUsage {
  const factory FocusUsage({
    @JsonKey(name: 'ai_seconds') required int seconds,
    @JsonKey(name: 'admitted_turns') required int turns,
    required int redirects,
    required int gameSeconds,
    @JsonKey(name: 'recent_reasons') required List<String> reasons,
  }) = _FocusUsage;
  factory FocusUsage.fromJson(Map<String, dynamic> json) =>
      _$FocusUsageFromJson(json);
}

enum ReportPeriod {
  today,
  week,
  month;

  DateTime startOn(DateTime day) => switch (this) {
    today => DateTime.utc(day.year, day.month, day.day),
    week => DateTime.utc(
      day.year,
      day.month,
      day.day - day.weekday + DateTime.monday,
    ),
    month => DateTime.utc(day.year, day.month),
  };

  DateTime shift(DateTime start, int offset) => switch (this) {
    today => start.add(Duration(days: offset)),
    week => start.add(Duration(days: offset * 7)),
    month => DateTime.utc(start.year, start.month + offset),
  };
}

@freezed
abstract class SubjectActivity with _$SubjectActivity {
  const factory SubjectActivity({
    required String subject,
    required int answers,
    required int independent,
    required int correct,
  }) = _SubjectActivity;
  factory SubjectActivity.fromJson(Map<String, dynamic> json) =>
      _$SubjectActivityFromJson(json);
}

@freezed
abstract class DailyAccuracy with _$DailyAccuracy {
  const factory DailyAccuracy({
    required int independent,
    required int correct,
  }) = _DailyAccuracy;
  factory DailyAccuracy.fromJson(Map<String, dynamic> json) =>
      _$DailyAccuracyFromJson(json);
}

@freezed
abstract class SkillActivity with _$SkillActivity {
  const SkillActivity._();
  const factory SkillActivity({
    required String skillId,
    required String subject,
    required String label,
    required int independent,
    required int correct,
  }) = _SkillActivity;
  factory SkillActivity.fromJson(Map<String, dynamic> json) =>
      _$SkillActivityFromJson(json);

  int? get masteryEstimate => independent < 5
      ? null
      : ((correct + 2) * 100 / (independent + 4)).round();

  String get suggestedDifficulty {
    final estimate = masteryEstimate;
    if (estimate == null) return 'mixed';
    if (estimate <= 55) return 'easy';
    if (estimate >= 82) return 'hard';
    return 'medium';
  }
}

@freezed
abstract class ProgressActivity with _$ProgressActivity {
  const ProgressActivity._();
  const factory ProgressActivity({
    required int dueCount,
    required List<SubjectActivity> subjects,
    @Default([]) List<SkillActivity> skills,
    @Default({}) Map<String, int> dueBySubject,
    @Default({}) Map<String, int> dailyAnswers,
    @Default({}) Map<String, DailyAccuracy> dailyAccuracy,
    FocusUsage? usage,
  }) = _ProgressActivity;
  factory ProgressActivity.fromJson(Map<String, dynamic> json) =>
      _$ProgressActivityFromJson(json);

  int get answers => subjects.fold(0, (n, row) => n + row.answers);
  int get independent => subjects.fold(0, (n, row) => n + row.independent);
  int get correct => subjects.fold(0, (n, row) => n + row.correct);
}
