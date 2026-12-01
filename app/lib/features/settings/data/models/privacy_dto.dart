import 'package:freezed_annotation/freezed_annotation.dart';

part 'privacy_dto.freezed.dart';
part 'privacy_dto.g.dart';

@Freezed(toStringOverride: false)
abstract class RetentionPreferences with _$RetentionPreferences {
  const factory RetentionPreferences({
    required int captureDays,
    required int transcriptDays,
    required int version,
    @JsonKey(includeToJson: false) @Default(false) bool automaticCleanup,
  }) = _RetentionPreferences;

  factory RetentionPreferences.fromJson(Map<String, dynamic> json) =>
      _$RetentionPreferencesFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class PrivacyFile with _$PrivacyFile {
  const factory PrivacyFile({
    required String materialId,
    required String name,
    required String mime,
    required int size,
  }) = _PrivacyFile;

  factory PrivacyFile.fromJson(Map<String, dynamic> json) =>
      _$PrivacyFileFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class ChildExport with _$ChildExport {
  const factory ChildExport({
    required int formatVersion,
    required String exportedAt,
    required Map<String, dynamic> child,
    required Map<String, dynamic> records,
    required List<PrivacyFile> files,
  }) = _ChildExport;

  factory ChildExport.fromJson(Map<String, dynamic> json) =>
      _$ChildExportFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class ChildDelete with _$ChildDelete {
  const factory ChildDelete({required String confirmation}) = _ChildDelete;
  factory ChildDelete.fromJson(Map<String, dynamic> json) =>
      _$ChildDeleteFromJson(json);
}

@freezed
abstract class DeletionReceipt with _$DeletionReceipt {
  const factory DeletionReceipt({
    required String state,
    required String deletedAt,
  }) = _DeletionReceipt;
  factory DeletionReceipt.fromJson(Map<String, dynamic> json) =>
      _$DeletionReceiptFromJson(json);
}
