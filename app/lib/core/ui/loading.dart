part of 'design.dart';

enum _ContentShape { rows, profile, report, question, form, media }

class LoadingSkeleton extends StatelessWidget {
  const LoadingSkeleton.rows({super.key, this.rows = 3})
    : _shape = _ContentShape.rows;
  const LoadingSkeleton.profile({super.key})
    : _shape = _ContentShape.profile,
      rows = 2;
  const LoadingSkeleton.report({super.key})
    : _shape = _ContentShape.report,
      rows = 2;
  const LoadingSkeleton.question({super.key})
    : _shape = _ContentShape.question,
      rows = 3;
  const LoadingSkeleton.form({super.key})
    : _shape = _ContentShape.form,
      rows = 2;
  const LoadingSkeleton.media({super.key})
    : _shape = _ContentShape.media,
      rows = 0;

  final _ContentShape _shape;
  final int rows;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    label: context.copy.loading,
    excludeSemantics: true,
    child: switch (_shape) {
      _ContentShape.rows => _rows(),
      _ContentShape.profile => Column(
        spacing: 10,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [_row(), _rows()],
      ),
      _ContentShape.report => Column(
        spacing: 12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 8,
            children: [
              for (var i = 0; i < 3; i++)
                const Expanded(
                  child: Panel(
                    padding: EdgeInsets.all(8),
                    child: Column(
                      spacing: 8,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _SkeletonBlock(height: 10, fraction: .75),
                        _SkeletonBlock(height: 20, fraction: .5),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          _rows(),
        ],
      ),
      _ContentShape.question => Panel(
        child: Column(
          spacing: 12,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SkeletonBlock(height: 16, fraction: .42),
            const _SkeletonBlock(height: 18, fraction: .86),
            const SizedBox(height: 4),
            for (var i = 0; i < rows; i++)
              const _SkeletonBlock(height: 44, radius: 10),
          ],
        ),
      ),
      _ContentShape.form => Column(
        spacing: 12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SkeletonBlock(height: 20, fraction: .45),
          for (var i = 0; i < rows; i++)
            const _SkeletonBlock(height: 48, radius: 10),
          const _SkeletonBlock(height: 40, fraction: .58, radius: 20),
        ],
      ),
      _ContentShape.media => ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 280),
        child: const AspectRatio(
          aspectRatio: 1.4,
          child: _SkeletonBlock(radius: 12),
        ),
      ),
    },
  );

  Widget _rows() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 6,
    children: [
      for (var i = 0; i < rows; i++)
        Panel(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: _row(fraction: i.isEven ? .68 : .54),
        ),
    ],
  );

  Widget _row({double fraction = .56}) => Row(
    spacing: 10,
    children: [
      const SizedBox(width: 36, child: _SkeletonBlock(height: 36, radius: 9)),
      Expanded(
        child: Column(
          spacing: 7,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SkeletonBlock(height: 12, fraction: fraction),
            const _SkeletonBlock(height: 8, fraction: .32),
          ],
        ),
      ),
    ],
  );
}

class _SkeletonBlock extends StatelessWidget {
  const _SkeletonBlock({this.height, this.fraction = 1, this.radius = 5});
  final double? height;
  final double fraction, radius;

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    alignment: AlignmentDirectional.centerStart,
    widthFactor: fraction,
    child: Container(
      height: height,
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          context.color.onSurface.withValues(alpha: context.dark ? .13 : .09),
          context.color.surface,
        ),
        borderRadius: BorderRadius.circular(radius),
      ),
    ),
  );
}

class ActionSpinner extends StatelessWidget {
  const ActionSpinner({super.key, this.size = 16});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CircularProgressIndicator(
      strokeWidth: 2,
      semanticsLabel: context.copy.loading,
    ),
  );
}

class ActionLabel extends StatelessWidget {
  const ActionLabel(this.label, {super.key, required this.busy});
  final String label;
  final bool busy;

  @override
  Widget build(BuildContext context) => busy
      ? Row(
          spacing: 8,
          mainAxisSize: MainAxisSize.min,
          children: [
            const ActionSpinner(),
            Flexible(child: Text(label, textAlign: TextAlign.center)),
          ],
        )
      : Text(label, textAlign: TextAlign.center);
}
