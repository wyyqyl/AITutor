import 'dart:typed_data';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:file_selector/file_selector.dart';
import 'package:image_picker/image_picker.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'material_file_picker.g.dart';

typedef MaterialFile = ({String name, String mime, Uint8List bytes});

@riverpod
MaterialFilePicker materialFilePicker(Ref ref) => const MaterialFilePicker();

class MaterialFilePicker {
  const MaterialFilePicker();

  Future<MaterialFile?> chooseMaterial() async {
    final file = await openFile(
      acceptedTypeGroups: [_types(includeText: false)],
    );
    return file == null ? null : _material(file, limit: 25 * 1024 * 1024);
  }

  Future<List<MaterialFile>> chooseExerciseSources(int count, int bytes) async {
    final files = await openFiles(
      acceptedTypeGroups: [_types(includeText: true)],
    );
    return _selected(files, count, bytes);
  }

  Future<List<MaterialFile>> chooseTutorSources(
    int count,
    int bytes, {
    required bool photos,
  }) async {
    final files = await openFiles(
      acceptedTypeGroups: [photos ? _photos : _types(includeText: false)],
    );
    return _selected(files, count, bytes);
  }

  Future<List<MaterialFile>> _selected(
    List<XFile> files,
    int count,
    int bytes,
  ) async {
    if (files.length > count) {
      throw const IdentityFailure('EXERCISE_ATTACHMENT_LIMIT');
    }
    final result = <MaterialFile>[];
    for (final file in files) {
      final attachment = await _material(file, limit: bytes);
      bytes -= attachment.bytes.length;
      result.add(attachment);
    }
    return result;
  }

  static const _photos = XTypeGroup(
    label: 'PNG / JPEG',
    extensions: ['png', 'jpg', 'jpeg'],
    uniformTypeIdentifiers: ['public.png', 'public.jpeg'],
    mimeTypes: ['image/png', 'image/jpeg'],
  );

  XTypeGroup _types({required bool includeText}) => XTypeGroup(
    label: includeText ? 'PDF / PNG / JPEG / TXT' : 'PDF / PNG / JPEG',
    extensions: ['pdf', 'png', 'jpg', 'jpeg', if (includeText) 'txt'],
    uniformTypeIdentifiers: [
      'com.adobe.pdf',
      'public.png',
      'public.jpeg',
      if (includeText) 'public.plain-text',
    ],
    mimeTypes: [
      'application/pdf',
      'image/png',
      'image/jpeg',
      if (includeText) 'text/plain',
    ],
  );

  Future<MaterialFile> _material(XFile file, {required int limit}) async {
    final name = file.name;
    final mime = switch (name.split('.').last.toLowerCase()) {
      'pdf' => 'application/pdf',
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'txt' => 'text/plain',
      _ => throw const IdentityFailure('UNSUPPORTED_FILE'),
    };
    final size = await file.length();
    if (size > limit || (mime == 'text/plain' && size > 64 * 1024)) {
      throw IdentityFailure(
        limit <= 8 * 1024 * 1024
            ? 'EXERCISE_ATTACHMENT_LIMIT'
            : 'FILE_TOO_LARGE',
      );
    }
    return (name: name, mime: mime, bytes: await file.readAsBytes());
  }

  Future<MaterialFile?> captureExerciseSource() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 2200,
      maxHeight: 2200,
      imageQuality: 90,
    );
    if (file == null) return null;
    if (await file.length() > 8 * 1024 * 1024) {
      throw const IdentityFailure('EXERCISE_ATTACHMENT_LIMIT');
    }
    final bytes = await file.readAsBytes();
    if (bytes.length < 8) throw const IdentityFailure('UNSUPPORTED_FILE');
    final mime = bytes[0] == 0x89 && bytes[1] == 0x50
        ? 'image/png'
        : 'image/jpeg';
    return (name: file.name, mime: mime, bytes: bytes);
  }

  Future<Uint8List?> choosePhoto() async {
    final file = await openFile(acceptedTypeGroups: const [_photos]);
    if (file == null) return null;
    return _read(file);
  }

  Future<Uint8List> _read(XFile file, {int limit = 25 * 1024 * 1024}) async {
    if (await file.length() > limit) {
      throw const IdentityFailure('FILE_TOO_LARGE');
    }
    return file.readAsBytes();
  }
}
