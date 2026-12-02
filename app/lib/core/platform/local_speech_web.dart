import 'dart:js_interop';

@JS('aiTutorSpeech.available')
external JSPromise<JSBoolean> _available(String locale);
@JS('aiTutorSpeech.listen')
external JSPromise<JSString> _listen(String locale, int millis);
@JS('aiTutorSpeech.speak')
external bool _speak(String text, String locale);
@JS('aiTutorSpeech.stop')
external void _stop();
@JS('aiTutorSpeech.cancel')
external void _cancel();
@JS('aiTutorSpeech.stopSpeaking')
external void _stopSpeaking();

class LocalSpeech {
  const LocalSpeech();
  Future<bool> available(String locale) async =>
      (await _available(locale).toDart).toDart;
  Future<String> listen(String locale, int millis) async =>
      (await _listen(locale, millis).toDart).toDart;
  Future<bool> speak(String text, String locale) async => _speak(text, locale);
  void stop() => _stop();
  void cancel() => _cancel();
  void stopSpeaking() => _stopSpeaking();
}
