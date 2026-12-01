import 'dart:convert';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/task_models.dart';

part 'dictation_preferences.g.dart';

abstract interface class DictationPreferencesRepository {
  Future<DictationPreferences> read(String child, String subject);
  Future<void> write(String child, String subject, DictationPreferences value);
  Future<List<int>?> readSelection(AssignedTask task, String mode);
  Future<void> writeSelection(
    AssignedTask task,
    String mode,
    List<int> indices,
  );
}

@Riverpod(keepAlive: true)
DictationPreferencesRepository dictationPreferencesRepository(Ref ref) =>
    LocalDictationPreferences(SharedPreferencesAsync.new);

class LocalDictationPreferences implements DictationPreferencesRepository {
  LocalDictationPreferences(this._create);
  final SharedPreferencesAsync Function() _create;
  late final SharedPreferencesAsync preferences = _create();
  Future<void> _pending = Future.value();

  String _key(String child, String subject) => 'dictation.v1.$child.$subject';

  String _selectionKey(AssignedTask task, String mode) =>
      'dictation.selection.v1.${task.childId}.${task.id}.${task.taskVersion}.$mode';

  @override
  Future<DictationPreferences> read(String child, String subject) async {
    try {
      await _pending;
      final value = await preferences.getString(_key(child, subject));
      if (value != null) {
        return DictationPreferences.fromJson(
          jsonDecode(value) as Map<String, dynamic>,
        );
      }
    } on Object {
      return const DictationPreferences();
    }
    return const DictationPreferences();
  }

  @override
  Future<List<int>?> readSelection(AssignedTask task, String mode) async {
    try {
      await _pending;
      final value = await preferences.getStringList(_selectionKey(task, mode));
      return value?.map(int.tryParse).whereType<int>().toList();
    } on Object {
      return null;
    }
  }

  Future<void> _write(Future<void> Function() store) {
    final result = _pending.then((_) => store());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  @override
  Future<void> write(
    String child,
    String subject,
    DictationPreferences value,
  ) => _write(
    () => preferences.setString(_key(child, subject), jsonEncode(value)),
  );

  @override
  Future<void> writeSelection(
    AssignedTask task,
    String mode,
    List<int> indices,
  ) => _write(
    () => preferences.setStringList(_selectionKey(task, mode), [
      for (final index in indices) '$index',
    ]),
  );
}
