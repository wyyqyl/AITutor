import 'dart:async';
import 'dart:math' as math;

import 'package:ai_tutor/core/ui/design.dart';
import 'package:flutter/gestures.dart'
    show EagerGestureRecognizer, PointerDownEvent, kPrimaryButton;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_parsing/path_parsing.dart';

import '../../data/repositories/stroke_repository.dart';

class StrokeOrderPanel extends ConsumerStatefulWidget {
  const StrokeOrderPanel({
    super.key,
    required this.word,
    required this.showLoading,
    required this.pronounce,
  });
  final String word;
  final bool showLoading;
  final Future<bool> Function(String, String, String) pronounce;

  @override
  ConsumerState<StrokeOrderPanel> createState() => _StrokeOrderPanelState();
}

class _StrokeOrderPanelState extends ConsumerState<StrokeOrderPanel> {
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final characters = widget.word.runes
        .where((code) => code >= 0x3400 && code <= 0x9fff)
        .map(String.fromCharCode)
        .toSet();
    if (characters.isEmpty) return const SizedBox.shrink();
    final character = _selected ?? characters.first;
    final data = ref.watch(characterStrokesProvider(character));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Panel(
          child: Semantics(
            label: c.dictationCharacters,
            container: true,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final letter in characters)
                  ChoiceChip(
                    label: Text(
                      letter,
                      style: chineseDictationStyle(context.type.titleMedium),
                    ),
                    showCheckmark: false,
                    selected: letter == character,
                    onSelected: (_) => setState(() => _selected = letter),
                  ),
              ],
            ),
          ),
        ),
        Panel(
          child: data.when(
            loading: () => widget.showLoading
                ? const LoadingSkeleton.media()
                : const SizedBox.shrink(),
            error: (_, _) => Text(c.dictationStrokeUnavailable(character)),
            data: (order) => order == null
                ? Text(c.dictationStrokeUnavailable(character))
                : _StrokePreview(
                    key: ValueKey(character),
                    order: order,
                    character: character,
                    word: widget.word,
                    pronounce: widget.pronounce,
                  ),
          ),
        ),
      ],
    );
  }
}

class _StrokePreview extends StatefulWidget {
  const _StrokePreview({
    super.key,
    required this.order,
    required this.character,
    required this.word,
    required this.pronounce,
  });
  final StrokeOrder order;
  final String character;
  final String word;
  final Future<bool> Function(String, String, String) pronounce;

  @override
  State<_StrokePreview> createState() => _StrokePreviewState();
}

enum _Grid { blank, square, rice, nine }

class _StrokePreviewState extends State<_StrokePreview> {
  late final _paths = widget.order.outlines.map((outline) {
    final shape = _OutlinePath();
    writeSvgPathDataToPath(outline, shape);
    return shape.path;
  }).toList();
  final _ink = <Path>[];
  final _inkChanges = ValueNotifier(0);
  Path? _activeStroke;
  int? _drawingPointer;
  int _inkPoints = 0;
  Timer? _timer;
  late int _step = _paths.length;
  bool _tracing = false;
  _Grid _grid = _Grid.blank;

  @override
  void dispose() {
    _timer?.cancel();
    _inkChanges.dispose();
    super.dispose();
  }

  void _pause() {
    _timer?.cancel();
    setState(() => _timer = null);
  }

  void _clearInk() {
    _drawingPointer = null;
    _activeStroke = null;
    _inkPoints = 0;
    _ink.clear();
    _inkChanges.value++;
  }

  void _trace() {
    _clearInk();
    if (_tracing) return;
    _timer?.cancel();
    setState(() {
      _timer = null;
      _tracing = true;
      _step = 0;
    });
  }

  void _stop() {
    _timer?.cancel();
    _clearInk();
    setState(() {
      _timer = null;
      _tracing = false;
      _step = _paths.length;
    });
  }

  void _play() {
    _clearInk();
    setState(() {
      if (_step == _paths.length || _tracing) _step = 1;
      _tracing = false;
      _timer = Timer.periodic(const Duration(milliseconds: 550), (timer) {
        setState(() {
          if (_step < _paths.length) _step++;
          if (_step == _paths.length) {
            timer.cancel();
            _timer = null;
          }
        });
      });
    });
  }

  void _beginInk(PointerDownEvent event, double size) {
    if (_drawingPointer != null ||
        (event.buttons & kPrimaryButton) == 0 ||
        _inkPoints >= 4000) {
      return;
    }
    _drawingPointer = event.pointer;
    final point = event.localPosition / size;
    final stroke = Path()
      ..moveTo(point.dx, point.dy)
      ..lineTo(point.dx + 0.0001, point.dy);
    _ink.add(stroke);
    _activeStroke = stroke;
    _inkPoints++;
    _inkChanges.value++;
  }

  void _endInk(int pointer) {
    if (_drawingPointer != pointer) return;
    _drawingPointer = null;
    _activeStroke = null;
  }

  Future<void> _speak(String language, String reading) async {
    final played = await widget.pronounce(widget.character, language, reading);
    if (!played && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.copy.dictationReadingUnavailable)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final hasOutlines = _paths.isNotEmpty;
    final details = _characterInfo();
    if (!hasOutlines) {
      return Column(
        spacing: 16,
        children: [
          Text(c.dictationStrokeUnavailable(widget.character)),
          details,
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final demo = SizedBox(
          width: math.min(292, constraints.maxWidth),
          child: _demo(),
        );
        if (constraints.maxWidth >= 546) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 24,
            children: [
              demo,
              Flexible(child: details),
            ],
          );
        }
        return Column(spacing: 16, children: [demo, details]);
      },
    );
  }

  Widget _characterInfo() {
    final c = context.copy;
    final order = widget.order;
    final relatedWords = order.relatedWords.where(
      (word) => word != widget.word,
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 288),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tileWidth = constraints.maxWidth < 218
              ? constraints.maxWidth
              : (constraints.maxWidth - 8) / 2;
          return Column(
            spacing: 16,
            children: [
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (order.radical case final radical?)
                    _infoCard(
                      tileWidth,
                      c.dictationRadical,
                      Text(
                        radical,
                        style: chineseDictationStyle(context.type.titleLarge),
                      ),
                    ),
                  if ((_paths.isNotEmpty ? _paths.length : order.strokeCount)
                      case final count?)
                    _infoCard(
                      tileWidth,
                      c.dictationStrokeNumber,
                      Text('$count'),
                    ),
                  if (order.mandarin case final reading?)
                    _reading(
                      tileWidth,
                      c.dictationMandarinReading,
                      'cmn',
                      reading,
                    ),
                  if (order.cantonese case final reading?)
                    _reading(
                      tileWidth,
                      c.dictationCantoneseReading,
                      'yue',
                      reading,
                    ),
                ],
              ),
              if (relatedWords.isNotEmpty)
                Panel(
                  key: const ValueKey('related-words-card'),
                  padding: const EdgeInsets.all(12),
                  child: SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      spacing: 16,
                      runSpacing: 8,
                      children: [
                        for (final word in relatedWords)
                          Text(
                            word,
                            style: chineseDictationStyle(
                              context.type.headlineSmall,
                            ),
                            textAlign: TextAlign.start,
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _infoCard(
    double width,
    String label,
    Widget value, {
    VoidCallback? onTap,
  }) {
    final card = SizedBox(
      width: width,
      child: Material(
        color: context.color.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: context.color.outlineVariant),
          borderRadius: BorderRadius.circular(10),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 4,
                children: [
                  Text(
                    label,
                    style: context.type.labelLarge,
                    textAlign: TextAlign.center,
                  ),
                  DefaultTextStyle(
                    style: context.type.titleLarge!,
                    textAlign: TextAlign.center,
                    child: value,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return onTap == null
        ? card
        : Tooltip(
            message: context.copy.dictationPlayReading(label),
            child: card,
          );
  }

  Widget _reading(
    double width,
    String label,
    String language,
    String reading,
  ) => _infoCard(
    width,
    label,
    Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        Icon(Icons.volume_up_outlined, size: 18, color: context.color.primary),
        Flexible(child: Text(reading)),
      ],
    ),
    onTap: () => _speak(language, reading),
  );

  Widget _demo() {
    final c = context.copy;
    final total = _paths.length;
    final buttonStyle = IconButton.styleFrom(
      minimumSize: const Size.square(48),
    );
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return Column(
      spacing: 8,
      children: [
        Stack(
          children: [
            Padding(
              padding: const EdgeInsets.all(18),
              child: LayoutBuilder(
                builder: (_, constraints) => _board(constraints.maxWidth),
              ),
            ),
            if (_timer != null)
              PositionedDirectional(
                top: 0,
                start: 0,
                child: Semantics(
                  label: c.dictationStrokeCount(_step),
                  excludeSemantics: true,
                  child: Material(
                    color: context.color.surfaceContainerHigh,
                    shape: StadiumBorder(
                      side: BorderSide(color: context.color.outlineVariant),
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Center(
                          widthFactor: 1,
                          heightFactor: 1,
                          child: Text(
                            '$_step',
                            key: const ValueKey('stroke-counter'),
                            style: context.type.titleSmall,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (!reducedMotion)
              PositionedDirectional(
                bottom: 0,
                end: 0,
                child: IconButton.filled(
                  style: buttonStyle,
                  tooltip: _timer == null
                      ? c.dictationStrokePlay
                      : c.dictationStrokePause,
                  onPressed: _timer == null ? _play : _pause,
                  icon: Icon(_timer == null ? Icons.play_arrow : Icons.pause),
                ),
              ),
            PositionedDirectional(
              bottom: 0,
              start: 0,
              child: IconButton.filledTonal(
                style: buttonStyle,
                tooltip: c.dictationStrokeStop,
                onPressed: _tracing || _step < total ? _stop : null,
                icon: const Icon(Icons.stop),
              ),
            ),
            PositionedDirectional(
              top: 0,
              end: 0,
              child: IconButton.filledTonal(
                style: buttonStyle,
                isSelected: _tracing,
                tooltip: _tracing ? c.dictationClearTrace : c.dictationTrace,
                onPressed: _trace,
                icon: const Icon(Icons.draw_outlined),
                selectedIcon: const Icon(Icons.restart_alt),
              ),
            ),
          ],
        ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final (grid, label) in [
              (_Grid.square, c.dictationGridSquare),
              (_Grid.rice, c.dictationGridRice),
              (_Grid.nine, c.dictationGridNine),
            ])
              IconButton.filledTonal(
                style: ButtonStyle(
                  minimumSize: const WidgetStatePropertyAll(Size.square(48)),
                  backgroundColor: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.selected)
                        ? context.color.primary
                        : context.color.secondaryContainer,
                  ),
                ),
                isSelected: _grid == grid,
                tooltip: label,
                onPressed: () =>
                    setState(() => _grid = _grid == grid ? _Grid.blank : grid),
                icon: CustomPaint(
                  size: const Size.square(22),
                  painter: _GridIcon(grid, context.color.onSecondaryContainer),
                ),
                selectedIcon: CustomPaint(
                  size: const Size.square(22),
                  painter: _GridIcon(grid, context.color.onPrimary),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _board(double size) {
    final drawing = CustomPaint(
      key: const ValueKey('stroke-demo'),
      size: Size.square(size),
      painter: _StrokePainter(
        _paths,
        _step,
        context.color,
        _grid,
        _ink,
        _inkChanges,
      ),
    );
    if (!_tracing) return ExcludeSemantics(child: drawing);
    return RawGestureDetector(
      gestures: {
        EagerGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
              () => EagerGestureRecognizer(
                allowedButtonsFilter: (buttons) =>
                    (buttons & kPrimaryButton) != 0,
              ),
              (_) {},
            ),
      },
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) => _beginInk(event, size),
        onPointerMove: (event) {
          if (_drawingPointer != event.pointer || _inkPoints >= 4000) return;
          final point = event.localPosition / size;
          _activeStroke!.lineTo(point.dx, point.dy);
          _inkPoints++;
          _inkChanges.value++;
        },
        onPointerUp: (event) => _endInk(event.pointer),
        onPointerCancel: (event) => _endInk(event.pointer),
        child: drawing,
      ),
    );
  }
}

void _drawGrid(
  Canvas canvas,
  Size size,
  _Grid grid,
  Paint outline, {
  Paint? dashed,
}) {
  final frame = (Offset.zero & size).deflate(outline.strokeWidth / 2);
  canvas.drawRect(frame, outline..style = PaintingStyle.stroke);

  void line(Offset from, Offset to) {
    if (dashed == null) {
      canvas.drawLine(from, to, outline);
      return;
    }
    final delta = to - from;
    final length = delta.distance;
    for (var distance = 0.0; distance < length; distance += 9) {
      canvas.drawLine(
        from + delta * (distance / length),
        from + delta * (math.min(distance + 5, length) / length),
        dashed,
      );
    }
  }

  final guides = switch (grid) {
    _Grid.blank => const <double>[],
    _Grid.nine => const [1 / 3, 2 / 3],
    _ => const [0.5],
  };
  for (final guide in guides) {
    final x = frame.left + guide * frame.width;
    final y = frame.top + guide * frame.height;
    line(Offset(x, frame.top), Offset(x, frame.bottom));
    line(Offset(frame.left, y), Offset(frame.right, y));
  }
  if (grid == _Grid.rice) {
    line(frame.topLeft, frame.bottomRight);
    line(frame.bottomLeft, frame.topRight);
  }
}

class _GridIcon extends CustomPainter {
  const _GridIcon(this.grid, this.color);
  final _Grid grid;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => _drawGrid(
    canvas,
    size,
    grid,
    Paint()
      ..color = color
      ..strokeWidth = 1.5,
  );

  @override
  bool shouldRepaint(_GridIcon oldDelegate) =>
      oldDelegate.grid != grid || oldDelegate.color != color;
}

class _StrokePainter extends CustomPainter {
  _StrokePainter(
    this.paths,
    this.step,
    this.color,
    this.grid,
    this.ink,
    Listenable changes,
  ) : super(repaint: changes);
  final List<Path> paths;
  final int step;
  final ColorScheme color;
  final _Grid grid;
  final List<Path> ink;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = color.surfaceContainerLow,
    );
    _drawGrid(
      canvas,
      size,
      grid,
      Paint()
        ..color = color.outline
        ..strokeWidth = 2,
      dashed: Paint()
        ..color = Color.lerp(color.outline, color.surface, 0.22)!
        ..strokeWidth = 1.25,
    );
    final bounds = paths
        .map((path) => path.getBounds())
        .reduce((a, b) => a.expandToInclude(b));
    final scale =
        (size.shortestSide * 0.77) / math.max(bounds.width, bounds.height);
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale, -scale);
    canvas.translate(-bounds.center.dx, -bounds.center.dy);
    final ghost = Paint()
      ..color = Color.lerp(color.outlineVariant, color.outline, 0.35)!;
    final complete = Paint()..color = color.onSurface;
    final current = Paint()..color = color.primary;
    for (var index = step; index < paths.length; index++) {
      canvas.drawPath(paths[index], ghost);
    }
    for (var index = 0; index < step; index++) {
      canvas.drawPath(
        paths[index],
        step < paths.length && index == step - 1 ? current : complete,
      );
    }
    canvas.restore();

    if (ink.isEmpty) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width, size.height);
    final pen = Paint()
      ..color = color.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.025
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final stroke in ink) {
      canvas.drawPath(stroke, pen);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StrokePainter oldDelegate) =>
      oldDelegate.paths != paths ||
      oldDelegate.step != step ||
      oldDelegate.color != color ||
      oldDelegate.grid != grid ||
      oldDelegate.ink != ink;
}

class _OutlinePath extends PathProxy {
  final path = Path();

  @override
  void close() => path.close();

  @override
  void moveTo(double x, double y) => path.moveTo(x, y);

  @override
  void lineTo(double x, double y) => path.lineTo(x, y);

  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) => path.cubicTo(x1, y1, x2, y2, x3, y3);
}
