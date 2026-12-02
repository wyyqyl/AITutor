import 'dart:ui' as ui;

import '../models/practice_set_models.dart';

void paintExerciseFigure(
  ui.Canvas canvas,
  ui.Rect bounds,
  ExerciseFigure figure,
  ui.Color color,
) {
  final paint = ui.Paint()
    ..color = color
    ..style = ui.PaintingStyle.stroke
    ..strokeJoin = ui.StrokeJoin.round
    ..strokeCap = ui.StrokeCap.round
    ..strokeWidth = 2;
  for (final points in figure.paths) {
    final path = ui.Path();
    for (final (index, point) in points.indexed) {
      final x = bounds.left + point[0] * bounds.width / 20;
      final y = bounds.top + point[1] * bounds.height / 20;
      if (index == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, paint);
  }
}
