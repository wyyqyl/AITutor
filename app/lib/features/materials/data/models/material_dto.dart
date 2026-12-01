import 'package:freezed_annotation/freezed_annotation.dart';

import 'material_contract.dart';
part 'material_dto.freezed.dart';
part 'material_dto.g.dart';

@Freezed(toJson: true, toStringOverride: false)
abstract class MaterialEdit with _$MaterialEdit {
  const factory MaterialEdit({
    required int expectedVersion,
    required List<SchoolPage> pages,
  }) = _MaterialEdit;
  @override
  Map<String, dynamic> toJson();
}
