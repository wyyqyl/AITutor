import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';

bool get canSaveDownload =>
    kIsWeb ||
    switch (defaultTargetPlatform) {
      TargetPlatform.linux ||
      TargetPlatform.macOS ||
      TargetPlatform.windows => true,
      _ => false,
    };

Future<void> saveDownload(String name, Uint8List bytes, String mime) async {
  final file = XFile.fromData(bytes, mimeType: mime, name: name);
  if (kIsWeb) {
    await file.saveTo(name);
    return;
  }
  final destination = await getSaveLocation(suggestedName: name);
  if (destination != null) await file.saveTo(destination.path);
}
