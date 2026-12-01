import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'design.dart';

class QuestionNavigator extends StatefulWidget {
  static const controlHeight = 34.0;

  const QuestionNavigator({
    super.key,
    required this.position,
    required this.total,
    required this.onJump,
    this.enabled = true,
    this.onContinue,
  });

  final int position, total;
  final ValueChanged<int> onJump;
  final VoidCallback? onContinue;
  final bool enabled;

  @override
  State<QuestionNavigator> createState() => _QuestionNavigatorState();
}

class _QuestionNavigatorState extends State<QuestionNavigator> {
  late final _input = TextEditingController(text: '${widget.position}');
  final _focus = FocusNode();
  bool _outOfRange = false;

  @override
  void didUpdateWidget(QuestionNavigator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.position != oldWidget.position ||
        widget.total != oldWidget.total) {
      _input.text = '${widget.position}';
      _outOfRange = false;
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _selectNumber() => _input.selection = TextSelection(
    baseOffset: 0,
    extentOffset: _input.text.length,
  );

  void _jump() {
    if (!widget.enabled) return;
    final number = int.tryParse(_input.text);
    if (number == null || number < 1 || number > widget.total) {
      setState(() => _outOfRange = true);
      return;
    }
    setState(() {
      _input.text = '$number';
      _outOfRange = false;
    });
    FocusManager.instance.primaryFocus?.unfocus();
    widget.onJump(number);
  }

  Widget _arrow({
    required String tooltip,
    required IconData icon,
    required VoidCallback? action,
  }) => IconButton(
    tooltip: tooltip,
    onPressed: action,
    constraints: const BoxConstraints.tightFor(width: 48, height: 48),
    padding: EdgeInsets.zero,
    icon: DecoratedBox(
      decoration: BoxDecoration(
        color: action == null
            ? context.color.surfaceContainerLow
            : context.color.surfaceContainerHighest,
        border: Border.all(color: context.color.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: SizedBox.square(
        dimension: QuestionNavigator.controlHeight,
        child: Icon(icon, size: 20),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final edited = _input.text != '${widget.position}';
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: context.color.outline),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 4,
          children: [
            _arrow(
              tooltip: c.practicePreviousQuestion,
              action: widget.enabled && widget.position > 1
                  ? () => widget.onJump(widget.position - 1)
                  : null,
              icon: Icons.chevron_left,
            ),
            SizedBox(
              width: 48 + 22 * (scale - 1).clamp(0, 2),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: widget.enabled
                    ? () {
                        _focus.requestFocus();
                        _selectNumber();
                      }
                    : null,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Center(
                    heightFactor: 1,
                    widthFactor: 1,
                    child: Semantics(
                      label: c.exerciseQuestionNumber,
                      child: TextField(
                        controller: _input,
                        focusNode: _focus,
                        style: context.type.labelLarge,
                        enabled: widget.enabled,
                        textAlign: TextAlign.center,
                        onTap: _selectNumber,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.go,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(
                            '${widget.total}'.length,
                          ),
                        ],
                        onChanged: (_) => setState(() => _outOfRange = false),
                        onSubmitted: (_) => _jump(),
                        decoration: InputDecoration(
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 6,
                          ),
                          constraints: BoxConstraints(
                            minHeight: QuestionNavigator.controlHeight,
                            maxWidth: 42 + 22 * (scale - 1).clamp(0, 2),
                          ),
                          border: border,
                          enabledBorder: _outOfRange
                              ? border.copyWith(
                                  borderSide: BorderSide(
                                    color: context.color.error,
                                  ),
                                )
                              : border,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Text('/ ${widget.total}', style: context.type.labelLarge),
            _arrow(
              tooltip: edited ? c.exerciseJump : c.practiceNextQuestion,
              action: !widget.enabled
                  ? null
                  : edited
                  ? _jump
                  : widget.position < widget.total
                  ? () => widget.onJump(widget.position + 1)
                  : widget.onContinue,
              icon: edited ? Icons.keyboard_return : Icons.chevron_right,
            ),
          ],
        ),
        if (_outOfRange)
          Semantics(
            liveRegion: true,
            child: Text(
              c.exerciseQuestionRange(widget.total),
              style: TextStyle(color: context.color.error),
            ),
          ),
      ],
    );
  }
}
