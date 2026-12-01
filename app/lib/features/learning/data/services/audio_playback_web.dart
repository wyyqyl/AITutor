import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

@JS('Audio')
extension type _BrowserAudio._(JSObject _) implements JSObject {
  external _BrowserAudio(String source);
  external JSPromise<JSAny?> play();
  external void pause();
  external set playbackRate(double rate);
  external set onended(JSFunction? callback);
  external set onerror(JSFunction? callback);
}

class AudioPlayback {
  _BrowserAudio? _media;
  Completer<bool>? _ended;

  bool get supported => true;

  Future<void> play(
    Uint8List bytes, {
    double rate = 1,
    String mediaType = 'audio/wav',
  }) async {
    stop();
    final media = _BrowserAudio('data:$mediaType;base64,${base64Encode(bytes)}')
      ..playbackRate = rate;
    final ended = Completer<bool>();
    _media = media;
    _ended = ended;
    media.onended = (() => ended.complete(true)).toJS;
    media.onerror = (() {
      if (!ended.isCompleted) ended.complete(false);
    }).toJS;
    try {
      await media.play().toDart;
      if (!await ended.future) throw StateError('Audio playback failed');
    } finally {
      if (identical(ended, _ended)) stop();
    }
  }

  void stop() {
    final media = _media;
    if (media == null) return;
    media.onended = null;
    media.onerror = null;
    media.pause();
    _media = null;
    final ended = _ended!;
    if (!ended.isCompleted) ended.complete(true);
    _ended = null;
  }
}
