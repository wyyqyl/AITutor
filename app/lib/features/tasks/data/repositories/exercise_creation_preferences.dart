import 'dart:convert';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'exercise_creation_preferences.g.dart';

abstract interface class ExerciseCreationPreferences {
  Future<Map<String, Object?>> read();
  Future<void> write(Map<String, Object?> settings);
}

@Riverpod(keepAlive: true)
ExerciseCreationPreferences exerciseCreationPreferences(Ref ref) =>
    _LocalExerciseCreationPreferences();

class _LocalExerciseCreationPreferences implements ExerciseCreationPreferences {
  static const _key = 'exercise.creation.settings.v1';
  late final _preferences = SharedPreferencesAsync();
  Future<void> _pending = Future.value();

  @override
  Future<Map<String, Object?>> read() async {
    await _pending;
    try {
      final saved = await _preferences.getString(_key);
      if ((saved == null ? null : jsonDecode(saved))
          case final Map<String, Object?> settings) {
        return settings;
      }
    } on Object {
      // A fresh form is still available when local storage is unavailable.
    }
    return const {};
  }

  @override
  Future<void> write(Map<String, Object?> settings) {
    final snapshot = jsonEncode(settings);
    final write = _pending.then((_) => _preferences.setString(_key, snapshot));
    _pending = write.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return write;
  }
}
