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
        for (final (value, label) in [
          (false, context.copy.englishLocale),
          (true, context.copy.chineseLocale),
        ])
          ChoiceChip(
            label: Text(label),
            showCheckmark: false,
            selected: chinese == value,
            onSelected: (_) =>
                ref.read(displayPreferencesProvider.notifier).setChinese(value),
          ),
      ],
    );
  }
}
