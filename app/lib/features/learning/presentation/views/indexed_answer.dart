import 'package:ai_tutor/core/ui/answer_choices.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/practice_contract.dart';

class IndexedAnswer extends StatefulWidget {
  const IndexedAnswer({
    super.key,
    required this.question,
    required this.value,
    this.label,
    this.onChanged,
    this.showInstruction = true,
  });

  final PracticeQuestion question;
  final String? value, label;
  final ValueChanged<String?>? onChanged;
  final bool showInstruction;

  @override
  State<IndexedAnswer> createState() => _IndexedAnswerState();
}

class _IndexedAnswerState extends State<IndexedAnswer> {
  int? _slot;

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final question = widget.question;
    final label = widget.label;
    final format = question.format;
    final editable = widget.onChanged != null;
    final options = question.choices
        .where((choice) => choice.group == null)
        .toList();
    final targets = question.choices
        .where((choice) => choice.group == 'target')
        .toList();
    final labels = {
      for (final choice in question.choices) choice.id: choice.label,
    };
    final submitted = widget.value?.split(',') ?? [];
    void change(List<String> keys) =>
        widget.onChanged!(keys.isEmpty ? null : keys.join(','));

    if (!editable) {
      final isPair = targets.isNotEmpty;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Text(label ?? c.answerLabel, style: context.type.titleSmall),
          _wrap([
            for (final (index, id) in submitted.indexed)
              if (id.isNotEmpty && labels.containsKey(id))
                Chip(
                  label: Text(
                    isPair && index < options.length
                        ? '${options[index].label} → ${labels[id]}'
                        : format == AnswerFormat.ordering ||
                              format == AnswerFormat.wordBank
                        ? '${index + 1}. ${labels[id]}'
                        : labels[id]!,
                  ),
                ),
          ]),
        ],
      );
    }

    if (format == AnswerFormat.multipleChoice) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          if (widget.showInstruction || label != null)
            Text(label ?? c.exerciseChooseMany, style: context.type.titleSmall),
          _wrap([
            for (final option in options)
              FilterChip(
                label: Text(option.label),
                selected: submitted.contains(option.id),
                onSelected: (selected) => change([
                  ...submitted.where((id) => id != option.id),
                  if (selected) option.id,
                ]),
              ),
          ]),
        ],
      );
    }

    if (format == AnswerFormat.ordering) {
      final order = submitted.isEmpty
          ? options.map((choice) => choice.id).toList()
          : submitted;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Text(
            label ?? c.exerciseOrderInstruction,
            style: context.type.titleSmall,
          ),
          OrderedAnswers<String>(
            order: order,
            label: (id) => labels[id] ?? id,
            onChanged: change,
          ),
        ],
      );
    }

    if (question.answerSlots == 0) return const SizedBox.shrink();
    final isBank = format == AnswerFormat.wordBank;
    final isMatch = format == AnswerFormat.matching;
    final values = List.generate(
      question.answerSlots,
      (index) => index < submitted.length ? submitted[index] : '',
    );
    final targetOptions = isBank ? options : targets;
    final firstBlank = values.indexOf('');
    final active = (_slot ?? (firstBlank < 0 ? 0 : firstBlank)).clamp(
      0,
      values.length - 1,
    );
    final entries = isBank
        ? List.generate(values.length, (index) => c.exerciseBlank(index + 1))
        : options.map((option) => option.label).toList();
    void pick(String selected) {
      if (selected == values[active]) return;
      final previous = isMatch ? values.indexOf(selected) : -1;
      if (previous >= 0) values[previous] = values[active];
      values[active] = selected;
      final nextBlank = values.indexOf('');
      setState(() => _slot = nextBlank < 0 ? active : nextBlank);
      change(values);
    }

    final bank = _wrap([
      for (final option in targetOptions)
        ChoiceChip(
          label: Text(option.label),
          selected: values[active] == option.id,
          onSelected: (selected) {
            if (selected) pick(option.id);
          },
        ),
    ]);
    if (isBank && values.length == 1) return bank;

    return SplitPanels(
      threshold: MediaQuery.textScalerOf(context).scale(465),
      main: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          for (final (index, entry) in entries.indexed)
            Semantics(
              selected: index == active,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  backgroundColor: index == active
                      ? context.color.primaryContainer
                      : null,
                  side: BorderSide(
                    color: index == active
                        ? context.color.primary
                        : context.color.outlineVariant,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
                onPressed: () => setState(() => _slot = index),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(entry, style: context.type.bodyMedium),
                    ),
                    if (labels[values[index]] case final answer?) ...[
                      const SizedBox(width: 8),
                      Flexible(child: Text(answer, textAlign: TextAlign.end)),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
      aside: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              c.exerciseChooseFor(entries[active]),
              style: context.type.titleSmall,
            ),
          ),
          bank,
        ],
      ),
    );
  }

  Widget _wrap(List<Widget> children) =>
      Wrap(spacing: 8, runSpacing: 4, children: children);
}
