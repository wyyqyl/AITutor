import 'package:ai_tutor/core/service_providers.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'dart:typed_data';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:crypto/crypto.dart';
import 'package:ai_tutor/features/materials/data/models/material_contract.dart';
import 'package:ai_tutor/features/materials/data/services/material_api.dart';

import '../models/material_dto.dart';

part 'material_repository.g.dart';

abstract interface class MaterialRepository {
  Future<SchoolMaterial> submitCapture(
    String child,
    String session,
    String kind,
    Uint8List bytes, {
    String mime = 'image/png',
    String? name,
  });
  Future<SchoolReview> readCapture(String child, String session, String id);
  Future<Uint8List> homeworkPreview(
    String child,
    String session,
    String id, {
    int? page,
  });
  Future<SchoolMaterial> confirmCapture(
    String child,
    String session,
    SchoolReview review,
    String value, {
    int? page,
  });
}

@Riverpod(keepAlive: true)
Future<MaterialRepository> materialRepository(Ref ref) async {
  final transport = await ref.watch(apiTransportProvider.future);
  return ApiMaterialRepository(transport, MaterialApi(transport.dio));
}

class ApiMaterialRepository implements MaterialRepository {
  ApiMaterialRepository(this._transport, this._materials);

  final ApiTransport _transport;
  final MaterialApi _materials;

  @override
  Future<SchoolMaterial> submitCapture(
    String child,
    String session,
    String kind,
    Uint8List bytes, {
    String mime = 'image/png',
    String? name,
  }) => _transport.write(
    'capture:$child:$session',
    (key) => _materials.capture(
      child,
      session,
      kind,
      key,
      mime,
      bytes,
      name == null ? null : Uri.encodeComponent(name),
    ),
    body: [kind, mime, name, sha256.convert(bytes).toString()],
  );

  @override
  Future<SchoolReview> readCapture(String child, String session, String id) =>
      _transport.read(() => _materials.readCapture(child, session, id));

  @override
  Future<Uint8List> homeworkPreview(
    String child,
    String session,
    String id, {
    int? page,
  }) => _transport.read(
    () => _materials.capturePreview(child, session, id, page),
  );

  @override
  Future<SchoolMaterial> confirmCapture(
    String child,
    String session,
    SchoolReview review,
    String value, {
    int? page,
  }) {
    final body = MaterialEdit(
      expectedVersion: review.material.version,
      pages: [
        for (final source in review.pages)
          source.edit(
            source.number == (page ?? review.pages.first.number) ? value : '',
            'question',
            null,
          ),
      ],
    );
    final id = review.material.id;
    return _transport.write(
      'confirm:$child:$session:$id',
      (key) => _materials.confirm(child, session, id, key, body),
      body: body,
    );
  }
}
