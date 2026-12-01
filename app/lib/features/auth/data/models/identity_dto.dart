import 'package:freezed_annotation/freezed_annotation.dart';

part 'identity_dto.freezed.dart';
part 'identity_dto.g.dart';

@freezed
abstract class ActorDto with _$ActorDto {
  const factory ActorDto({required String role, String? childId}) = _ActorDto;
  factory ActorDto.fromJson(Map<String, dynamic> json) =>
      _$ActorDtoFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class ParentAccessDto with _$ParentAccessDto {
  const factory ParentAccessDto({
    required String id,
    required String email,
    required DateTime requestedAt,
  }) = _ParentAccessDto;
  factory ParentAccessDto.fromJson(Map<String, dynamic> json) =>
      _$ParentAccessDtoFromJson(json);
}

@freezed
abstract class WorkspaceOptionsDto with _$WorkspaceOptionsDto {
  const factory WorkspaceOptionsDto({
    required bool canApprove,
    required bool pinConfigured,
    required bool canUnlock,
    @Default(false) bool isFamilyOwner,
  }) = _WorkspaceOptionsDto;
  factory WorkspaceOptionsDto.fromJson(Map<String, dynamic> json) =>
      _$WorkspaceOptionsDtoFromJson(json);
}

@Freezed(toJson: true, toStringOverride: false)
abstract class InvitationEntryDto with _$InvitationEntryDto {
  const factory InvitationEntryDto({required String token}) =
      _InvitationEntryDto;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toJson: true, toStringOverride: false)
abstract class PinRequest with _$PinRequest {
  const factory PinRequest({required String pin}) = _PinRequest;
  @override
  Map<String, dynamic> toJson();
}

@Freezed(toStringOverride: false)
abstract class WorkspaceGrantDto with _$WorkspaceGrantDto {
  const factory WorkspaceGrantDto({
    required String token,
    required DateTime expiresAt,
  }) = _WorkspaceGrantDto;
  factory WorkspaceGrantDto.fromJson(Map<String, dynamic> json) =>
      _$WorkspaceGrantDtoFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class PairingToken with _$PairingToken {
  const factory PairingToken({required String customToken}) = _PairingToken;
  factory PairingToken.fromJson(Map<String, dynamic> json) =>
      _$PairingTokenFromJson(json);
}

@Freezed(toJson: true, toStringOverride: false)
abstract class RedeemCode with _$RedeemCode {
  const factory RedeemCode({required String code}) = _RedeemCode;
  @override
  Map<String, dynamic> toJson();
}
