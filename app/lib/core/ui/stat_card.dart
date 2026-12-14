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
      elevation: 0,
      color: selected ? context.color.primary : context.color.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected
              ? context.color.primary
              : context.color.outlineVariant,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Semantics(
          selected: selected,
          child: Padding(
            padding: const EdgeInsets.all(10),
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
                          child: Text(
                            value,
                            style: context.type.headlineSmall?.copyWith(
                              color: selected
                                  ? context.color.onPrimary
                                  : context.color.onSurface,
                            ),
                          ),
                        ),
                      ),
                      Icon(
                        icon,
                        size: 19,
                        color: selected
                            ? context.color.onPrimary
                            : context.color.primary,
                      ),
                    ],
                  ),
                  Text(
                    label,
                    style: context.type.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: selected
                          ? context.color.onPrimary
                          : context.color.onSurfaceVariant,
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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final capacity =
          (size.maxWidth / MediaQuery.textScalerOf(context).scale(96)).floor();
      final columns = math.max(
        1,
        capacity >= children.length
            ? children.length
            : math.min(capacity, (children.length / 2).ceil()),
      );
      return Column(
        spacing: 8,
        children: [
          for (var start = 0; start < children.length; start += columns)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                for (final card in children.skip(start).take(columns))
                  Expanded(child: card),
              ],
            ),
        ],
      );
    },
  );
}
