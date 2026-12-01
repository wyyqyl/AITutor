import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:image/image.dart' as raster;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pdf;

enum DictationGrid { square, rice, nine }

class DictationPaper {
  DictationPaper({
    required this.title,
    required List<String> words,
    required this.columns,
    required this.grayCount,
    this.format = PdfPageFormat.a4,
    this.grid = DictationGrid.square,
  }) : assert(columns >= 4 && columns <= 20),
       _characters = [
         for (final word in words)
           for (final match in _printable.allMatches(word)) match[0]!,
       ];

  static final _printable = RegExp(r'[\p{L}\p{N}]', unicode: true);
  static const _margin = 20.0;
  final String title;
  final int grayCount;
  final int columns;
  final PdfPageFormat format;
  final DictationGrid grid;
  final List<String> _characters;

  double get _square => (format.width - 2 * _margin) / (columns * 1.25 - .25);
  double get _gap => _square / 4;
  double get _stride => _square + _gap;
  int get _rows => ((format.height - 2 * _margin + _gap) / _stride).floor();
  int get pageCount => (_characters.length / _rows).ceil();

  Future<Uint8List> renderPage(int index, {bool jpeg = false}) async {
    const scale = 2.5;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(scale);
    canvas.drawColor(const Color(0xffffffff), BlendMode.src);
    final gridWidth = format.width - 2 * _margin;
    final border = Paint()
      ..color = const Color(0xffb94b42)
      ..strokeWidth = .55
      ..style = PaintingStyle.stroke;
    final guide = Paint()
      ..color = const Color(0xffca6c64)
      ..strokeWidth = .45;
    final start = index * _rows;
    final count = math.min(_characters.length - start, _rows);
    for (var row = 0; row < count; row++) {
      final y = _margin + row * _stride;
      for (var col = 0; col < columns; col++) {
        final x = _margin + col * _stride;
        final cell = Rect.fromLTWH(x, y, _square, _square);
        canvas.drawRect(cell, border);
        for (final fraction
            in grid == DictationGrid.nine ? [1 / 3, 2 / 3] : [.5]) {
          final offset = _square * fraction;
          _dash(
            canvas,
            Offset(x, y + offset),
            Offset(cell.right, y + offset),
            guide,
          );
          _dash(
            canvas,
            Offset(x + offset, y),
            Offset(x + offset, cell.bottom),
            guide,
          );
        }
        if (grid == DictationGrid.rice) {
          _dash(canvas, cell.topLeft, cell.bottomRight, guide);
          _dash(canvas, cell.topRight, cell.bottomLeft, guide);
        }
        if (col <= grayCount) {
          _text(
            canvas,
            _characters[start + row],
            cell,
            _square * .8,
            color: col == 0 ? const Color(0xff161616) : const Color(0xffa8a8a8),
          );
        }
      }
    }
    if (pageCount > 1) {
      _text(
        canvas,
        '${index + 1} / $pageCount',
        Rect.fromLTWH(_margin, format.height - 15, gridWidth, 9),
        9,
        color: const Color(0xff565656),
      );
    }

    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(
        (format.width * scale).ceil(),
        (format.height * scale).ceil(),
      );
      try {
        if (jpeg) {
          final pixels = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          return raster.encodeJpg(
            raster.Image.fromBytes(
              width: image.width,
              height: image.height,
              bytes: pixels.buffer,
              bytesOffset: pixels.offsetInBytes,
              numChannels: 4,
            ),
            quality: 95,
          );
        }
        final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        return bytes.buffer.asUint8List(
          bytes.offsetInBytes,
          bytes.lengthInBytes,
        );
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  void _dash(Canvas canvas, Offset from, Offset to, Paint paint) {
    final length = (to - from).distance;
    for (var dash = 1.5; dash < length - 1; dash += 5) {
      canvas.drawLine(
        Offset.lerp(from, to, dash / length)!,
        Offset.lerp(from, to, math.min(dash + 2.5, length - 1) / length)!,
        paint,
      );
    }
  }

  void _text(
    Canvas canvas,
    String text,
    Rect cell,
    double size, {
    required Color color,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: size,
          fontFamily: 'FreeHKKai',
          height: 1,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
      textAlign: TextAlign.center,
      maxLines: 1,
    )..layout(minWidth: cell.width, maxWidth: cell.width);
    painter.paint(
      canvas,
      cell.topLeft.translate(0, (cell.height - painter.height) / 2),
    );
    painter.dispose();
  }

  Future<Uint8List> export() async {
    final document = pdf.Document(title: title);
    for (var index = 0; index < pageCount; index++) {
      final image = pdf.MemoryImage(await renderPage(index, jpeg: true));
      document.addPage(
        pdf.Page(
          pageFormat: format,
          margin: pdf.EdgeInsets.zero,
          build: (_) => pdf.Image(image, fit: pdf.BoxFit.fill),
        ),
      );
    }
    return document.save();
  }
}
