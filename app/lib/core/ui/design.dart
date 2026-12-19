import 'package:material_ui/material_ui.dart';

import 'package:ai_tutor/l10n/generated/app_localizations.dart';

part 'loading.dart';

const readingArt = AssetImage('assets/reading.webp');
const compactWidth = 600.0;
const desktopWidth = 1024.0;

const subjectCodes = ['math', 'chinese', 'english', 'science', 'other'];

enum Subject { chinese, english, maths, science, other }

Subject subjectFor(String subject) => switch (subject) {
  'math' => Subject.maths,
  'english' => Subject.english,
  'chinese' => Subject.chinese,
  'science' => Subject.science,
  _ => Subject.other,
};

String subjectLabel(BuildContext context, String subject) =>
    subjectFor(subject).label(context);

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

Future<T?> showWorkspaceDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool dismissible = true,
  bool expanded = false,
  double maxWidth = 640,
}) => showDialog<T>(
  context: context,
  barrierDismissible: dismissible,
  builder: (context) {
    final narrow = MediaQuery.sizeOf(context).width < compactWidth;
    final body = SelectionArea(child: Builder(builder: builder));
    final full = expanded && narrow;
    return Dialog(
      clipBehavior: Clip.antiAlias,
      shape: full ? const RoundedRectangleBorder() : null,
      insetPadding: full ? EdgeInsets.zero : EdgeInsets.all(narrow ? 12 : 24),
      constraints: BoxConstraints(
        maxWidth: expanded ? maxWidth : maxWidth.clamp(0.0, 520.0),
      ),
      child: SizedBox(
        width: double.infinity,
        height: expanded ? double.infinity : null,
        child: expanded
            ? body
            : Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: body,
              ),
      ),
    );
  },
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
    showWorkspaceDialog<void>(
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
        seedColor: const Color(0xFF3C50B5),
        brightness: brightness,
      ).copyWith(
        primary: Color(dark ? 0xFFB7C4FF : 0xFF3C50B5),
        onPrimary: Color(dark ? 0xFF112770 : 0xFFFFFFFF),
        primaryContainer: Color(dark ? 0xFF283C70 : 0xFFE7ECFF),
        onPrimaryContainer: Color(dark ? 0xFFDFE5FF : 0xFF253B91),
        secondaryContainer: Color(dark ? 0xFF283C70 : 0xFFE7ECFF),
        onSecondaryContainer: Color(dark ? 0xFFDFE5FF : 0xFF253B91),
        surface: Color(dark ? 0xFF1C2131 : 0xFFFFFFFF),
        surfaceContainerLow: Color(dark ? 0xFF171C29 : 0xFFF1F3FA),
        surfaceContainer: Color(dark ? 0xFF21273A : 0xFFEAEFFA),
        surfaceContainerHighest: Color(dark ? 0xFF30394E : 0xFFE6EBF7),
        surfaceContainerHigh: Color(dark ? 0xFF242B3E : 0xFFFFFFFF),
        onSurface: Color(dark ? 0xFFF0F6F9 : 0xFF1B2540),
        onSurfaceVariant: Color(dark ? 0xFFB7C9D3 : 0xFF50607B),
        outlineVariant: Color(dark ? 0xFF364955 : 0xFFDAE0EF),
        outline: Color(dark ? 0xFF91A8B6 : 0xFF75839D),
        error: Color(dark ? 0xFFFFB4AB : 0xFFB3261E),
      );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: palette,
    scaffoldBackgroundColor: Color(dark ? 0xFF111622 : 0xFFF5F7FC),
    fontFamily: 'Nunito',
    fontFamilyFallback: const [
      'NotoSansHKFixture',
      'Microsoft JhengHei',
      'PingFang HK',
    ],
    visualDensity: VisualDensity.standard,
  );
  final font = base.textTheme;
  final buttonText = font.labelLarge?.copyWith(
    fontWeight: FontWeight.w700,
    fontSize: 15,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  return base.copyWith(
    appBarTheme: base.appBarTheme.copyWith(
      backgroundColor: palette.surface,
      foregroundColor: palette.onSurface,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: font.titleLarge?.copyWith(
        fontSize: 22,
        color: palette.onSurface,
        fontWeight: FontWeight.w700,
      ),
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
      headlineSmall: font.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
      labelLarge: font.labelLarge?.copyWith(fontWeight: FontWeight.w700),
      titleLarge: font.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: font.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      bodyLarge: font.bodyLarge?.copyWith(height: 1.45),
      bodyMedium: font.bodyMedium?.copyWith(height: 1.45),
      labelMedium: font.labelMedium?.copyWith(fontSize: 14, letterSpacing: 0),
    ),
    focusColor: palette.primary.withValues(alpha: .2),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: palette.primary,
      linearTrackColor: palette.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(6),
      linearMinHeight: 6,
    ),
    dividerTheme: DividerThemeData(color: palette.outlineVariant),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    tabBarTheme: TabBarThemeData(
      dividerColor: Colors.transparent,
      indicatorSize: TabBarIndicatorSize.tab,
      indicator: BoxDecoration(
        color: palette.primary,
        borderRadius: BorderRadius.circular(12),
      ),
      labelColor: palette.onPrimary,
      unselectedLabelColor: palette.onSurfaceVariant,
      labelStyle: buttonText,
      unselectedLabelStyle: buttonText,
      splashBorderRadius: BorderRadius.circular(12),
    ),
    expansionTileTheme: const ExpansionTileThemeData(
      shape: Border(),
      collapsedShape: Border(),
    ),
    chipTheme: base.chipTheme.copyWith(
      side: WidgetStateBorderSide.resolveWith(
        (states) => BorderSide(
          color: states.contains(WidgetState.selected)
              ? palette.primary
              : palette.outline,
        ),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      backgroundColor: palette.surface,
      selectedColor: palette.primaryContainer,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        textStyle: buttonText,
        shape: shape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        textStyle: buttonText,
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
      enabledBorder: OutlineInputBorder(
        borderSide: BorderSide(color: palette.outline),
        borderRadius: BorderRadius.circular(12),
      ),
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
      side: BorderSide(
        color: tinted
            ? context.color.primaryContainer
            : context.color.outlineVariant,
      ),
      borderRadius: BorderRadius.circular(18),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding, child: child),
  );
}

class TutorBrand extends StatelessWidget {
  const TutorBrand({super.key});
  @override
  Widget build(BuildContext context) => Row(
    spacing: 10,
    children: [
      Image.asset(
        'assets/brand/icon.png',
        width: 36,
        height: 36,
        excludeFromSemantics: true,
      ),
      Flexible(
        child: Text(
          context.copy.title,
          style: context.type.titleLarge?.copyWith(fontWeight: FontWeight.w800),
        ),
      ),
    ],
  );
}

class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key, this.accent, this.size = 40});
  factory IconTile.subject(BuildContext context, String code) {
    final subject = subjectFor(code);
    return IconTile(subject.icon, accent: subject.accent(context));
  }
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
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: ink, size: 22),
      ),
    );
  }
}

class EmptyPanel extends StatelessWidget {
  const EmptyPanel(this.icon, this.message, {super.key, this.action});

  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.all(24),
    child: Column(
      spacing: 12,
      children: [
        IconTile(icon, size: 48),
        Text(
          message,
          style: context.type.titleMedium,
          textAlign: TextAlign.center,
        ),
        ?action,
      ],
    ),
  );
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
    child: Text(
      title,
      style: context.type.titleLarge?.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w800,
        letterSpacing: -.35,
      ),
    ),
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
