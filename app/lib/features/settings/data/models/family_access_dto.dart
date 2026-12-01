import 'package:freezed_annotation/freezed_annotation.dart';

part 'family_access_dto.freezed.dart';
part 'family_access_dto.g.dart';

@Freezed(toStringOverride: false)
abstract class FamilyAccessDto with _$FamilyAccessDto {
  const factory FamilyAccessDto({
    required List<FamilyParentDto> parents,
    required List<FamilyInviteDto> invitations,
  }) = _FamilyAccessDto;
  factory FamilyAccessDto.fromJson(Map<String, dynamic> json) =>
      _$FamilyAccessDtoFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class FamilyParentDto with _$FamilyParentDto {
  const factory FamilyParentDto({
    required String id,
    required String email,
    required List<String> children,
  }) = _FamilyParentDto;
  factory FamilyParentDto.fromJson(Map<String, dynamic> json) =>
      _$FamilyParentDtoFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class FamilyInviteDto with _$FamilyInviteDto {
  const factory FamilyInviteDto({
    required String id,
    required String email,
    required List<String> children,
    required DateTime expiresAt,
  }) = _FamilyInviteDto;
  factory FamilyInviteDto.fromJson(Map<String, dynamic> json) =>
      _$FamilyInviteDtoFromJson(json);
}

@Freezed(toStringOverride: false, toJson: true)
abstract class CreateFamilyInviteDto with _$CreateFamilyInviteDto {
  const factory CreateFamilyInviteDto({
    required String email,
    required List<String> children,
  }) = _CreateFamilyInviteDto;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toJson: true)
abstract class UpdateFamilyGrantsDto with _$UpdateFamilyGrantsDto {
  const factory UpdateFamilyGrantsDto({required List<String> children}) =
      _UpdateFamilyGrantsDto;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toStringOverride: false)
abstract class FamilyInviteLinkDto with _$FamilyInviteLinkDto {
  const factory FamilyInviteLinkDto({required String token}) =
      _FamilyInviteLinkDto;
  factory FamilyInviteLinkDto.fromJson(Map<String, dynamic> json) =>
      _$FamilyInviteLinkDtoFromJson(json);
}
