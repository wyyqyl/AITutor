import 'dart:math' as math;

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/materials/data/services/material_file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerEvent, kPrimaryButton;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/services/dictation_photo.dart';

Future<MaterialFile?> showDictationPhotoCrop(
  BuildContext context,
  MaterialFile file,
) async {
  final DictationPhoto? photo;
  try {
    photo = await compute(prepareDictationPhoto, file.bytes);
  } on Object {
    throw const IdentityFailure('EXERCISE_ATTACHMENT_INVALID');
  }
  final prepared =
      photo ?? (throw const IdentityFailure('EXERCISE_ATTACHMENT_INVALID'));
  if (!context.mounted) return null;
  final bytes = await showWorkspaceDialog<Uint8List>(
    context: context,
    expanded: true,
    maxWidth: 840,
    builder: (_) => _PhotoCrop(photo: prepared),
  );
  if (bytes == null) return null;
  final name = file.name.replaceFirst(RegExp(r'\.[^.]+$'), '');
  return (name: '$name.jpg', mime: 'image/jpeg', bytes: bytes);
}

const _fullPhoto = [Offset.zero, Offset(1, 0), Offset(1, 1), Offset(0, 1)];

class _PhotoCrop extends StatefulWidget {
  const _PhotoCrop({required this.photo});

  final DictationPhoto photo;

  @override
  State<_PhotoCrop> createState() => _PhotoCropState();
}

class _PhotoCropState extends State<_PhotoCrop> {
  static const _target = 48.0;
  static const _radius = _target / 2;
  List<Offset> _corners = _fullPhoto;
  int? _dragPointer;
  bool _saving = false, _failed = false;

  void _move(int corner, Offset delta) {
    if (_saving) return;
    final point = _corners[corner] + delta;
    final updated = [..._corners]
      ..[corner] = Offset(point.dx.clamp(0.0, 1.0), point.dy.clamp(0.0, 1.0));
    if (validDictationCrop(updated)) setState(() => _corners = updated);
  }

  void _endDrag(PointerEvent event) {
    if (event.pointer == _dragPointer) _dragPointer = null;
  }

  Future<void> _confirm() async {
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      final bytes = await compute(cropDictationPhoto, (
        widget.photo.image,
        _corners,
      ));
      if (mounted) Navigator.pop(context, bytes);
    } on Object {
      if (mounted) {
        setState(() {
          _saving = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          CloseSheetTitle(c.dictationCropPhoto),
          Text(c.dictationCropHint, style: context.type.bodySmall),
          Expanded(
            child: LayoutBuilder(
              builder: (context, bounds) {
                final source = widget.photo.image;
                final scale = math.min(
                  (bounds.maxWidth - _target) / source.width,
                  (bounds.maxHeight - _target) / source.height,
                );
                if (scale <= 0) return const SizedBox.shrink();
                final width = source.width * scale;
                final height = source.height * scale;
                return Center(
                  child: SizedBox(
                    width: width + _target,
                    height: height + _target,
                    child: SelectionContainer.disabled(
                      child: Stack(
                        children: [
                          Positioned(
                            left: _radius,
                            top: _radius,
                            width: width,
                            height: height,
                            child: Image.memory(
                              widget.photo.preview,
                              fit: BoxFit.fill,
                            ),
                          ),
                          Positioned.fill(
                            child: CustomPaint(painter: _CropOutline(_corners)),
                          ),
                          for (final (index, corner) in _corners.indexed)
                            Positioned(
                              left: corner.dx * width,
                              top: corner.dy * height,
                              width: _target,
                              height: _target,
                              child: _handle(index, width, height),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (_failed)
            Text(
              c.exerciseAttachmentInvalid,
              style: TextStyle(color: context.color.error),
            ),
          OverflowBar(
            spacing: 8,
            alignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: _saving || identical(_corners, _fullPhoto)
                    ? null
                    : () => setState(() => _corners = _fullPhoto),
                child: Text(c.taskReset),
              ),
              FilledButton.icon(
                onPressed: _saving ? null : _confirm,
                icon: _saving ? const ActionSpinner() : const Icon(Icons.crop),
                label: Text(c.dictationUseCrop),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _handle(int index, double width, double height) => Semantics(
    label: context.copy.dictationCropCorner(index + 1),
    child: Focus(
      onKeyEvent: (_, event) {
        if (event is KeyUpEvent) return KeyEventResult.ignored;
        final delta = switch (event.logicalKey) {
          LogicalKeyboardKey.arrowLeft => const Offset(-.01, 0),
          LogicalKeyboardKey.arrowRight => const Offset(.01, 0),
          LogicalKeyboardKey.arrowUp => const Offset(0, -.01),
          LogicalKeyboardKey.arrowDown => const Offset(0, .01),
          _ => null,
        };
        if (delta == null) return KeyEventResult.ignored;
        _move(index, delta);
        return KeyEventResult.handled;
      },
      child: Builder(
        builder: (context) => Listener(
          key: ValueKey('dictation-crop-corner-$index'),
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) {
            if (!_saving &&
                _dragPointer == null &&
                (event.buttons & kPrimaryButton) != 0) {
              _dragPointer = event.pointer;
              Focus.of(context).requestFocus();
            }
          },
          onPointerMove: (event) {
            if (event.pointer == _dragPointer) {
              _move(
                index,
                Offset(event.delta.dx / width, event.delta.dy / height),
              );
            }
          },
          onPointerUp: _endDrag,
          onPointerCancel: _endDrag,
          child: Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: context.color.primary,
                border: Border.all(
                  color: Colors.white,
                  width: Focus.of(context).hasFocus ? 3 : 2,
                ),
              ),
              child: const SizedBox.square(dimension: 18),
            ),
          ),
        ),
      ),
    ),
  );
}

class _CropOutline extends CustomPainter {
  const _CropOutline(this.corners);

  final List<Offset> corners;

  @override
  void paint(Canvas canvas, Size size) {
    final photo = (Offset.zero & size).deflate(_PhotoCropState._radius);
    final points = [
      for (final p in corners)
        Offset(
          photo.left + p.dx * photo.width,
          photo.top + p.dy * photo.height,
        ),
    ];
    final selection = Path()..addPolygon(points, true);
    final outside = Path.combine(
      PathOperation.difference,
      Path()..addRect(photo),
      selection,
    );
    canvas.drawPath(outside, Paint()..color = const Color(0x99000000));
    canvas.drawPath(
      selection,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_CropOutline oldDelegate) =>
      corners != oldDelegate.corners;
}
