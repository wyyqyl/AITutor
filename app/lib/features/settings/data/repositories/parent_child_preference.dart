import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'parent_child_preference.g.dart';

@Riverpod(keepAlive: true)
ParentChildPreference parentChildPreference(Ref ref) =>
    ParentChildPreference(SharedPreferencesAsync.new);

class ParentChildPreference {
  ParentChildPreference(this._create);

  static const _key = 'aitutor.parent.selected-child';
  final SharedPreferencesAsync Function() _create;
  late final SharedPreferencesAsync _preferences = _create();
  Future<void> _pending = Future.value();

  Future<String?> read() async {
    await _pending;
    try {
      return await _preferences.getString(_key);
    } on Object {
      return null;
    }
  }

  Future<void> write(String id) {
    _pending = _pending.then((_) async {
      try {
        await _preferences.setString(_key, id);
      } on Object {
        // The selection remains available in the current app session.
      }
    });
    return _pending;
  }
}
