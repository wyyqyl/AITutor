import 'package:ai_tutor/core/ui/design.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';

class SentenceFields extends StatelessWidget {
  const SentenceFields({
    super.key,
    required this.question,
    required this.enabled,
    required this.onChanged,
  });
  final SentenceQuestion question;
  final bool enabled;
  final ValueChanged<SentenceQuestion> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final q = question;
    List<String> lines(String value) => value
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Text(switch (q.mode) {
          'fill' => c.exerciseFillBlank,
          'choice' => c.exerciseChoice,
          'order' => c.exerciseOrdering,
          _ => c.enWrite,
        }, style: context.type.titleMedium),
        TextFormField(
          initialValue: q.prompt,
          enabled: enabled,
          maxLength: 500,
          maxLines: 4,
          minLines: 1,
          decoration: InputDecoration(
            labelText: c.exerciseQuestionText,
            counterText: '',
          ),
          validator: (value) =>
              value!.trim().length < 4 ? c.enPromptError : null,
          onChanged: (text) => onChanged(q.copyWith(prompt: text.trim())),
        ),
        TextFormField(
          initialValue: q.answer,
          enabled: enabled,
          maxLength: 500,
          maxLines: 4,
          minLines: 1,
          decoration: InputDecoration(
            labelText: c.exerciseAnswer,
            counterText: '',
            helperText: q.mode == 'order' ? c.enShuffleHelp : null,
            helperMaxLines: 3,
          ),
          validator: (value) {
            final answer = value!.trim();
            if (answer.isEmpty) return c.planRequired;
            if (answer.toLowerCase() == q.prompt.toLowerCase()) {
              return c.enSameError;
            }
            if (q.mode == 'order' &&
                answer.split(RegExp(r'\s+')).toSet().length < 2) {
              return c.enOrderError;
            }
            return null;
          },
          onChanged: (text) => onChanged(q.copyWith(answer: text.trim())),
        ),
        if (q.mode == 'choice')
          TextFormField(
            key: const ValueKey('options'),
            initialValue: q.choices.join('\n'),
            enabled: enabled,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(labelText: c.enOptions),
            validator: (value) {
              final values = lines(value!);
              return values.length < 2 ||
                      values.length > 4 ||
                      values.any((s) => s.length > 120) ||
                      values.toSet().length != values.length ||
                      !values.contains(q.answer)
                  ? c.enOptionError
                  : null;
            },
            onChanged: (value) => onChanged(q.copyWith(choices: lines(value))),
          ),
        if (q.mode == 'write')
          TextFormField(
            key: const ValueKey('variants'),
            initialValue: q.variants.join('\n'),
            enabled: enabled,
            minLines: 1,
            maxLines: 5,
            decoration: InputDecoration(labelText: c.enVariants),
            validator: (value) =>
                lines(value!).length > 5 ||
                    lines(value).any((s) => s.length > 500)
                ? c.enVariantError
                : null,
            onChanged: (value) => onChanged(q.copyWith(variants: lines(value))),
          ),
      ],
    );
  }
}
