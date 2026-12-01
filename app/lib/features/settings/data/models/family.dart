import 'family_dto.dart';

typedef Child = ChildDto;
typedef PairedDevice = ({
  String id,
  DateTime createdAt,
  bool revoked,
  bool shared,
});
typedef Pairing = ({String code, DateTime expiry});
