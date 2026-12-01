import 'package:material_ui/material_ui.dart';

import 'package:ai_tutor/l10n/generated/app_localizations.dart';

part 'loading.dart';

const compactWidth = 600.0;
const desktopWidth = 1024.0;

const subjectCodes = ['math', 'chinese', 'english', 'science', 'other'];

enum Subject { chinese, english, maths, science, other }

String subjectLabel(BuildContext context, String subject) => switch (subject) {
  'math' => Subject.maths.label(context),
  'english' => Subject.english.label(context),
  'chinese' => Subject.chinese.label(context),
  'science' => Subject.science.label(context),
  _ => Subject.other.label(context),
};

extension GalleryContext on BuildContext {
  AppLocalizations get copy => AppLocalizations.of(this);
  ColorScheme get color => Theme.of(this).colorScheme;
  TextTheme get type => Theme.of(this).textTheme;
  bool get dark => Theme.of(this).brightness == Brightness.dark;
}

Future<bool?> showConfirmationDialog({
  required BuildContext context,
  required WidgetBuilder builder,
}) => showDialog<bool>(
  context: context,
  builder: (context) => SelectionArea(child: Builder(builder: builder)),
);

Future<T?> showSelectableSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool dismissible = true,
  bool draggable = true,
  bool expanded = false,
  double maxWidth = 640,
}) => showModalBottomSheet<T>(
  context: context,
  useRootNavigator: true,
  useSafeArea: true,
  isScrollControlled: true,
  isDismissible: dismissible,
  enableDrag: dismissible && draggable && !expanded,
  showDragHandle: dismissible && draggable && !expanded,
  clipBehavior: Clip.antiAlias,
  constraints: BoxConstraints(maxWidth: maxWidth),
  builder: (context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: MediaQuery.removeViewInsets(
      context: context,
      removeBottom: true,
      child: SafeArea(
        top: false,
        child: SelectionArea(
          child: expanded
              ? FractionallySizedBox(
                  heightFactor: .94,
                  child: Builder(builder: builder),
                )
              : Builder(builder: builder),
        ),
      ),
    ),
  ),
);

class SheetPanel extends StatelessWidget {
  const SheetPanel({
    super.key,
    this.title,
    this.content,
    this.actions = const [],
  });

  final Widget? title, content;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (title case final heading?)
          Semantics(
            header: true,
            child: DefaultTextStyle.merge(
              style: context.type.titleLarge,
              child: heading,
            ),
          ),
        if (content case final body?)
          Flexible(child: SingleChildScrollView(child: body)),
        if (actions.isNotEmpty)
          OverflowBar(
            alignment: MainAxisAlignment.end,
            overflowAlignment: OverflowBarAlignment.end,
            spacing: 8,
            overflowSpacing: 4,
            children: actions,
          ),
      ],
    ),
  );
}

class CloseSheetTitle extends StatelessWidget {
  const CloseSheetTitle(this.title, {super.key, this.enabled = true});

  final String title;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: SelectionArea(child: Text(title))),
      IconButton(
        tooltip: MaterialLocalizations.of(context).closeButtonLabel,
        onPressed: enabled ? () => Navigator.pop(context) : null,
        icon: const Icon(Icons.close),
      ),
    ],
  );
}

Future<void> showLearningHelp(BuildContext context) =>
    showSelectableSheet<void>(
      context: context,
      builder: (context) => SheetPanel(
        title: Text(context.copy.help),
        content: Text(context.copy.helpMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.copy.acknowledge),
          ),
        ],
      ),
    );

extension SubjectDesign on Subject {
  String label(BuildContext context) => switch (this) {
    Subject.chinese => context.copy.chineseSubject,
    Subject.english => context.copy.englishSubject,
    Subject.maths => context.copy.mathSubject,
    Subject.science => context.copy.exerciseScience,
    Subject.other => context.copy.exerciseOther,
  };

  IconData get icon => switch (this) {
    Subject.chinese => Icons.translate,
    Subject.english => Icons.sort_by_alpha,
    Subject.maths => Icons.calculate_outlined,
    Subject.science => Icons.science_outlined,
    Subject.other => Icons.public_outlined,
  };

  Color accent(BuildContext context) => switch (this) {
    Subject.chinese => warningColor(context),
    Subject.english =>
      context.dark ? const Color(0xFFD2BEFF) : const Color(0xFF69439F),
    Subject.maths => context.color.primary,
    Subject.science => successColor(context),
    Subject.other => context.color.tertiary,
  };
}

Color successColor(BuildContext context) =>
    context.dark ? const Color(0xFF8CE0BB) : const Color(0xFF176B50);

Color warningColor(BuildContext context) =>
    context.dark ? const Color(0xFFF6CB83) : const Color(0xFF8A5100);

TextStyle? chineseDictationStyle(TextStyle? base) =>
    base?.copyWith(fontFamily: 'FreeHKKai', fontWeight: FontWeight.w400);

ThemeData tutorTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final palette =
      ColorScheme.fromSeed(
        seedColor: const Color(0xFF19685E),
        brightness: brightness,
      ).copyWith(
        primary: Color(dark ? 0xFF84DBCA : 0xFF19685E),
        onPrimary: Color(dark ? 0xFF082D27 : 0xFFFFFFFF),
        primaryContainer: Color(dark ? 0xFF294459 : 0xFFD8EFEA),
        onPrimaryContainer: Color(dark ? 0xFFDAF5ED : 0xFF164841),
        secondaryContainer: Color(dark ? 0xFF294459 : 0xFFD8EFEA),
        onSecondaryContainer: Color(dark ? 0xFFDAF5ED : 0xFF164841),
        surface: Color(dark ? 0xFF192633 : 0xFFFFFFFF),
        surfaceContainerHigh: Color(dark ? 0xFF1C2A38 : 0xFFFFFFFF),
        onSurface: Color(dark ? 0xFFE8EEF6 : 0xFF172333),
        onSurfaceVariant: Color(dark ? 0xFFABB8C8 : 0xFF4B5A6B),
        outlineVariant: Color(dark ? 0xFF394657 : 0xFFD9E0E8),
        outline: Color(dark ? 0xFF8799AE : 0xFF6A7A8C),
        error: Color(dark ? 0xFFFFB4AB : 0xFFB3261E),
      );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: palette,
    scaffoldBackgroundColor: Color(dark ? 0xFF111C27 : 0xFFF3F7F6),
    fontFamilyFallback: const [
      'NotoSansHKFixture',
      'Microsoft JhengHei',
      'PingFang HK',
    ],
    visualDensity: VisualDensity.standard,
  );
  final font = base.textTheme;
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
  return base.copyWith(
    appBarTheme: base.appBarTheme.copyWith(
      backgroundColor: palette.surface,
      foregroundColor: palette.onSurface,
      scrolledUnderElevation: 0,
      titleTextStyle: font.titleLarge?.copyWith(color: palette.onSurface),
    ),
    textTheme: font.copyWith(
      headlineLarge: font.headlineLarge?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.7,
      ),
      headlineMedium: font.headlineMedium?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
      ),
      titleLarge: font.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: font.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      bodyMedium: font.bodyMedium?.copyWith(height: 1.4),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: shape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: shape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: palette.surfaceContainerHigh,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      floatingLabelBehavior: FloatingLabelBehavior.always,
      contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
    ),
  );
}

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.tinted = false,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool tinted;

  @override
  Widget build(BuildContext context) => Material(
    color: tinted ? context.color.primaryContainer : context.color.surface,
    shape: RoundedRectangleBorder(
      side: BorderSide(color: context.color.outlineVariant),
      borderRadius: BorderRadius.circular(12),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding, child: child),
  );
}

class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key, this.accent, this.size = 40});
  final IconData icon;
  final Color? accent;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ink = accent ?? context.color.primary;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            ink.withValues(alpha: 0.12),
            context.color.surface,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: ink, size: 22),
      ),
    );
  }
}

class StatusLabel extends StatelessWidget {
  const StatusLabel(this.label, this.icon, {super.key, this.accent});
  final String label;
  final IconData icon;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final ink = accent ?? context.color.onSurfaceVariant;
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ExcludeSemantics(child: Icon(icon, color: ink, size: 17)),
        Text(label, style: context.type.labelLarge?.copyWith(color: ink)),
      ],
    );
  }
}

class MetadataBadge extends StatelessWidget {
  const MetadataBadge(this.label, {super.key, this.minHeight = 16});

  final String label;
  final double minHeight;

  @override
  Widget build(BuildContext context) => Badge(
    label: Text(label),
    backgroundColor: context.color.secondaryContainer,
    textColor: context.color.onSecondaryContainer,
    largeSize: minHeight,
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(title, style: context.type.titleLarge),
  );
}

class SplitPanels extends StatelessWidget {
  const SplitPanels({
    super.key,
    required this.main,
    required this.aside,
    this.threshold = 720,
  });
  final Widget main;
  final Widget aside;
  final double threshold;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => constraints.maxWidth < threshold
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [main, const SizedBox(height: 16), aside],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: main),
              const SizedBox(width: 16),
              Expanded(flex: 2, child: aside),
            ],
          ),
  );
}
