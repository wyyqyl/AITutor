import 'package:material_ui/material_ui.dart';

import 'design.dart';

Color answerSelectionColor(BuildContext context) => context.dark
    ? context.color.secondaryContainer
    : Color.alphaBlend(
        context.color.outline.withValues(alpha: .18),
        context.color.surface,
      );

Future<T?> chooseAnswer<T>(
  BuildContext context, {
  required String title,
  required Map<T, String> choices,
  required T? selected,
}) => showWorkspaceDialog<T>(
  context: context,
  builder: (sheet) => SheetPanel(
    title: CloseSheetTitle(title),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final entry in choices.entries)
          ListTile(
            selected: entry.key == selected,
            title: Text(entry.value),
            trailing: entry.key == selected ? const Icon(Icons.check) : null,
            onTap: () => Navigator.pop(sheet, entry.key),
          ),
      ],
    ),
  ),
);

class OrderedAnswers<T extends Object> extends StatefulWidget {
  const OrderedAnswers({
    super.key,
    required this.order,
    required this.label,
    this.onChanged,
    this.stackOnNarrow = false,
    this.vertical = false,
    this.positionFeedback,
  });

  final List<T> order;
  final String Function(T) label;
  final ValueChanged<List<T>>? onChanged;
  final bool stackOnNarrow, vertical;
  final Widget? Function(int)? positionFeedback;

  @override
  State<OrderedAnswers<T>> createState() => _OrderedAnswersState<T>();
}

class _OrderedAnswersState<T extends Object> extends State<OrderedAnswers<T>> {
  T? _picked;

  void _move(T from, T to) {
    setState(() => _picked = null);
    final order = [...widget.order];
    final start = order.indexOf(from), end = order.indexOf(to);
    if (start >= 0 && end >= 0 && start != end) {
      order.insert(end, order.removeAt(start));
      widget.onChanged?.call(order);
    }
  }

  void _tap(T value) {
    if (_picked case final from?) {
      _move(from, value);
    } else {
      setState(() => _picked = value);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final stacked =
          widget.vertical ||
          (widget.stackOnNarrow &&
              constraints.maxWidth <
                  MediaQuery.textScalerOf(context).scale(450));
      return Wrap(
        spacing: 8,
        runSpacing: widget.vertical ? 8 : 4,
        children: [
          for (final (index, value) in widget.order.indexed)
            _chip(
              context,
              value,
              index,
              constraints.maxWidth,
              stacked: stacked,
            ),
        ],
      );
    },
  );

  Widget _chip(
    BuildContext context,
    T value,
    int index,
    double maxWidth, {
    required bool stacked,
  }) => DragTarget<T>(
    key: ValueKey(value),
    onWillAcceptWithDetails: (details) =>
        widget.onChanged != null && details.data != value,
    onAcceptWithDetails: (details) => _move(details.data, value),
    builder: (context, hovering, _) {
      final picked = _picked == value;
      final label = '${index + 1}. ${widget.label(value)}';
      final highlighted = picked || hovering.isNotEmpty;
      final style = context.type.bodyLarge;
      final chip = Semantics(
        selected: picked,
        child: widget.vertical
            ? OutlinedButton(
                onPressed: widget.onChanged == null ? null : () => _tap(value),
                style: OutlinedButton.styleFrom(
                  foregroundColor: context.color.onSurface,
                  disabledForegroundColor: context.color.onSurface,
                  backgroundColor: highlighted
                      ? answerSelectionColor(context)
                      : context.color.surfaceContainerLow,
                  disabledBackgroundColor: context.color.surfaceContainerLow,
                  alignment: AlignmentDirectional.centerStart,
                  minimumSize: const Size(0, 48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  side: BorderSide(
                    color: highlighted
                        ? context.color.primary
                        : context.color.outlineVariant,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
                child: Row(
                  spacing: 10,
                  children: [
                    Expanded(child: Text(label, style: style)),
                    if (widget.positionFeedback?.call(index) case final status?)
                      status
                    else if (widget.onChanged != null)
                      const Icon(Icons.drag_indicator, size: 20),
                  ],
                ),
              )
            : ActionChip(
                label: stacked
                    ? SizedBox(width: double.infinity, child: Text(label))
                    : Text(label),
                avatar: stacked
                    ? const Icon(Icons.drag_indicator, size: 18)
                    : null,
                shape: widget.stackOnNarrow
                    ? RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      )
                    : null,
                backgroundColor: highlighted
                    ? context.color.primaryContainer
                    : null,
                onPressed: widget.onChanged == null ? null : () => _tap(value),
              ),
      );
      final tile = SizedBox(width: stacked ? maxWidth : null, child: chip);
      return LongPressDraggable<T>(
        data: value,
        maxSimultaneousDrags: widget.onChanged == null ? 0 : 1,
        onDragStarted: () => setState(() => _picked = null),
        feedback: Material(
          type: MaterialType.transparency,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Chip(label: Text(label)),
          ),
        ),
        childWhenDragging: Opacity(opacity: .45, child: tile),
        child: tile,
      );
    },
  );
}
