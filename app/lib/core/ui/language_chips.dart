import 'package:ai_tutor/core/display_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'design.dart';

class LanguageChips extends ConsumerWidget {
  const LanguageChips({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chinese = ref.watch(displayPreferencesProvider).chinese;
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final (value, label, short) in [
          (false, context.copy.englishLocale, 'EN'),
          (true, context.copy.chineseLocale, '中文'),
        ])
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48),
            child: ChoiceChip(
              label: Text(short, semanticsLabel: label),
              tooltip: label,
              labelPadding: EdgeInsets.zero,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              showCheckmark: false,
              selected: chinese == value,
              onSelected: (_) => ref
                  .read(displayPreferencesProvider.notifier)
                  .setChinese(value),
            ),
          ),
      ],
    );
  }
}
