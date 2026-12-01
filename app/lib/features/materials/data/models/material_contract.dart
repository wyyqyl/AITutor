import 'package:freezed_annotation/freezed_annotation.dart';

part 'material_contract.freezed.dart';
part 'material_contract.g.dart';

@Freezed(toStringOverride: false)
abstract class SchoolMaterial with _$SchoolMaterial {
  const SchoolMaterial._();
  const factory SchoolMaterial({
    required String id,
    required String name,
    required String state,
    required int version,
    required int revision,
    @JsonKey(name: 'approved_revision') int? approved,
    @JsonKey(name: 'confirmed_revision') int? confirmed,
    String? captureKind,
    String? error,
  }) = _SchoolMaterial;
  factory SchoolMaterial.fromJson(Map<String, dynamic> json) =>
      _$SchoolMaterialFromJson(json);

  bool get active => state == 'queued' || state == 'processing';
}

@Freezed(toStringOverride: false)
abstract class MaterialReference with _$MaterialReference {
  const factory MaterialReference({required String attribution, String? url}) =
      _MaterialReference;
  factory MaterialReference.fromJson(Map<String, dynamic> json) =>
      _$MaterialReferenceFromJson(json);
}

@Freezed(toStringOverride: false)
abstract class SchoolPage with _$SchoolPage {
  const SchoolPage._();
  const factory SchoolPage({
    @JsonKey(name: 'page') required int number,
    required String text,
    required String method,
    required String kind,
    @JsonKey(name: 'assessment_date') String? date,
    String? subject,
    @Default([]) List<String> tags,
    MaterialReference? reference,
    required List<num> region,
  }) = _SchoolPage;
  factory SchoolPage.fromJson(Map<String, dynamic> json) =>
      _$SchoolPageFromJson(json);

  SchoolPage edit(String value, String category, String? assessmentDate) =>
      copyWith(
        text: value,
        kind: category,
        date: assessmentDate,
        reference: null,
      );
}

@Freezed(toStringOverride: false)
abstract class SchoolSource with _$SchoolSource {
  const SchoolSource._();
  const factory SchoolSource({
    required String name,
    required String excerpt,
    required int page,
    required int revision,
    MaterialReference? reference,
  }) = _SchoolSource;
  factory SchoolSource.fromJson(Map<String, dynamic> json) =>
      _$SchoolSourceFromJson(json);

  String? get attribution => reference?.attribution;
  String? get url => reference?.url;
}

@Freezed(toStringOverride: false)
abstract class SchoolReview with _$SchoolReview {
  const factory SchoolReview({
    required SchoolMaterial material,
    required List<SchoolPage> pages,
    String? originalExcerpt,
  }) = _SchoolReview;
  factory SchoolReview.fromJson(Map<String, dynamic> json) =>
      _$SchoolReviewFromJson(json);
}

@freezed
abstract class HomeworkState with _$HomeworkState {
  const HomeworkState._();
  const factory HomeworkState({
    @JsonKey(name: 'session_id') String? id,
    int? version,
    required String reason,
    String? leaseUntil,
  }) = _HomeworkState;
  factory HomeworkState.fromJson(Map<String, dynamic> json) =>
      _$HomeworkStateFromJson(json);

  bool get active => leaseUntil != null;
}
