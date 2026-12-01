import 'package:freezed_annotation/freezed_annotation.dart';

part 'family_dto.freezed.dart';
part 'family_dto.g.dart';

@Freezed(toStringOverride: false)
abstract class ChildDto with _$ChildDto {
  const factory ChildDto({
    required String id,
    required String alias,
    required int grade,
    @Default("book") String avatar,
    @Default(true) bool enabled,
    @Default(0) int profileVersion,
  }) = _ChildDto;
  factory ChildDto.fromJson(Map<String, dynamic> json) =>
      _$ChildDtoFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class PairingDto with _$PairingDto {
  const factory PairingDto({
    required String code,
    required DateTime expiresAt,
  }) = _PairingDto;
  factory PairingDto.fromJson(Map<String, dynamic> json) =>
      _$PairingDtoFromJson(json);
}

@freezed
abstract class DeviceDto with _$DeviceDto {
  const factory DeviceDto({
    required String id,
    required DateTime createdAt,
    DateTime? revokedAt,
    @Default(false) bool shared,
  }) = _DeviceDto;
  factory DeviceDto.fromJson(Map<String, dynamic> json) =>
      _$DeviceDtoFromJson(json);
}

@Freezed(toJson: true, toStringOverride: false)
abstract class CreateChild with _$CreateChild {
  const factory CreateChild({
    required String alias,
    required int grade,
    @Default("book") String avatar,
  }) = _CreateChild;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toJson: true, toStringOverride: false)
abstract class EditChild with _$EditChild {
  const factory EditChild({
    required String alias,
    required int grade,
    required String avatar,
    required bool enabled,
    required int profileVersion,
  }) = _EditChild;
  @override
  Map<String, dynamic> toJson();
}
