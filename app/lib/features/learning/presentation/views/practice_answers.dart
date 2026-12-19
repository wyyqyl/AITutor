import 'package:ai_tutor/core/ui/answer_choices.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/practice_contract.dart';

class PracticeChoiceAnswer extends StatefulWidget {
  const PracticeChoiceAnswer({
    super.key,
    required this.question,
    required this.selection,
    required this.result,
    required this.submitted,
    this.onChanged,
  });

  final PracticeQuestion question;
  final String? selection;
  final PracticeResult? result;
  final bool submitted;
  final ValueChanged<String?>? onChanged;

  @override
  State<PracticeChoiceAnswer> createState() => _PracticeChoiceAnswerState();
}

class _PracticeChoiceAnswerState extends State<PracticeChoiceAnswer> {
  int? _activeSlot;
  String? _previousOrder;

  @override
  Widget build(BuildContext context) {
    final question = widget.question;
    final choice = question.format;
    final slots = question.answerSlots;
    final c = context.copy;
    final response = widget.selection?.split(',') ?? const <String>[];
    final expected = _expectedIds(widget.selection, widget.result);
    final options = question.choices
        .where((item) => item.group == null)
        .toList();
    final targets = question.choices
        .where((item) => item.group == 'target')
        .toList();
    final labels = {for (final item in question.choices) item.id: item.label};
    final editable = widget.onChanged != null;

    if (choice == AnswerFormat.choice ||
        choice == AnswerFormat.multipleChoice) {
      final multiple = choice == AnswerFormat.multipleChoice;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (editable && multiple) Text(c.exerciseChooseMany),
          for (final (index, item) in options.indexed)
            _option(
              context,
              mark: multiple
                  ? Icon(
                      response.contains(item.id)
                          ? Icons.check_box
                          : Icons.check_box_outline_blank,
                      size: 20,
                    )
                  : Text(String.fromCharCode(65 + index)),
              label: item.label,
              selected: response.contains(item.id),
              correct: expected.contains(item.id),
              wrong:
                  response.contains(item.id) &&
                  !expected.contains(item.id) &&
                  widget.result?.outcome == PracticeOutcome.incorrect,
              onPressed: !editable
                  ? null
                  : () {
                      if (!multiple) {
                        widget.onChanged!(item.id);
                        return;
                      }
                      final updated = [
                        ...response.where((id) => id != item.id),
                        if (!response.contains(item.id)) item.id,
                      ];
                      widget.onChanged!(
                        updated.isEmpty ? null : updated.join(','),
                      );
                    },
            ),
        ],
      );
    }

    bool? status(int index, String selected) =>
        index < expected.length ? selected == expected[index] : null;
    if (choice == AnswerFormat.ordering) {
      final order = response.isEmpty
          ? options.map((item) => item.id).toList()
          : response;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (editable)
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  c.exerciseOrderInstruction,
                  style: context.type.bodyMedium,
                ),
                TextButton.icon(
                  icon: const Icon(Icons.undo),
                  label: Text(c.undoOrder),
                  onPressed: _previousOrder == null
                      ? null
                      : () {
                          widget.onChanged!(_previousOrder);
                          setState(() => _previousOrder = null);
                        },
                ),
              ],
            ),
          OrderedAnswers<String>(
            order: order,
            vertical: true,
            label: (id) => labels[id] ?? id,
            onChanged: editable
                ? (ids) {
                    setState(() => _previousOrder = order.join(','));
                    widget.onChanged!(ids.join(','));
                  }
                : null,
            positionFeedback: (index) => switch (status(index, order[index])) {
              final correct? => _GradeIcon(correct),
              null => null,
            },
          ),
        ],
      );
    }

    final values = List.generate(
      slots,
      (index) => index < response.length ? response[index] : '',
    );
    final firstEmpty = values.indexOf('');
    final active = _activeSlot ?? (firstEmpty < 0 ? 0 : firstEmpty);
    final matching = choice == AnswerFormat.matching;
    void pick(int index, String id) {
      if (!editable || values[index] == id) return;
      final previous = matching ? values.indexOf(id) : -1;
      if (previous >= 0) values[previous] = values[index];
      values[index] = id;
      final firstEmpty = values.indexOf('');
      setState(() => _activeSlot = firstEmpty < 0 ? index : firstEmpty);
      widget.onChanged!(values.join(','));
    }

    Widget bank(List<AnswerChoice> items) => LayoutBuilder(
      builder: (context, constraints) {
        final columns =
            (constraints.maxWidth / MediaQuery.textScalerOf(context).scale(140))
                .floor()
                .clamp(1, 4);
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final item in items)
              SizedBox(
                key: ValueKey(('bank', item.id)),
                width: (constraints.maxWidth - 8 * (columns - 1)) / columns,
                child: _button(
                  context,
                  Text(item.label, textAlign: TextAlign.center),
                  selected: slots > 0 && values[active] == item.id,
                  onPressed: editable && slots > 0
                      ? () => pick(active, item.id)
                      : null,
                ),
              ),
          ],
        );
      },
    );

    if (choice == AnswerFormat.wordBank) {
      final sections = question.prompt.split('\n\n');
      final sentence = sections.removeLast().split('____');
      final style = context.type.titleLarge;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Semantics(
            header: true,
            child: Text.rich(
              TextSpan(
                children: [
                  if (sections.isNotEmpty)
                    TextSpan(text: '${sections.join('\n\n')}\n\n'),
                  for (final (index, part) in sentence.indexed) ...[
                    if (index > 0)
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 3,
                            vertical: 3,
                          ),
                          child: Semantics(
                            key: ValueKey(('blank', index)),
                            label: c.exerciseBlank(index),
                            child: _button(
                              context,
                              Wrap(
                                spacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text('$index'),
                                  if (labels[values[index - 1]]
                                      case final word?)
                                    Text(word),
                                  if (status(index - 1, values[index - 1])
                                      case final correct?)
                                    _GradeIcon(correct),
                                ],
                              ),
                              selected: editable && active == index - 1,
                              onPressed: editable
                                  ? () =>
                                        setState(() => _activeSlot = index - 1)
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    TextSpan(text: part),
                  ],
                ],
              ),
              style: style,
            ),
          ),
          if (!widget.submitted && slots > 0) ...[
            if (editable)
              Text(
                c.practiceChooseWord(c.exerciseBlank(active + 1)),
                style: context.type.bodySmall,
              ),
            bank(options),
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (matching && !widget.submitted && slots > 0) ...[
          if (editable)
            Text(
              c.exerciseChooseFor(options[active].label),
              style: context.type.bodySmall,
            ),
          bank(targets),
        ],
        for (final (index, item) in options.indexed)
          Panel(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (matching)
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: Text(item.label, style: context.type.bodyLarge),
                      ),
                      const Icon(Icons.arrow_forward, size: 18),
                      Expanded(
                        child: Semantics(
                          key: ValueKey(('match', index)),
                          label: item.label,
                          child: _button(
                            context,
                            Text(
                              labels[values[index]] ??
                                  (editable ? c.practicePickMatch : '—'),
                            ),
                            selected: editable && active == index,
                            onPressed: editable
                                ? () => setState(() => _activeSlot = index)
                                : null,
                          ),
                        ),
                      ),
                      if (status(index, values[index]) case final correct?)
                        _GradeIcon(correct),
                    ],
                  )
                else
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    runSpacing: 4,
                    spacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(item.label, style: context.type.bodyLarge),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final target in targets)
                            Semantics(
                              label: item.label,
                              child: _button(
                                context,
                                Text(target.label),
                                selected: values[index] == target.id,
                                onPressed: editable
                                    ? () => pick(index, target.id)
                                    : null,
                              ),
                            ),
                          if (status(index, values[index]) case final correct?)
                            _GradeIcon(correct),
                        ],
                      ),
                    ],
                  ),
                if (status(index, values[index]) == false)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 4),
                    child: Text(
                      '${c.exerciseAnswer}: ${labels[expected[index]]}',
                      style: context.type.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

List<String> _expectedIds(String? selection, PracticeResult? result) {
  final answer =
      result?.feedback?.correctResponse ??
      (result?.outcome == PracticeOutcome.correct ? selection : null);
  return answer?.split(',') ?? const [];
}

Widget _option(
  BuildContext context, {
  required Widget mark,
  required String label,
  required bool selected,
  required bool correct,
  required bool wrong,
  required VoidCallback? onPressed,
}) {
  final c = context.copy;
  final status = correct
      ? c.exerciseAnswer
      : wrong
      ? c.answerLabel
      : null;
  final ink = correct
      ? successColor(context)
      : wrong
      ? context.color.error
      : null;
  final caption = status == null
      ? null
      : Text(status, style: context.type.labelSmall?.copyWith(color: ink));
  return _button(
    context,
    LayoutBuilder(
      builder: (context, constraints) {
        final inline =
            constraints.maxWidth >= MediaQuery.textScalerOf(context).scale(410);
        return Row(
          spacing: 12,
          children: [
            ExcludeSemantics(child: mark),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: context.type.bodyLarge),
                  if (!inline) ?caption,
                ],
              ),
            ),
            if (status != null)
              _GradeIcon(correct)
            else if (selected)
              const Icon(Icons.check),
            if (inline) ?caption,
          ],
        );
      },
    ),
    selected: selected,
    accent: ink,
    onPressed: onPressed,
  );
}

Widget _button(
  BuildContext context,
  Widget child, {
  required bool selected,
  required VoidCallback? onPressed,
  Color? accent,
}) {
  final color = context.color;
  final background = accent != null
      ? Color.alphaBlend(accent.withValues(alpha: .13), color.surface)
      : selected
      ? answerSelectionColor(context)
      : color.surface;
  return Semantics(
    selected: selected,
    child: OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        foregroundColor: color.onSurface,
        disabledForegroundColor: color.onSurface,
        backgroundColor: background,
        disabledBackgroundColor: background,
        side: BorderSide(
          color: accent ?? (selected ? color.primary : color.outline),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      child: child,
    ),
  );
}

class _GradeIcon extends StatelessWidget {
  const _GradeIcon(this.correct);

  final bool correct;

  @override
  Widget build(BuildContext context) => Icon(
    correct ? Icons.check_circle_outline : Icons.close,
    color: correct ? successColor(context) : context.color.error,
    size: 20,
    semanticLabel: correct
        ? context.copy.correct
        : context.copy.practiceIncorrect,
  );
}

class PracticeFeedback extends StatelessWidget {
  const PracticeFeedback({
    super.key,
    required this.result,
    required this.question,
    required this.selection,
    this.savedOnly = false,
    this.maxMarks,
    this.action,
  });

  final PracticeResult? result;
  final PracticeQuestion question;
  final String? selection;
  final bool savedOnly;
  final int? maxMarks;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final grade = savedOnly ? null : result;
    final correct = grade?.outcome == PracticeOutcome.correct;
    final expected = _expectedIds(selection, grade);
    final actual = selection?.split(',') ?? const <String>[];
    final total = question.answerSlots;
    final partCount =
        total > 1 && expected.length == total && actual.length == total
        ? List.generate(
            total,
            (i) => actual[i] == expected[i],
          ).where((hit) => hit).length
        : null;
    final partlyCorrect = !correct && partCount != null && partCount > 0;
    final incorrect =
        grade?.outcome == PracticeOutcome.incorrect && !partlyCorrect;
    final accent = correct
        ? successColor(context)
        : incorrect
        ? context.color.error
        : context.color.onSurfaceVariant;
    final heading = grade == null
        ? c.timedAnswerSaved
        : grade.skippedAudio
        ? c.practiceAudioSkipped
        : correct
        ? c.correct
        : partCount != null
        ? c.practicePartsCorrect(partCount, total)
        : switch (grade.outcome) {
            PracticeOutcome.incorrect => c.practiceNotQuite,
            PracticeOutcome.partial => c.practicePartial,
            PracticeOutcome.unassessed =>
              grade.aiSuggestion == null || grade.recognitionText != null
                  ? c.needsReview
                  : c.exerciseAiSuggestion(grade.aiSuggestion!.name),
            PracticeOutcome.correct => c.correct,
          };
    final labels = {
      for (final choice in question.choices) choice.id: choice.label,
    };
    final correction =
        incorrect || partlyCorrect || grade?.outcome == PracticeOutcome.partial
        ? switch (question.format) {
            AnswerFormat.ordering when expected.isNotEmpty =>
              '${c.exerciseCorrectOrder}: ${expected.map((id) => labels[id] ?? id).join(' → ')}',
            AnswerFormat.wordBank when expected.isNotEmpty =>
              '${c.exerciseAnswer}: ${expected.indexed.map((item) => '${item.$1 + 1}. ${labels[item.$2]}').join(' · ')}',
            AnswerFormat.fillBlanks || AnswerFormat.graphPlotting
                when grade?.feedback != null =>
              '${c.exerciseAnswer} · ${grade!.feedback!.correctResponse}',
            _ => null,
          }
        : null;
    return Semantics(
      liveRegion: true,
      child: Panel(
        tinted: correct,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Row(
              spacing: 8,
              children: [
                Icon(
                  correct
                      ? Icons.check_circle_outline
                      : incorrect
                      ? Icons.close
                      : Icons.info_outline,
                  color: accent,
                  size: 20,
                ),
                Expanded(
                  child: Text(
                    heading,
                    style: context.type.titleMedium?.copyWith(color: accent),
                  ),
                ),
              ],
            ),
            if (correct && partCount != null)
              Text(c.practicePartsCorrect(partCount, total)),
            if (grade?.earnedMarks case final earned? when maxMarks != null)
              Text(c.exerciseEarnedMarks(earned.toDouble(), maxMarks!)),
            if (grade?.recognitionText case final text?)
              Text(
                c.exerciseRecognition(
                  text,
                  (100 * (grade!.recognitionConfidence ?? 0)).round(),
                ),
              ),
            for (final criterion
                in grade?.aiCriteria ?? const <RubricFeedback>[])
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${criterion.criterion} · ${criterion.marks}/${criterion.maximum}',
                    style: context.type.labelLarge,
                  ),
                  Text(criterion.feedback),
                ],
              ),
            if (correction != null) Text(correction),
            if (grade?.feedback?.explanation case final explanation?)
              Text(explanation),
            if (grade?.assisted == true)
              Text(c.practiceAssisted, style: context.type.bodySmall),
            ?action,
          ],
        ),
      ),
    );
  }
}
