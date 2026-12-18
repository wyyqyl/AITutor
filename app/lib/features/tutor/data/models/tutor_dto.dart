import 'package:freezed_annotation/freezed_annotation.dart';

part 'tutor_dto.freezed.dart';
part 'tutor_dto.g.dart';

@Freezed(toJson: true)
abstract class OpenHomework with _$OpenHomework {
  const factory OpenHomework({required String subject, required String goal}) =
      _OpenHomework;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toJson: true)
abstract class FocusCommand with _$FocusCommand {
  const factory FocusCommand({
    required int expectedVersion,
    required String action,
  }) = _FocusCommand;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toJson: true, toStringOverride: false)
abstract class StartLesson with _$StartLesson {
  const factory StartLesson({
    required String mode,
    required String subject,
    required String language,
    String? topic,
    String? sessionId,
    String? captureId,
    String? question,
    bool? characterLookup,
    required bool startWithHelp,
  }) = _StartLesson;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toJson: true, toStringOverride: false)
abstract class SubmitTurn with _$SubmitTurn {
  const factory SubmitTurn({
    required int expectedVersion,
    required String command,
    String? text,
  }) = _SubmitTurn;
  @override
  Map<String, dynamic> toJson();
}
