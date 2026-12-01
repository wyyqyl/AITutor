import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const deviceAudio = MethodChannel('bid.stephen.aitutor/device_audio');

bool get deviceAudioSupported =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

Future<T?> deviceAudioCall<T>(String method, [Object? arguments]) async {
  if (!deviceAudioSupported) return null;
  try {
    return await deviceAudio.invokeMethod<T>(method, arguments);
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}
