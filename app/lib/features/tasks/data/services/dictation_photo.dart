import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:image/image.dart' as raster;

typedef DictationPhoto = ({raster.Image image, Uint8List preview});

DictationPhoto? prepareDictationPhoto(Uint8List bytes) {
  final decoder = raster.findDecoderForData(bytes);
  final info = decoder?.startDecode(bytes);
  if (info == null || info.width * info.height > 50 * 1000 * 1000) return null;
  final frame = decoder!.decodeFrame(0);
  if (frame == null) return null;
  final oriented = raster.bakeOrientation(frame);
  if (oriented.width < 2 || oriented.height < 2) return null;
  final image = _resize(oriented, 2400);
  return (image: image, preview: raster.encodeJpg(_resize(image, 1200)));
}

raster.Image _resize(raster.Image image, int longestSide) {
  if (math.max(image.width, image.height) <= longestSide) return image;
  final landscape = image.width >= image.height;
  return raster.copyResize(
    image,
    width: landscape ? longestSide : null,
    height: landscape ? null : longestSide,
    interpolation: raster.Interpolation.average,
  );
}

bool validDictationCrop(List<Offset> corners) {
  if (corners.length != 4 ||
      corners.any((p) => !(p.dx >= 0 && p.dx <= 1 && p.dy >= 0 && p.dy <= 1))) {
    return false;
  }
  for (var i = 0; i < corners.length; i++) {
    final edge = corners[(i + 1) % 4] - corners[i];
    final next = corners[(i + 2) % 4] - corners[(i + 1) % 4];
    if (edge.dx * next.dy - edge.dy * next.dx <= .001) return false;
  }
  return true;
}

Uint8List cropDictationPhoto((raster.Image, List<Offset>) selection) {
  final (source, corners) = selection;
  if (!validDictationCrop(corners)) throw ArgumentError('Invalid crop');
  final [topLeft, topRight, bottomRight, bottomLeft] = [
    for (final point in corners)
      raster.Point(
        point.dx * (source.width - 1),
        point.dy * (source.height - 1),
      ),
  ];
  double length(raster.Point a, raster.Point b) =>
      Offset((a.x - b.x).toDouble(), (a.y - b.y).toDouble()).distance;
  final width = math.max(
    length(topLeft, topRight),
    length(bottomLeft, bottomRight),
  );
  final height = math.max(
    length(topLeft, bottomLeft),
    length(topRight, bottomRight),
  );
  final output = raster.Image(
    width: math.max(2, width.round() + 1),
    height: math.max(2, height.round() + 1),
  );
  raster.copyRectify(
    source,
    topLeft: topLeft,
    topRight: topRight,
    bottomLeft: bottomLeft,
    bottomRight: bottomRight,
    toImage: output,
  );
  return raster.encodeJpg(output, quality: 92);
}
