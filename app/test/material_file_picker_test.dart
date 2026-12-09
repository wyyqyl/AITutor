import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/features/materials/data/services/material_file_picker.dart';
// ignore: depend_on_referenced_packages
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as raster;
// ignore: depend_on_referenced_packages
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

class _Gallery extends ImagePickerPlatform {
  List<XFile> files = [];
  MultiImagePickerOptions? requested;
  ImageSource? singleSource;

  @override
  Future<List<XFile>> getMultiImageWithOptions({
    MultiImagePickerOptions options = const MultiImagePickerOptions(),
  }) async {
    requested = options;
    return files;
  }

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    singleSource = source;
    return files.singleOrNull;
  }
}

class _Documents extends FileSelectorPlatform {
  List<XFile> files = [];
  XTypeGroup? filter;

  @override
  Future<List<XFile>> openFiles({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async {
    filter = acceptedTypeGroups?.single;
    return files;
  }
}

void main() {
  const picker = MaterialFilePicker();
  late _Gallery gallery;
  late _Documents documents;

  setUp(() {
    final originalGallery = ImagePickerPlatform.instance;
    final originalDocuments = FileSelectorPlatform.instance;
    ImagePickerPlatform.instance = gallery = _Gallery();
    FileSelectorPlatform.instance = documents = _Documents();
    addTearDown(() {
      ImagePickerPlatform.instance = originalGallery;
      FileSelectorPlatform.instance = originalDocuments;
      debugDefaultTargetPlatformOverride = null;
    });
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    test(
      '$platform routes Tutor documents and gallery photos separately',
      () async {
        debugDefaultTargetPlatformOverride = platform;
        final jpeg = raster.encodeJpg(raster.Image(width: 4, height: 4));
        gallery.files = [XFile.fromData(jpeg, path: 'Worksheet.heic')];

        final photos = await picker.chooseTutorSources(4, 4096, photos: true);
        expect(photos.single.name, 'Worksheet.jpg');
        expect(photos.single.mime, 'image/jpeg');
        expect(raster.decodeJpg(photos.single.bytes)?.width, 4);
        expect(gallery.requested?.limit, 4);
        expect(gallery.requested?.imageOptions.requestFullMetadata, isFalse);
        expect(documents.filter, isNull);

        await picker.chooseTutorSources(4, jpeg.length, photos: false);
        expect(documents.filter?.extensions, contains('pdf'));
      },
    );
  }

  test('gallery cancellation and aggregate attachment limits', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(await picker.choosePhotos(1, 1024), isEmpty);
    expect(gallery.singleSource, ImageSource.gallery);

    final png = raster.encodePng(raster.Image(width: 4, height: 4));
    final file = XFile.fromData(png, path: 'Worksheet.png');
    gallery.files = [file];
    final compressed = (await picker.choosePhotos(1, 4096)).single;
    gallery.files = [file, file];
    await expectLater(
      picker.choosePhotos(2, compressed.bytes.length * 2 - 1),
      throwsA(
        isA<IdentityFailure>().having(
          (error) => error.code,
          'code',
          'EXERCISE_ATTACHMENT_LIMIT',
        ),
      ),
    );
  });

  test(
    'exercise photo files can exceed the upload budget before compression',
    () async {
      const budget = 8 * 1024 * 1024;
      final png = raster.encodePng(
        raster.Image(width: 1700, height: 1700),
        level: 0,
      );
      expect(png.length, greaterThan(budget));
      documents.files = [
        XFile.fromData(png, path: 'Reference.png', name: 'Reference.png'),
      ];

      final photo = (await picker.chooseExerciseSources(1, budget)).single;
      expect(photo.name, 'Reference.jpg');
      expect(photo.mime, 'image/jpeg');
      expect(photo.bytes.length, lessThan(budget));
      expect(raster.decodeJpg(photo.bytes)?.width, 1700);

      final smallerBudget = photo.bytes.length ~/ 2;
      final resized = (await picker.chooseExerciseSources(
        1,
        smallerBudget,
      )).single;
      expect(resized.bytes.length, lessThanOrEqualTo(smallerBudget));
      expect(raster.decodeJpg(resized.bytes)!.width, lessThan(1700));
    },
  );

  test(
    'desktop photo selection keeps the image-filtered file dialog',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await picker.chooseTutorSources(4, 1024, photos: true);
      expect(documents.filter?.extensions, ['png', 'jpg', 'jpeg']);
      expect(gallery.requested, isNull);
    },
  );
}
