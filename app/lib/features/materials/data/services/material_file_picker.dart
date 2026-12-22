import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as raster;
import 'package:image_picker/image_picker.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'material_file_picker.g.dart';

typedef MaterialFile = ({String name, String mime, Uint8List bytes});

@riverpod
MaterialFilePicker materialFilePicker(Ref ref) => const MaterialFilePicker();

class MaterialFilePicker {
  const MaterialFilePicker();

  static const _photoDecodeSide = 3200;

  static bool get hasPhotoLibrary =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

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
    if (photos) return choosePhotos(count, bytes);
    final files = await openFiles(
      acceptedTypeGroups: [_types(includeText: false)],
    );
    return _selected(files, count, bytes);
  }

  Future<List<MaterialFile>> choosePhotos(int count, int bytes) async {
    if (!hasPhotoLibrary) {
      final files = await openFiles(acceptedTypeGroups: const [_photos]);
      return _selected(files, count, bytes);
    }
    if (count == 1) {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false,
      );
      return _selected([?file], count, bytes, photos: true);
    }
    final files = await ImagePicker().pickMultiImage(
      limit: count,
      maxWidth: _photoDecodeSide.toDouble(),
      maxHeight: _photoDecodeSide.toDouble(),
      requestFullMetadata: false,
    );
    return _selected(files, count, bytes, photos: true);
  }

  Future<List<MaterialFile>> _selected(
    List<XFile> files,
    int count,
    int bytes, {
    bool photos = false,
  }) async {
    if (files.length > count) {
      throw const IdentityFailure('EXERCISE_ATTACHMENT_LIMIT');
    }
    final result = <MaterialFile>[];
    for (final file in files) {
      final attachment = photos
          ? await readPhoto(file, limit: bytes)
          : await _material(file, limit: bytes);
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
    final extension = name.split('.').last.toLowerCase();
    if (const ['jpg', 'jpeg', 'png'].contains(extension)) {
      return readPhoto(file, limit: limit);
    }
    final mime = switch (extension) {
      'pdf' => 'application/pdf',
      'txt' => 'text/plain',
      _ => throw const IdentityFailure('UNSUPPORTED_FILE'),
    };
    final size = await file.length();
    if (size > limit || (mime == 'text/plain' && size > 64 * 1024)) {
      throw _sizeFailure(limit);
    }
    return (name: name, mime: mime, bytes: await file.readAsBytes());
  }

  static Future<MaterialFile> readPhoto(
    XFile file, {
    required int limit,
  }) async {
    if (limit <= 0) throw _sizeFailure(limit);
    final Uint8List? bytes;
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(
        await file.readAsBytes(),
      );
      final codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (width, height) {
          if (math.max(width, height) <= _photoDecodeSide) {
            return const ui.TargetImageSize();
          }
          return width >= height
              ? const ui.TargetImageSize(width: _photoDecodeSide)
              : const ui.TargetImageSize(height: _photoDecodeSide);
        },
      );
      try {
        final image = (await codec.getNextFrame()).image;
        try {
          final rgba = await image.toByteData(
            format: ui.ImageByteFormat.rawStraightRgba,
          );
          if (rgba == null) throw const IdentityFailure('UNSUPPORTED_FILE');
          bytes = await compute(_encodePhoto, (
            rgba: rgba,
            width: image.width,
            height: image.height,
            limit: limit,
          ));
        } finally {
          image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } on Exception {
      throw const IdentityFailure('UNSUPPORTED_FILE');
    }
    if (bytes == null) throw _sizeFailure(limit);
    final name = file.name.replaceFirst(RegExp(r'\.[^.]+$'), '');
    return (name: '$name.jpg', mime: 'image/jpeg', bytes: bytes);
  }

  Future<MaterialFile?> captureExerciseSource({required int limit}) async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: _photoDecodeSide.toDouble(),
      maxHeight: _photoDecodeSide.toDouble(),
    );
    return file == null ? null : readPhoto(file, limit: limit);
  }

  Future<Uint8List?> choosePhoto() async {
    final files = await choosePhotos(1, 25 * 1024 * 1024);
    return files.singleOrNull?.bytes;
  }
}

IdentityFailure _sizeFailure(int limit) => IdentityFailure(
  limit <= 8 * 1024 * 1024 ? 'EXERCISE_ATTACHMENT_LIMIT' : 'FILE_TOO_LARGE',
);

Uint8List? _encodePhoto(
  ({ByteData rgba, int width, int height, int limit}) photo,
) {
  var image = raster.Image.fromBytes(
    width: photo.width,
    height: photo.height,
    bytes: photo.rgba.buffer,
    bytesOffset: photo.rgba.offsetInBytes,
    order: raster.ChannelOrder.rgba,
  );
  while (true) {
    final bytes = raster.encodeJpg(image, quality: 88);
    if (bytes.length <= photo.limit) return bytes;
    final longest = math.max(image.width, image.height);
    if (longest <= 640) return null;
    final next = math.max(640, (longest * .75).round());
    image = raster.copyResize(
      image,
      width: image.width >= image.height ? next : null,
      height: image.width < image.height ? next : null,
      interpolation: raster.Interpolation.average,
    );
  }
}
