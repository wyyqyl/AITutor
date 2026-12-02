import 'package:ai_tutor/core/platform/local_speech.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/practice_sets/data/models/practice_set_models.dart';
import 'package:ai_tutor/features/practice_sets/data/services/exercise_figure.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/practice_contract.dart';

class QuestionFigure extends StatelessWidget {
  const QuestionFigure(this.figure, {super.key, this.hotspots = const []});

  final ExerciseFigure figure;
  final List<List<int>> hotspots;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: context.copy.exerciseDiagram,
    child: CustomPaint(
      size: const Size(120, 120),
      painter: _FigurePainter(
        figure,
        hotspots,
        context.color.onSurface,
        context.color.surface,
      ),
    ),
  );
}

class _FigurePainter extends CustomPainter {
  const _FigurePainter(
    this.figure,
    this.hotspots,
    this.foreground,
    this.background,
  );

  final ExerciseFigure figure;
  final List<List<int>> hotspots;
  final Color foreground, background;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = (Offset.zero & size).deflate(14);
    paintExerciseFigure(canvas, bounds, figure, foreground);
    for (final (index, point) in hotspots.indexed) {
      final center = Offset(
        bounds.left + bounds.width * point[0] / 20,
        bounds.top + bounds.height * point[1] / 20,
      );
      canvas.drawCircle(center, 9, Paint()..color = foreground);
      final number = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: '${index + 1}',
          style: TextStyle(color: background, fontSize: 12),
        ),
      )..layout();
      number.paint(
        canvas,
        center - Offset(number.width / 2, number.height / 2),
      );
      number.dispose();
    }
  }

  @override
  bool shouldRepaint(_FigurePainter old) =>
      old.figure != figure ||
      old.hotspots != hotspots ||
      old.foreground != foreground ||
      old.background != background;
}

class ImageChoices extends StatelessWidget {
  const ImageChoices({
    super.key,
    required this.question,
    required this.selection,
    this.onChanged,
  });

  final PracticeQuestion question;
  final String? selection;
  final ValueChanged<String?>? onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (index, option) in question.choices.indexed)
        ChoiceChip(
          selected: option.id == selection,
          onSelected: onChanged == null
              ? null
              : (selected) => onChanged!.call(selected ? option.id : null),
          label: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              QuestionFigure(question.interaction!.figures[index]),
              Text(option.label),
            ],
          ),
        ),
    ],
  );
}

class TextChoices extends StatelessWidget {
  const TextChoices({
    super.key,
    required this.choices,
    required this.selection,
    this.onChanged,
  });
  final List<AnswerChoice> choices;
  final String? selection;
  final ValueChanged<String?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final selected = (selection ?? '')
        .split(',')
        .where((id) => id.isNotEmpty)
        .toSet();
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final choice in choices)
          FilterChip(
            label: Text(choice.label),
            selected: selected.contains(choice.id),
            onSelected: onChanged == null
                ? null
                : (checked) {
                    final next = {...selected};
                    if (checked) {
                      next.add(choice.id);
                    } else {
                      next.remove(choice.id);
                    }
                    onChanged!(next.isEmpty ? null : next.join(','));
                  },
          ),
      ],
    );
  }
}

class PlotAnswer extends HookWidget {
  const PlotAnswer({
    super.key,
    required this.grid,
    this.response,
    this.onChanged,
  });

  final List<int> grid;
  final String? response;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final copy = context.copy;
    final points = useState({
      for (final value in (response ?? '').split(';'))
        if (value.isNotEmpty) value,
    });
    final horizontal = useTextEditingController();
    final vertical = useTextEditingController();
    void toggle(int x, int y) {
      if (onChanged == null || x < 0 || x > grid[0] || y < 0 || y > grid[1]) {
        return;
      }
      final next = {...points.value};
      final key = '$x,$y';
      if (!next.remove(key) && next.length < 8) next.add(key);
      points.value = next;
      onChanged!(next.join(';'));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: AspectRatio(
            aspectRatio: 1.25,
            child: LayoutBuilder(
              builder: (context, size) {
                const inset = 18.0;
                return GestureDetector(
                  onTapDown: onChanged == null
                      ? null
                      : (tap) => toggle(
                          ((tap.localPosition.dx - inset) /
                                  (size.maxWidth - inset * 2) *
                                  grid[0])
                              .round(),
                          ((size.maxHeight - inset - tap.localPosition.dy) /
                                  (size.maxHeight - inset * 2) *
                                  grid[1])
                              .round(),
                        ),
                  child: CustomPaint(
                    painter: _GridPainter(
                      grid,
                      points.value,
                      context.color.onSurface,
                      context.color.outlineVariant,
                      context.color.primary,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        if (points.value.isNotEmpty)
          Wrap(
            spacing: 6,
            children: [
              for (final point in points.value)
                InputChip(
                  label: Text('($point)'),
                  onDeleted: onChanged == null
                      ? null
                      : () {
                          final values = point
                              .split(',')
                              .map(int.parse)
                              .toList();
                          toggle(values[0], values[1]);
                        },
                ),
            ],
          ),
        if (onChanged != null)
          Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final (label, controller) in [
                ('x', horizontal),
                ('y', vertical),
              ])
                SizedBox(
                  width: 60,
                  child: TextField(
                    controller: controller,
                    keyboardType: TextInputType.number,
                    maxLength: 2,
                    decoration: InputDecoration(
                      labelText: label,
                      counterText: '',
                    ),
                  ),
                ),
              IconButton(
                tooltip: copy.exerciseAddPoint,
                icon: const Icon(Icons.add_circle_outline),
                onPressed: () {
                  final x = int.tryParse(horizontal.text),
                      y = int.tryParse(vertical.text);
                  if (x != null && y != null) toggle(x, y);
                },
              ),
            ],
          ),
      ],
    );
  }
}

class _GridPainter extends CustomPainter {
  const _GridPainter(this.grid, this.points, this.text, this.lines, this.dot);
  final List<int> grid;
  final Set<String> points;
  final Color text, lines, dot;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = (Offset.zero & size).deflate(18);
    Offset point(int x, int y) => Offset(
      bounds.left + bounds.width * x / grid[0],
      bounds.bottom - bounds.height * y / grid[1],
    );
    final line = Paint()..color = lines;
    for (var x = 0; x <= grid[0]; x++) {
      canvas.drawLine(point(x, 0), point(x, grid[1]), line);
      _label(canvas, '$x', point(x, 0) + const Offset(-3, 3));
    }
    for (var y = 0; y <= grid[1]; y++) {
      canvas.drawLine(point(0, y), point(grid[0], y), line);
      if (y > 0) _label(canvas, '$y', point(0, y) + const Offset(-15, -6));
    }
    for (final value in points) {
      final xy = value.split(',').map(int.parse).toList();
      canvas.drawCircle(point(xy[0], xy[1]), 4.5, Paint()..color = dot);
    }
  }

  void _label(Canvas canvas, String number, Offset position) {
    final label = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: number,
        style: TextStyle(color: text, fontSize: 10),
      ),
    )..layout();
    label.paint(canvas, position);
    label.dispose();
  }

  @override
  bool shouldRepaint(_GridPainter old) =>
      old.points != points ||
      old.grid != grid ||
      old.text != text ||
      old.lines != lines ||
      old.dot != dot;
}

class InkAnswer extends HookWidget {
  const InkAnswer({super.key, this.response, this.onChanged});
  final String? response;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final copy = context.copy;
    final finished = useState(
      (response ?? '').split('|').where((item) => item.isNotEmpty).toList(),
    );
    final stroke = useState('');
    final pointer = useRef<int?>(null);
    void point(Offset position, Size size) {
      String coordinate(double value, double limit) =>
          (value / limit * 31).round().clamp(0, 31).toRadixString(32);
      final xy =
          coordinate(position.dx, size.width) +
          coordinate(position.dy, size.height);
      final used = finished.value.join('|').length + stroke.value.length;
      if (!stroke.value.endsWith(xy) && used + 3 <= 500) stroke.value += xy;
    }

    void save(List<String> strokes) {
      finished.value = strokes;
      stroke.value = '';
      onChanged?.call(strokes.join('|'));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: AspectRatio(
            aspectRatio: 2,
            child: LayoutBuilder(
              builder: (context, size) {
                final surface = Size(size.maxWidth, size.maxHeight);
                return DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.color.surfaceContainerLow,
                    border: Border.all(color: context.color.outlineVariant),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: RawGestureDetector(
                    behavior: HitTestBehavior.opaque,
                    gestures: {
                      if (onChanged != null)
                        EagerGestureRecognizer:
                            GestureRecognizerFactoryWithHandlers<
                              EagerGestureRecognizer
                            >(EagerGestureRecognizer.new, (_) {}),
                    },
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (event) {
                        if (onChanged == null || pointer.value != null) return;
                        pointer.value = event.pointer;
                        point(event.localPosition, surface);
                      },
                      onPointerMove: (event) {
                        if (pointer.value == event.pointer) {
                          point(event.localPosition, surface);
                        }
                      },
                      onPointerUp: (event) {
                        if (pointer.value != event.pointer) return;
                        pointer.value = null;
                        save([
                          ...finished.value,
                          if (stroke.value.isNotEmpty) stroke.value,
                        ]);
                      },
                      onPointerCancel: (event) {
                        if (pointer.value != event.pointer) return;
                        pointer.value = null;
                        stroke.value = '';
                      },
                      child: CustomPaint(
                        painter: _InkPainter([
                          ...finished.value,
                          stroke.value,
                        ], context.color.onSurface),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        if (onChanged != null)
          Row(
            children: [
              IconButton(
                tooltip: copy.exerciseUndoStroke,
                onPressed: finished.value.isEmpty
                    ? null
                    : () => save(
                        finished.value.sublist(0, finished.value.length - 1),
                      ),
                icon: const Icon(Icons.undo),
              ),
              IconButton(
                tooltip: copy.exerciseClearDrawing,
                onPressed: finished.value.isEmpty ? null : () => save([]),
                icon: const Icon(Icons.clear),
              ),
            ],
          ),
      ],
    );
  }
}

class _InkPainter extends CustomPainter {
  const _InkPainter(this.strokes, this.color);
  final List<String> strokes;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    for (final stroke in strokes) {
      Offset? last;
      for (var i = 0; i + 1 < stroke.length; i += 2) {
        final x = int.tryParse(stroke[i], radix: 32),
            y = int.tryParse(stroke[i + 1], radix: 32);
        if (x == null || y == null) continue;
        final point = Offset(
          4 + x * (size.width - 8) / 31,
          4 + y * (size.height - 8) / 31,
        );
        canvas.drawLine(last ?? point, point, paint);
        last = point;
      }
    }
  }

  @override
  bool shouldRepaint(_InkPainter old) =>
      old.strokes != strokes || old.color != color;
}

class SpeechAnswer extends HookWidget {
  const SpeechAnswer({
    super.key,
    required this.language,
    this.response,
    this.onChanged,
  });
  final String language;
  final String? response;
  final ValueChanged<String>? onChanged;
  @override
  Widget build(BuildContext context) {
    const speech = LocalSpeech();
    final copy = context.copy;
    final active = useState(false);
    final message = useState<String?>(null);
    final transcript = useState(response ?? '');
    final locale = switch (language) {
      'zh-HK' => 'zh-HK',
      'zh-Hans' => 'zh-CN',
      _ => 'en-US',
    };
    useEffect(() => speech.cancel, const []);
    Future<void> speak() async {
      if (active.value) {
        speech.stop();
        return;
      }
      active.value = true;
      message.value = null;
      try {
        final available = await speech.available(locale);
        if (!context.mounted) return;
        if (!available) {
          message.value = copy.exerciseSpeechUnavailable;
          return;
        }
        final text = (await speech.listen(locale, 10000)).trim();
        if (!context.mounted) return;
        if (text.isEmpty) {
          message.value = copy.exerciseNoSpeech;
        } else {
          transcript.value = String.fromCharCodes(text.runes.take(500));
          onChanged?.call(transcript.value);
        }
      } on Object {
        if (context.mounted) message.value = copy.exerciseSpeechUnavailable;
      } finally {
        if (context.mounted) active.value = false;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        if (onChanged != null)
          FilledButton.tonalIcon(
            onPressed: speak,
            icon: Icon(active.value ? Icons.stop : Icons.mic_none),
            label: Text(
              active.value ? copy.exerciseStopSpeech : copy.exerciseSpeak,
            ),
          ),
        if (message.value case final text?) Text(text),
        if (transcript.value.isNotEmpty) Text(transcript.value),
      ],
    );
  }
}
