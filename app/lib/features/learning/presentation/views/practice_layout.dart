import 'package:material_ui/material_ui.dart';

import 'indexed_answer.dart';

import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';

class PracticeHeader extends StatelessWidget {
  const PracticeHeader({
    super.key,
    required this.activity,
    this.progress,
    this.value,
    this.onPauseResume,
    this.onFinish,
    this.onSkip,
    this.paused = false,
    this.canSkip = false,
    this.busy = false,
    this.showHelp = true,
    this.finishLabel,
  });

  final Widget activity;
  final String? progress;
  final double? value;
  final VoidCallback? onPauseResume;
  final VoidCallback? onFinish;
  final VoidCallback? onSkip;
  final bool paused;
  final bool canSkip;
  final bool busy;
  final bool showHelp;
  final String? finishLabel;

  @override
  Widget build(BuildContext context) {
    final copy = context.copy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 4,
              children: [
                activity,
                if (progress case final label?)
                  Text(label, style: context.type.labelLarge),
              ],
            ),
            if (onPauseResume != null ||
                onFinish != null ||
                onSkip != null ||
                showHelp)
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (onPauseResume != null)
                    TextButton(
                      onPressed: busy ? null : onPauseResume,
                      child: IndexedStack(
                        index: paused ? 1 : 0,
                        alignment: Alignment.center,
                        children: [Text(copy.pause), Text(copy.resume)],
                      ),
                    ),
                  if (onFinish != null)
                    TextButton(
                      onPressed: busy ? null : onFinish,
                      child: Text(finishLabel ?? copy.finish),
                    ),
                  if (onSkip != null)
                    TextButton(
                      onPressed: busy || !canSkip ? null : onSkip,
                      child: Text(copy.practiceSkipQuestion),
                    ),
                  if (showHelp)
                    IconButton(
                      tooltip: copy.help,
                      onPressed: () => showLearningHelp(context),
                      icon: const Icon(Icons.help_outline),
                    ),
                ],
              ),
          ],
        ),
        if (value case final fraction?)
          ExcludeSemantics(child: LinearProgressIndicator(value: fraction)),
      ],
    );
  }
}

class PracticePrompt extends StatelessWidget {
  const PracticePrompt(
    this.title, {
    super.key,
    this.example = '',
    this.controls,
  });

  final String title;
  final String example;
  final Widget? controls;

  @override
  Widget build(BuildContext context) => Panel(
    tinted: true,
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: example.isEmpty
                ? context.type.titleLarge
                : context.type.titleMedium,
          ),
        ),
        if (example.isNotEmpty)
          Text(example, style: context.type.headlineMedium),
        ?controls,
      ],
    ),
  );
}

class PracticeAnswer extends StatelessWidget {
  const PracticeAnswer({
    super.key,
    required this.question,
    required this.controller,
    required this.selectedChoice,
    this.label,
    this.onChoiceChanged,
    this.onTextChanged,
    this.onSubmitted,
    this.longAnswer = false,
    this.showInstruction = true,
  });

  final PracticeQuestion question;
  final TextEditingController controller;
  final String? selectedChoice, label;
  final ValueChanged<String?>? onChoiceChanged;
  final ValueChanged<String>? onTextChanged, onSubmitted;
  final bool longAnswer;
  final bool showInstruction;

  Widget _option(BuildContext context, AnswerChoice choice) {
    final selected = selectedChoice == choice.id;
    final label = Text(choice.label, style: context.type.titleMedium);
    const padding = EdgeInsets.symmetric(horizontal: 12, vertical: 8);
    if (onChoiceChanged == null) {
      return Semantics(
        selected: selected,
        child: Chip(
          label: label,
          padding: padding,
          avatar: selected
              ? Icon(
                  Icons.check,
                  size: 18,
                  color: context.color.onPrimaryContainer,
                )
              : null,
          backgroundColor: selected
              ? context.color.primaryContainer
              : context.color.surface,
          side: BorderSide(
            color: selected
                ? context.color.primary
                : context.color.outlineVariant,
          ),
        ),
      );
    }
    return ChoiceChip(
      label: label,
      padding: padding,
      selected: selected,
      onSelected: (value) => onChoiceChanged!(value ? choice.id : null),
    );
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.copy;
    if (question.format.isIndexed) {
      return IndexedAnswer(
        key: ValueKey(question.id),
        question: question,
        value: selectedChoice,
        label: label,
        showInstruction: showInstruction,
        onChanged: onChoiceChanged,
      );
    }
    if (question.format == AnswerFormat.choice) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          if (showInstruction || label != null)
            Text(label ?? copy.chooseOne, style: context.type.titleMedium),
          Wrap(
            runSpacing: 8,
            spacing: 8,
            children: [
              for (final choice in question.choices) _option(context, choice),
            ],
          ),
          if (selectedChoice != null &&
              !question.choices.any((c) => c.id == selectedChoice))
            SelectableText(selectedChoice!),
        ],
      );
    }
    final readOnly = onTextChanged == null && onSubmitted == null;
    final multiline = longAnswer || question.format == AnswerFormat.longAnswer;
    return TextField(
      controller: controller,
      readOnly: readOnly,
      autocorrect: question.format != AnswerFormat.dictation,
      enableSuggestions: question.format != AnswerFormat.dictation,
      maxLength: multiline ? 500 : 120,
      minLines: multiline ? 2 : 1,
      maxLines: readOnly
          ? null
          : multiline
          ? 4
          : 1,
      keyboardType: multiline
          ? TextInputType.multiline
          : question.format == AnswerFormat.number
          ? const TextInputType.numberWithOptions(decimal: true, signed: true)
          : TextInputType.text,
      textInputAction: multiline
          ? TextInputAction.newline
          : TextInputAction.done,
      onSubmitted: onSubmitted,
      onChanged: onTextChanged,
      decoration: InputDecoration(
        labelText: label == null
            ? copy.answerLabel
            : [label, ?question.unit].join(' · '),
        helperText: !readOnly && question.format == AnswerFormat.fraction
            ? copy.practiceFractionFormat
            : null,
        helperMaxLines: 3,
        suffixText: label == null ? question.unit : null,
        counterText: '',
      ),
    );
  }
}

class PracticeActions extends StatelessWidget {
  const PracticeActions({super.key, required this.primary, this.secondary});

  final Widget primary;
  final Widget? secondary;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      const Divider(height: 1),
      Wrap(
        alignment: secondary == null
            ? WrapAlignment.end
            : WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [?secondary, primary],
      ),
    ],
  );
}
