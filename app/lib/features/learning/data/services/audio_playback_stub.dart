import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:ai_tutor/core/platform/device_audio.dart';

class AudioPlayback {
  bool get supported => Platform.isAndroid || Platform.isIOS;
  Object? _playing;

  Future<void> play(
    Uint8List bytes, {
    double rate = 1,
    String mediaType = 'audio/wav',
  }) async {
    final playback = Object();
    _playing = playback;
    try {
      final arguments = rate == 1 ? bytes : {'bytes': bytes, 'rate': rate};
      if (await deviceAudioCall<bool>('playWave', arguments) != true) {
        throw StateError('Audio playback failed');
      }
    } finally {
      if (identical(_playing, playback)) _playing = null;
    }
  }

  void stop() {
    if (_playing != null) unawaited(deviceAudioCall<void>('stopWave'));
  }
}
