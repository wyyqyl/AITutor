import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/save_download.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../data/models/privacy_dto.dart';
import '../../data/repositories/privacy_repository.dart';

part 'privacy_view_model.g.dart';

typedef PrivacyState = ({
  RetentionPreferences preferences,
  ChildExport? export,
  bool busy,
  Object? error,
});

@riverpod
class PrivacyViewModel extends _$PrivacyViewModel {
  @override
  Future<PrivacyState> build(IdentitySession session, String child) async {
    final preferences = await session.request(
      ref.watch(privacyRepositoryProvider.future),
      (repo) => repo.preferences(child),
    );
    return (preferences: preferences, export: null, busy: false, error: null);
  }

  void refresh() => ref.invalidateSelf();

  Future<bool> save(RetentionPreferences value) => _run(
    (current) async => (
      preferences: await _request((repo) => repo.saveRetention(child, value)),
      export: current.export,
      busy: false,
      error: null,
    ),
  );

  Future<bool> exportRecords() => _run((current) async {
    final records = await _request((repo) => repo.records(child));
    if (ref.mounted) {
      final encoded = const JsonEncoder.withIndent('  ')
          .convert(records.toJson());
      await saveDownload(
        'ai-tutor-learning-records.json',
        Uint8List.fromList(utf8.encode(encoded)),
        'application/json',
      );
    }
    return (
      preferences: current.preferences,
      export: records,
      busy: false,
      error: null,
    );
  });

  Future<bool> exportFile(PrivacyFile file) => _run((current) async {
    final bytes = await _request((repo) => repo.file(child, file.materialId));
    if (ref.mounted) {
      await saveDownload(file.name, bytes, 'application/octet-stream');
    }
    return current;
  });

  Future<bool> deleteChild(String confirmation) => _run((current) async {
    await _request((repo) => repo.deleteChild(child, confirmation));
    return (
      preferences: current.preferences,
      export: null,
      busy: false,
      error: null,
    );
  });

  Future<T> _request<T>(Future<T> Function(PrivacyRepository repo) invoke) =>
      session.request(ref.read(privacyRepositoryProvider.future), invoke);

  Future<bool> _run(
    Future<PrivacyState> Function(PrivacyState current) apply,
  ) async {
    final current = state.value;
    if (current == null || current.busy) return false;
    state = AsyncData((
      preferences: current.preferences,
      export: current.export,
      busy: true,
      error: null,
    ));
    try {
      final result = await apply(current);
      if (!ref.mounted) return false;
      state = AsyncData(result);
      return true;
    } on Object catch (error) {
      if (ref.mounted) {
        state = AsyncData((
          preferences: current.preferences,
          export: current.export,
          busy: false,
          error: error,
        ));
      }
      return false;
    }
  }
}
