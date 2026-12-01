import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';

import 'progress_contract.dart';
part 'progress_dto.freezed.dart';
part 'progress_dto.g.dart';

@Freezed(toJson: true, toStringOverride: false)
abstract class CorrectEvidence with _$CorrectEvidence {
  const factory CorrectEvidence({
    required int expectedRevision,
    required PracticeOutcome outcome,
    required String reason,
    double? earnedMarks,
  }) = _CorrectEvidence;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toJson: true)
abstract class UpdatePolicy with _$UpdatePolicy {
  const factory UpdatePolicy({
    required int expectedVersion,
    required StudyLimitsDto limits,
  }) = _UpdatePolicy;
  @override
  Map<String, dynamic> toJson();
}
