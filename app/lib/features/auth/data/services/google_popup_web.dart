import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('window')
external JSObject get _window;

JSObject get _sessionStorage => _window.getProperty('sessionStorage'.toJS);

String? get rememberedGoogleApp => _sessionStorage
    .callMethod<JSString?>('getItem'.toJS, 'ai-tutor-google-app'.toJS)
    ?.toDart;

set rememberedGoogleApp(String? name) {
  if (name == null) {
    _sessionStorage.callMethod<JSAny?>(
      'removeItem'.toJS,
      'ai-tutor-google-app'.toJS,
    );
  } else {
    _sessionStorage.callMethod<JSAny?>(
      'setItem'.toJS,
      'ai-tutor-google-app'.toJS,
      name.toJS,
    );
  }
}

final _popups = <String, GooglePopup>{};
final _openKey = 'open'.toJS;
JSFunction? _originalOpen;
JSFunction? _trackedOpen;

class GooglePopup {
  GooglePopup(this._appName, this._handler) {
    _popups[_appName] = this;
    _trackFirebasePopups();
  }

  final String _appName;
  final Uri _handler;
  JSObject? _popup;

  bool cancelled = false;

  void cancel() {
    cancelled = true;
    _popup?.callMethod<JSAny?>('close'.toJS);
  }

  void dispose() {
    if (_popups.remove(_appName) == null || _popups.isNotEmpty) return;
    if (_window.getProperty<JSFunction>(_openKey) == _trackedOpen) {
      _window.setProperty(_openKey, _originalOpen!);
    }
    _originalOpen = null;
    _trackedOpen = null;
  }
}

// FlutterFire owns the sign-in flow. Capture only the matching Firebase OAuth
// window so Cancel can close it, then restore the browser's open function.
void _trackFirebasePopups() {
  if (_originalOpen != null) return;
  final original = _window.getProperty<JSFunction>(_openKey);
  _originalOpen = original;
  _trackedOpen = ((JSAny? url, JSAny? target, JSAny? features) {
    final uri = url.isA<JSString>()
        ? Uri.tryParse((url as JSString).toDart)
        : null;
    final attempt = uri != null && uri.hasAuthority
        ? _popups[uri.queryParameters['appName']]
        : null;
    final popup = original.callAsFunction(_window, url, target, features);
    if (attempt != null &&
        uri!.origin == attempt._handler.origin &&
        uri.path == attempt._handler.path &&
        uri.queryParameters['providerId'] == 'google.com') {
      attempt._popup = popup as JSObject?;
      attempt.dispose();
      if (attempt.cancelled) attempt.cancel();
    }
    return popup;
  }).toJS;
  _window.setProperty(_openKey, _trackedOpen!);
}
