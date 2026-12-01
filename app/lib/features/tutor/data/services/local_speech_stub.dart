import 'dart:async';

import 'package:ai_tutor/core/platform/device_audio.dart';

class LocalSpeech {
  const LocalSpeech();
  Future<bool> available(String locale) async =>
      await deviceAudioCall<bool>('available', locale) ?? false;
  Future<String> listen(String locale, int millis) async =>
      await deviceAudioCall<String>('listen', {
        'locale': locale,
        'millis': millis,
      }) ??
      '';
  Future<bool> speak(String text, String locale) async =>
      await deviceAudioCall<bool>('speak', {'locale': locale, 'text': text}) ??
      false;
  void stop() => unawaited(deviceAudioCall<void>('stop'));
  void cancel() => unawaited(deviceAudioCall<void>('cancel'));
  void stopSpeaking() => unawaited(deviceAudioCall<void>('stopSpeaking'));
}
