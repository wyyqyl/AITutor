import 'package:freezed_annotation/freezed_annotation.dart';

import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';
import 'package:ai_tutor/features/materials/data/models/material_contract.dart';

part 'tutor_contract.freezed.dart';
part 'tutor_contract.g.dart';

@freezed
abstract class TutorVoiceWindow with _$TutorVoiceWindow {
  const factory TutorVoiceWindow({
    required int seconds,
    required DateTime expiresAt,
  }) = _TutorVoiceWindow;
  factory TutorVoiceWindow.fromJson(Map<String, dynamic> json) =>
      _$TutorVoiceWindowFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class LessonFeedback with _$LessonFeedback {
  const factory LessonFeedback({
    required String action,
    required String text,
    PracticeOutcome? outcome,
    @Default(false) bool independent,
    @Default(false) bool fallback,
    @Default(false) bool aiGuided,
    @Default([]) List<SchoolSource> sources,
  }) = _LessonFeedback;
  factory LessonFeedback.fromJson(Map<String, dynamic> json) =>
      _$LessonFeedbackFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class TutorLesson with _$TutorLesson {
  const factory TutorLesson({
    required HomeworkState focus,
    int? version,
    String? stage,
    String? subject,
    String? mode,
    String? topic,
    String? objective,
    required String status,
    @JsonKey(name: 'turns_remaining') int? remaining,
    @JsonKey(name: 'actions') @Default([]) List<String> controls,
    PracticeQuestion? question,
    LessonFeedback? feedback,
  }) = _TutorLesson;
  factory TutorLesson.fromJson(Map<String, dynamic> json) =>
      _$TutorLessonFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class TutorHistoryEntry with _$TutorHistoryEntry {
  const TutorHistoryEntry._();
  const factory TutorHistoryEntry({
    required DateTime date,
    required String subject,
    String? topic,
    String? response,
    required LessonFeedback feedback,
  }) = _TutorHistoryEntry;
  factory TutorHistoryEntry.fromJson(Map<String, dynamic> json) =>
      _$TutorHistoryEntryFromJson(json);

  DateTime get time => date.toLocal();
}

@Freezed(toStringOverride: false)
abstract class TutorConversationSummary with _$TutorConversationSummary {
  const factory TutorConversationSummary({
    required String id,
    required String subject,
    String? topic,
    required DateTime updatedAt,
    String? preview,
  }) = _TutorConversationSummary;
  factory TutorConversationSummary.fromJson(Map<String, dynamic> json) =>
      _$TutorConversationSummaryFromJson(json);
}

@freezed
abstract class TutorAttachment with _$TutorAttachment {
  const factory TutorAttachment({
    required String id,
    required String name,
    required String mime,
    required int pages,
  }) = _TutorAttachment;
  factory TutorAttachment.fromJson(Map<String, dynamic> json) =>
      _$TutorAttachmentFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class TutorConversationTurn with _$TutorConversationTurn {
  const factory TutorConversationTurn({
    required int version,
    String? response,
    LessonFeedback? feedback,
  }) = _TutorConversationTurn;
  factory TutorConversationTurn.fromJson(Map<String, dynamic> json) =>
      _$TutorConversationTurnFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class TutorConversation with _$TutorConversation {
  const factory TutorConversation({
    required TutorConversationSummary summary,
    required TutorLesson lesson,
    String? question,
    @Default([]) List<TutorAttachment> attachments,
    @Default([]) List<TutorConversationTurn> turns,
  }) = _TutorConversation;
  factory TutorConversation.fromJson(Map<String, dynamic> json) =>
      _$TutorConversationFromJson(json);
}
