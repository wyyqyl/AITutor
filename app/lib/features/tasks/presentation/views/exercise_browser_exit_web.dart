import 'dart:js_interop';

@JS('window')
external _Window get _window;

extension type _Window(JSObject object) implements JSObject {
  external void addEventListener(JSString type, JSFunction listener);
  external void removeEventListener(JSString type, JSFunction listener);
}

extension type _BeforeUnloadEvent(JSObject object) implements JSObject {
  external void preventDefault();
  external set returnValue(JSString value);
}

void Function() warnBeforeBrowserExit(bool Function() hasChanges) {
  final listener = ((_BeforeUnloadEvent event) {
    if (!hasChanges()) return;
    event.preventDefault();
    event.returnValue = ''.toJS;
  }).toJS;
  final type = 'beforeunload'.toJS;
  _window.addEventListener(type, listener);
  return () => _window.removeEventListener(type, listener);
}
