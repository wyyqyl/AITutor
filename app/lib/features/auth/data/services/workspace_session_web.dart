import 'dart:js_interop';

import 'package:ai_tutor/core/api/api_transport.dart';

@JS('window.localStorage')
external _Storage get _storage;

extension type _Storage(JSObject object) implements JSObject {
  external String? getItem(String key);
  external void setItem(String key, String value);
  external void removeItem(String key);
}

@JS('window.addEventListener')
external void _listen(String type, JSFunction listener);

@JS('window.location.reload')
external void _reload();

extension type _StorageEvent(JSObject object) implements JSObject {
  external String? get key;
  external String? get oldValue;
}

class WorkspaceSession {
  static const _key = 'aitutor.workspace-session';
  String? _active;

  WorkspaceSession() {
    // Close parent pages when another tab switches back to a child.
    _listen(
      'storage',
      ((_StorageEvent event) {
        if (_active != null && event.key == _key && event.oldValue == _active) {
          _reload();
        }
      }).toJS,
    );
  }

  String? get id {
    try {
      return _active = _storage.getItem(_key);
    } catch (_) {
      return null;
    }
  }

  String create() => newRequestKey();

  void save(String id) {
    try {
      _storage.setItem(_key, id);
      _active = id;
    } catch (_) {
      // The PIN still works in memory when browser storage is blocked.
    }
  }

  void clear() {
    try {
      if (_active != null && _storage.getItem(_key) == _active) {
        _storage.removeItem(_key);
      }
    } catch (_) {
      // Storage is unavailable.
    }
    _active = null;
  }
}
