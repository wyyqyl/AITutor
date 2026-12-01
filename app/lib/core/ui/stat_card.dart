import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'design.dart';

class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.onTap,
    this.selected = false,
  });
  final String label, value;
  final IconData icon;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 164,
    child: Card(
      margin: EdgeInsets.zero,
      color: selected
          ? context.color.primaryContainer
          : context.color.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected
              ? context.color.primary
              : context.color.outlineVariant,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Semantics(
          selected: selected,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 60),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(value, style: context.type.titleLarge),
                        ),
                      ),
                      Icon(icon, size: 16, color: context.color.primary),
                    ],
                  ),
                  Text(
                    label,
                    style: context.type.bodySmall?.copyWith(
                      color: selected
                          ? context.color.onPrimaryContainer
                          : context.color.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class StatCards extends StatelessWidget {
  const StatCards({super.key, required this.children});
  final List<StatCard> children;
  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: LayoutBuilder(
        builder: (context, size) {
          final capacity = math.min(
            children.length,
            math.max(
              1,
              (size.maxWidth / (90 * MediaQuery.textScalerOf(context).scale(1)))
                  .floor(),
            ),
          );
          final columns = children.length == 4 && capacity == 3 ? 2 : capacity;
          final width = (size.maxWidth - (columns - 1) * 8) / columns;
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final child in children)
                SizedBox(width: width, child: child),
            ],
          );
        },
      ),
    ),
  );
}
