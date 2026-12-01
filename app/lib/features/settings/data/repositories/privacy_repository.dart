import 'dart:typed_data';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/service_providers.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../models/privacy_dto.dart';
import '../services/privacy_api.dart';

part 'privacy_repository.g.dart';

abstract interface class PrivacyRepository {
  Future<RetentionPreferences> preferences(String child);
  Future<RetentionPreferences> saveRetention(
    String child,
    RetentionPreferences value,
  );
  Future<ChildExport> records(String child);
  Future<Uint8List> file(String child, String file);
  Future<DeletionReceipt> deleteChild(String child, String confirmation);
}

@Riverpod(keepAlive: true)
Future<PrivacyRepository> privacyRepository(Ref ref) async {
  final transport = await ref.watch(apiTransportProvider.future);
  return ApiPrivacyRepository(transport, PrivacyApi(transport.dio));
}

class ApiPrivacyRepository implements PrivacyRepository {
  ApiPrivacyRepository(this.transport, this.api);
  final ApiTransport transport;
  final PrivacyApi api;

  @override
  Future<RetentionPreferences> preferences(String child) =>
      transport.read(() => api.preferences(child));

  @override
  Future<RetentionPreferences> saveRetention(
    String child,
    RetentionPreferences value,
  ) => transport.read(() => api.saveRetention(child, value));

  @override
  Future<ChildExport> records(String child) =>
      transport.read(() => api.records(child));

  @override
  Future<Uint8List> file(String child, String file) =>
      transport.read(() => api.file(child, file));

  @override
  Future<DeletionReceipt> deleteChild(String child, String confirmation) =>
      transport.read(
        () => api.deleteChild(child, ChildDelete(confirmation: confirmation)),
      );
}
