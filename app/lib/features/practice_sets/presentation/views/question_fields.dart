import 'dart:convert';

import 'package:ai_tutor/core/ui/answer_choices.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/core/ui/question_labels.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/practice_set_models.dart';

class QuestionFields extends StatelessWidget {
  const QuestionFields({
    super.key,
    required this.item,
    required this.change,
    required this.busy,
    this.paper = false,
    this.chineseDictation = false,
  });

  final PracticeQuestionDraft item;
  final ValueChanged<PracticeQuestionDraft> change;
  final bool busy, paper, chineseDictation;

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final format = item.format;
    final dictation = format == 'dictation';
    final calculation = item.calculation;
    final parts = item.blankAnswers.isNotEmpty
        ? item.blankAnswers.length
        : item.correctChoices.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        if (!dictation)
          _section(
            context,
            c.exerciseQuestionText,
            calculation != null
                ? _calculation(context, calculation)
                : Semantics(
                    label: c.exerciseQuestionText,
                    child: TextFormField(
                      initialValue: item.prompt,
                      enabled: !busy,
                      minLines: 1,
                      maxLines: 6,
                      decoration: const InputDecoration(),
                      validator: (value) {
                        final text = value?.trim() ?? '';
                        final blanks = '____'.allMatches(text).length;
                        return text.replaceAll('____', '').trim().length < 4 ||
                                text.length > 500 ||
                                ((format == 'fill_blank' ||
                                        format == 'word_bank') &&
                                    (blanks < 1 || blanks > 4))
                            ? c.practiceCheckFields
                            : null;
                      },
                      onChanged: (value) {
                        if (format == 'fill_blank') {
                          final count = '____'
                              .allMatches(value)
                              .length
                              .clamp(1, 4);
                          final previous = item.blankAnswers.isEmpty
                              ? [
                                  [item.answer ?? '', ...item.variants],
                                ]
                              : item.blankAnswers;
                          change(
                            item.copyWith(
                              prompt: value.trim(),
                              answer: count == 1
                                  ? previous.first.firstOrNull ?? ''
                                  : null,
                              variants: count == 1
                                  ? previous.first.skip(1).toList()
                                  : [],
                              blankAnswers: count == 1
                                  ? []
                                  : List.generate(
                                      count,
                                      (i) => i < previous.length
                                          ? previous[i]
                                          : [''],
                                    ),
                              partMarks: count == parts ? item.partMarks : [],
                            ),
                          );
                          return;
                        }
                        if (format != 'word_bank') {
                          change(item.copyWith(prompt: value.trim()));
                          return;
                        }
                        final blanks = '____'
                            .allMatches(value)
                            .length
                            .clamp(1, 4);
                        change(
                          item.copyWith(
                            prompt: value.trim(),
                            correctChoices: List.generate(blanks, _keyAt),
                          ),
                        );
                      },
                    ),
                  ),
            trailing: MetadataBadge(exerciseFormatLabels(context)[format]!),
          ),
        if (calculation == null) _answers(context),
        if (const {'image_choice', 'label_diagram', 'drawing'}.contains(format))
          _interaction(context),
        if (format == 'listening')
          _text(
            context,
            c.exerciseAudioScript,
            item.audioScript ?? '',
            (value) => change(item.copyWith(audioScript: value)),
            limit: 160,
            minLines: 2,
          ),
        LayoutBuilder(
          builder: (context, constraints) {
            final fields = [
              _skillField(context, c.exercisePrimarySkill, item.primarySkill, (
                value,
              ) {
                change(item.copyWith(primarySkill: value));
              }),
              _skillField(
                context,
                c.exerciseSecondarySkill,
                item.secondarySkill,
                (value) => change(item.copyWith(secondarySkill: value)),
                primaryRequired: true,
              ),
            ];
            return constraints.maxWidth < 480
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: fields,
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      for (final field in fields) Expanded(child: field),
                    ],
                  );
          },
        ),
        if (item.sourceQuote case final quote?)
          Text(c.practiceSourceQuote(quote), style: context.type.bodySmall),
        if (paper ||
            parts > 1 ||
            item.rubric.isNotEmpty ||
            item.hint != null ||
            item.explanation != null)
          _section(
            context,
            c.exerciseMarking,
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                if (paper || parts > 1 || item.rubric.isNotEmpty)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SizedBox(
                      width: MediaQuery.textScalerOf(context).scale(146),
                      child: TextFormField(
                        initialValue: item.marks.toString(),
                        enabled: !busy,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(labelText: c.exerciseMarks),
                        validator: (value) {
                          final marks = int.tryParse(value ?? '');
                          return marks == null || marks < 1 || marks > 10
                              ? c.practiceCheckFields
                              : null;
                        },
                        onChanged: (value) => change(
                          item.copyWith(marks: int.tryParse(value) ?? 0),
                        ),
                      ),
                    ),
                  ),
                if (item.hint case final hint?)
                  _text(
                    context,
                    c.hint,
                    hint,
                    (value) => change(item.copyWith(hint: value)),
                    limit: 250,
                    optional: true,
                  ),
                if (item.hint != null && !paper) ...[
                  for (final (index, hint) in item.moreHints.indexed)
                    _text(
                      context,
                      c.exerciseNextHint,
                      hint,
                      (value) {
                        final hints = [...item.moreHints]..[index] = value;
                        change(item.copyWith(moreHints: hints));
                      },
                      limit: 250,
                      optional: true,
                    ),
                  if (item.moreHints.length < 2)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: busy
                            ? null
                            : () => change(
                                item.copyWith(
                                  moreHints: [...item.moreHints, ''],
                                ),
                              ),
                        icon: const Icon(Icons.add),
                        label: Text(c.exerciseAddHint),
                      ),
                    ),
                ],
                if (parts > 1 &&
                    const {
                      'multiple_choice',
                      'matching',
                      'classification',
                      'ordering',
                      'word_bank',
                      'fill_blank',
                    }.contains(format)) ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(c.exercisePartialCredit),
                    value: item.partialCredit,
                    onChanged: busy
                        ? null
                        : (enabled) => change(
                            item.copyWith(
                              partialCredit: enabled,
                              partMarks: enabled ? item.partMarks : [],
                            ),
                          ),
                  ),
                  if (item.partialCredit)
                    _weights(
                      context,
                      parts,
                      item.partMarks,
                      (marks) => change(item.copyWith(partMarks: marks)),
                    ),
                ],
                if (item.explanation case final explanation?)
                  _text(
                    context,
                    c.exerciseExplanation,
                    explanation,
                    (value) => change(item.copyWith(explanation: value)),
                    limit: 500,
                    optional: true,
                  ),
              ],
            ),
          ),
        if (!paper && !dictation && item.hint == null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              icon: const Icon(Icons.lightbulb_outline),
              label: Text(c.exerciseAddHint),
              onPressed: busy ? null : () => change(item.copyWith(hint: '')),
            ),
          ),
      ],
    );
  }

  Widget _skillField(
    BuildContext context,
    String label,
    String? skill,
    ValueChanged<String?> update, {
    bool primaryRequired = false,
  }) => TextFormField(
    initialValue: skill,
    enabled: !busy,
    maxLength: 64,
    decoration: InputDecoration(labelText: label, counterText: ''),
    validator: (value) {
      final text = value?.trim() ?? '';
      if (text.isEmpty) return null;
      if (primaryRequired && item.primarySkill == null) {
        return context.copy.exercisePrimarySkillRequired;
      }
      return text.characters.length < 2
          ? context.copy.practiceCheckFields
          : null;
    },
    onChanged: (value) {
      final text = value.trim();
      update(text.isEmpty ? null : text);
    },
  );

  Widget _section(
    BuildContext context,
    String title,
    Widget content, {
    Widget? trailing,
  }) {
    final heading = Semantics(
      header: true,
      child: Text(title, style: context.type.titleSmall),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 5,
      children: [
        if (trailing == null)
          heading
        else
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [heading, trailing],
          ),
        content,
      ],
    );
  }

  Widget _calculation(BuildContext context, PracticeCalculation calculation) {
    final c = context.copy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text(
          calculationExpression(calculation),
          style: context.type.titleMedium,
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (index, number) in calculation.operands.indexed)
              SizedBox(
                width: 104 * MediaQuery.textScalerOf(context).scale(14) / 14,
                child: TextFormField(
                  initialValue: number < 0 ? '' : number.toString(),
                  enabled: !busy,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: c.practiceOperand(index + 1),
                  ),
                  validator: (value) {
                    final number = int.tryParse(value ?? '');
                    return number == null || number < 0 || number > 9999
                        ? c.practiceCheckFields
                        : null;
                  },
                  onChanged: (value) {
                    final operands = [...calculation.operands]
                      ..[index] = int.tryParse(value) ?? -1;
                    change(
                      item.copyWith(
                        calculation: calculation.copyWith(operands: operands),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _answers(BuildContext context) {
    final c = context.copy;
    return switch (item.format) {
      'single_choice' ||
      'multiple_choice' ||
      'listening' ||
      'select_text' ||
      'image_choice' => _section(context, c.exerciseAnswers, _choices(context)),
      'true_false' => _section(
        context,
        c.exerciseAnswer,
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final (index, choice) in item.choices.indexed)
              ChoiceChip(
                label: Text(choice),
                selected: item.correctChoice == index,
                onSelected: busy
                    ? null
                    : (selected) {
                        if (selected) {
                          change(item.copyWith(correctChoice: index));
                        }
                      },
              ),
          ],
        ),
      ),
      'matching' || 'classification' || 'label_diagram' => _mapping(context),
      'ordering' => _ordering(context),
      'word_bank' => _bank(context),
      'fill_blank' when item.blankAnswers.isNotEmpty => _textBlanks(context),
      'table_completion' || 'multi_step' => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [_interaction(context), _textBlanks(context)],
      ),
      'graph_plotting' => _plot(context),
      'read_aloud' => const SizedBox.shrink(),
      _ => _writtenAnswer(context),
    };
  }

  Widget _interaction(BuildContext context) {
    final c = context.copy;
    final table = item.format == 'table_completion';
    final steps = item.format == 'multi_step';
    final data = item.interaction ?? const ExerciseInteraction();
    ExerciseInteraction? parse(String value) {
      final lines = value
          .split('\n')
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList();
      if (steps) {
        return lines.length >= 2 && lines.length <= 4
            ? data.copyWith(steps: lines)
            : null;
      }
      if (table) {
        final rows = lines
            .map((line) => line.split('|').map((part) => part.trim()).toList())
            .toList();
        if (rows.length < 2 ||
            rows.length > 7 ||
            rows.first.length < 2 ||
            rows.first.length > 5 ||
            rows.any((row) => row.length != rows.first.length)) {
          return null;
        }
        final blanks = rows
            .expand((row) => row)
            .where((cell) => cell == '____')
            .length;
        return blanks >= 1 && blanks <= 4 ? data.copyWith(table: rows) : null;
      }
      try {
        final parsed = ExerciseInteraction.fromJson(
          jsonDecode(value) as Map<String, dynamic>,
        );
        bool validPoint(List<int> point) =>
            point.length == 2 &&
            point.every((coordinate) => coordinate >= 0 && coordinate <= 20);
        final validFigures = parsed.figures.every(
          (figure) =>
              figure.paths.isNotEmpty &&
              figure.paths.length <= 12 &&
              figure.paths.every(
                (path) =>
                    path.length >= 2 &&
                    path.length <= 20 &&
                    path.every(validPoint),
              ),
        );
        final validCount = switch (item.format) {
          'image_choice' =>
            parsed.figures.length == item.choices.length &&
                parsed.hotspots.isEmpty,
          'label_diagram' =>
            parsed.figures.length == 1 &&
                parsed.hotspots.length == item.choices.length,
          _ => parsed.figures.length <= 1 && parsed.hotspots.isEmpty,
        };
        return validFigures && validCount && parsed.hotspots.every(validPoint)
            ? parsed
            : null;
      } on Object {
        return null;
      }
    }

    return TextFormField(
      initialValue: table
          ? data.table.map((row) => row.join(' | ')).join('\n')
          : steps
          ? data.steps.join('\n')
          : item.interaction == null
          ? ''
          : const JsonEncoder.withIndent('  ').convert({
              if (data.figures.isNotEmpty)
                'figures': data.figures
                    .map((figure) => figure.toJson())
                    .toList(),
              if (data.hotspots.isNotEmpty) 'hotspots': data.hotspots,
            }),
      enabled: !busy,
      minLines: 2,
      maxLines: 8,
      decoration: InputDecoration(
        labelText: table
            ? c.exerciseTable
            : steps
            ? c.exerciseSteps
            : c.exerciseFigureData,
        helperText: table
            ? c.exerciseTableEditor
            : steps
            ? c.exerciseStepsEditor
            : c.exerciseFigureEditor,
        helperMaxLines: 3,
      ),
      validator: (value) =>
          parse(value ?? '') == null &&
              !(item.format == 'drawing' && (value ?? '').trim().isEmpty)
          ? c.practiceCheckFields
          : null,
      onChanged: (value) {
        final parsed = parse(value);
        if (parsed == null) {
          if (item.format == 'drawing' && value.trim().isEmpty) {
            change(item.copyWith(interaction: null));
          }
          return;
        }
        final count = table
            ? parsed.table
                  .expand((row) => row)
                  .where((cell) => cell == '____')
                  .length
            : parsed.steps.length;
        change(
          item.copyWith(
            interaction: parsed,
            blankAnswers: table || steps
                ? List.generate(
                    count,
                    (i) => i < item.blankAnswers.length
                        ? item.blankAnswers[i]
                        : [''],
                  )
                : [],
            partMarks: count == item.blankAnswers.length ? item.partMarks : [],
          ),
        );
      },
    );
  }

  Widget _plot(BuildContext context) {
    final c = context.copy;
    final data = item.interaction ?? const ExerciseInteraction(grid: [8, 8]);
    final grid = data.grid ?? const [8, 8];
    List<List<int>>? parse(String value) {
      final points = <List<int>>[];
      for (final entry in value.split(';')) {
        final coordinates = entry
            .split(',')
            .map((part) => int.tryParse(part.trim()))
            .toList();
        if (coordinates.length != 2 ||
            coordinates.any((number) => number == null || number < 0)) {
          return null;
        }
        if (coordinates[0]! > grid[0] || coordinates[1]! > grid[1]) return null;
        points.add(coordinates.cast<int>());
      }
      return points.length <= 8 ? points : null;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (var i = 0; i < 2; i++)
              SizedBox(
                width: 124,
                child: TextFormField(
                  initialValue: '${grid[i]}',
                  enabled: !busy,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: i == 0 ? c.exerciseXAxis : c.exerciseYAxis,
                  ),
                  validator: (value) {
                    final number = int.tryParse(value ?? '');
                    return number == null || number < 2 || number > 12
                        ? c.practiceCheckFields
                        : null;
                  },
                  onChanged: (value) {
                    final number = int.tryParse(value);
                    if (number == null || number < 2 || number > 12) return;
                    final bounds = [...grid]..[i] = number;
                    change(
                      item.copyWith(interaction: data.copyWith(grid: bounds)),
                    );
                  },
                ),
              ),
          ],
        ),
        TextFormField(
          initialValue: item.plotPoints
              .map((point) => point.join(','))
              .join('; '),
          enabled: !busy,
          decoration: InputDecoration(labelText: c.exercisePlotAnswer),
          validator: (value) =>
              parse(value ?? '') == null ? c.practiceCheckFields : null,
          onChanged: (value) => change(
            item.copyWith(interaction: data, plotPoints: parse(value) ?? []),
          ),
        ),
      ],
    );
  }

  Widget _textBlanks(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 10,
    children: [
      for (final (index, variants) in item.blankAnswers.indexed)
        TextFormField(
          key: ValueKey(index),
          initialValue: variants.join(' | '),
          enabled: !busy,
          decoration: InputDecoration(
            labelText: context.copy.exerciseBlank(index + 1),
            helperText: context.copy.exerciseBlankVariants,
          ),
          validator: (value) {
            final entries =
                value?.split('|').map((entry) => entry.trim()).toList() ?? [];
            return entries.isEmpty ||
                    entries.length > 5 ||
                    entries.any((entry) => entry.isEmpty || entry.length > 120)
                ? context.copy.practiceCheckFields
                : null;
          },
          onChanged: (value) {
            final answers = [
              ...item.blankAnswers,
            ]..[index] = value.split('|').map((entry) => entry.trim()).toList();
            change(item.copyWith(blankAnswers: answers));
          },
        ),
    ],
  );

  Widget _weights(
    BuildContext context,
    int count,
    List<int> values,
    ValueChanged<List<int>> save,
  ) {
    final c = context.copy;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (var i = 0; i < count; i++)
          SizedBox(
            width: 120,
            child: TextFormField(
              key: ValueKey((count, i)),
              initialValue: i < values.length && values[i] > 0
                  ? '${values[i]}'
                  : '',
              enabled: !busy,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: c.exercisePartWeight(i + 1),
              ),
              validator: (_) =>
                  values.isNotEmpty &&
                      (values.any((value) => value <= 0) ||
                          values.fold(0, (sum, weight) => sum + weight) !=
                              item.marks)
                  ? c.practiceCheckFields
                  : null,
              onChanged: (value) {
                final next = List.generate(
                  count,
                  (index) => index < values.length ? values[index] : 0,
                );
                next[i] = int.tryParse(value) ?? 0;
                save(next.every((weight) => weight == 0) ? [] : next);
              },
            ),
          ),
      ],
    );
  }

  Widget _writtenAnswer(BuildContext context) {
    final c = context.copy;
    final long = const {
      'long_answer',
      'spoken_answer',
      'drawing',
    }.contains(item.format);
    final dictation = item.format == 'dictation';
    final label = dictation
        ? c.dictationWord
        : long
        ? c.exerciseSampleAnswer
        : c.exerciseAnswer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        _section(
          context,
          label,
          _text(
            context,
            label,
            item.answer ?? '',
            (value) => change(item.copyWith(answer: value)),
            limit: dictation
                ? 48
                : long
                ? 500
                : 120,
            minLines: long ? 2 : 1,
            keyboardType: item.format == 'numeric_answer'
                ? const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  )
                : null,
            labeled: false,
            showHint: false,
            style: dictation && chineseDictation
                ? chineseDictationStyle(context.type.titleMedium)
                : null,
          ),
          trailing: dictation ? MetadataBadge(c.dictation) : null,
        ),
        if (item.variants.isNotEmpty)
          _section(
            context,
            c.exerciseAlsoAccept,
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 5,
              children: [
                for (final (i, variant) in item.variants.indexed)
                  _text(context, c.exerciseVariant(i + 1), variant, (value) {
                    final variants = [...item.variants]..[i] = value;
                    change(item.copyWith(variants: variants));
                  }, labeled: false),
              ],
            ),
          ),
        if (long || item.format == 'short_answer')
          _section(
            context,
            c.exerciseRubricTitle,
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 5,
              children: [
                for (final (i, criterion) in item.rubric.indexed)
                  Row(
                    children: [
                      Expanded(
                        child: _text(
                          context,
                          c.exerciseCriterion(i + 1),
                          criterion,
                          (value) {
                            final rubric = [...item.rubric]..[i] = value;
                            change(item.copyWith(rubric: rubric));
                          },
                          labeled: false,
                        ),
                      ),
                      if (!long || item.rubric.length > 1)
                        IconButton(
                          tooltip: c.exerciseRemoveCriterion,
                          onPressed: busy
                              ? null
                              : () {
                                  final rubric = [...item.rubric]..removeAt(i);
                                  change(
                                    item.copyWith(
                                      rubric: rubric,
                                      rubricMarks: [],
                                    ),
                                  );
                                },
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                    ],
                  ),
                if (item.rubric.isNotEmpty)
                  _weights(
                    context,
                    item.rubric.length,
                    item.rubricMarks,
                    (marks) => change(item.copyWith(rubricMarks: marks)),
                  ),
                if (item.rubric.length < 5)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      label: Text(c.exerciseAddCriterion),
                      icon: const Icon(Icons.add),
                      onPressed: busy
                          ? null
                          : () => change(
                              item.copyWith(
                                rubric: [...item.rubric, ''],
                                rubricMarks: [],
                              ),
                            ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _choices(BuildContext context) {
    final c = context.copy;
    final multiple = const {
      'multiple_choice',
      'select_text',
    }.contains(item.format);
    final fields = Column(
      spacing: 8,
      children: [
        for (final (i, choice) in item.choices.indexed)
          Row(
            children: [
              Tooltip(
                message: c.exerciseMarkCorrect(i + 1),
                child: multiple
                    ? Checkbox(
                        value: item.correctChoices.contains(i),
                        onChanged: busy
                            ? null
                            : (selected) {
                                final keys = {...item.correctChoices};
                                if (selected == true) {
                                  keys.add(i);
                                } else {
                                  keys.remove(i);
                                }
                                change(
                                  item.copyWith(
                                    correctChoices: keys.toList()..sort(),
                                  ),
                                );
                              },
                      )
                    : Radio<int>(value: i, enabled: !busy),
              ),
              Expanded(child: _choice(context, i, choice)),
            ],
          ),
        if (multiple)
          _validate(
            context,
            item.correctChoices.length >=
                    (item.format == 'select_text' ? 1 : 2) &&
                item.correctChoices.length < item.choices.length,
          ),
      ],
    );
    return multiple
        ? fields
        : RadioGroup<int>(
            groupValue: item.correctChoice,
            onChanged: (value) {
              if (!busy) change(item.copyWith(correctChoice: value));
            },
            child: fields,
          );
  }

  Widget _mapping(BuildContext context) {
    final c = context.copy;
    final matching =
        item.format == 'matching' || item.format == 'label_diagram';
    final targetLabel = matching ? c.exerciseMatches : c.exerciseCategory;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        _section(
          context,
          matching ? c.exerciseTargets : c.exerciseCategories,
          _fieldGrid(
            columns: matching ? 2 : 3,
            minWidth: matching ? 210 : 85,
            fields: [
              for (final (i, target) in item.targets.indexed)
                _text(context, c.exerciseTarget(i + 1), target, (value) {
                  final targets = [...item.targets]..[i] = value;
                  change(item.copyWith(targets: targets));
                }, labeled: false),
            ],
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final scaler = MediaQuery.textScalerOf(context);
            final columns = constraints.maxWidth >= scaler.scale(510);
            Widget row(Widget left, Widget right) => Row(
              spacing: 8,
              children: [
                Expanded(child: left),
                Expanded(child: right),
              ],
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: columns ? 5 : 9,
              children: [
                if (columns)
                  row(
                    _columnLabel(context, c.exerciseItem),
                    _columnLabel(context, targetLabel),
                  )
                else
                  _columnLabel(
                    context,
                    matching
                        ? c.exerciseMatchingPairs
                        : c.exerciseItemCategories,
                  ),
                for (final (i, label) in item.choices.indexed)
                  Builder(
                    builder: (context) {
                      final source = _choice(context, i, label);
                      final target = _select(
                        context,
                        c.exerciseTargetFor(i + 1),
                        item.targets,
                        _keyAt(i),
                        (value) {
                          final keys = List.generate(
                            item.choices.length,
                            _keyAt,
                          );
                          final previous = keys.indexOf(value);
                          if (matching && previous >= 0 && previous != i) {
                            keys[previous] = keys[i];
                          }
                          keys[i] = value;
                          change(item.copyWith(correctChoices: keys));
                        },
                      );
                      if (columns) return row(source, target);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 4,
                        children: [source, target],
                      );
                    },
                  ),
              ],
            );
          },
        ),
        _validate(
          context,
          item.correctChoices.length == item.choices.length &&
              item.correctChoices.every(
                (key) => key >= 0 && key < item.targets.length,
              ) &&
              item.correctChoices.toSet().length == item.targets.length,
        ),
      ],
    );
  }

  Widget _columnLabel(BuildContext context, String title) =>
      Text(title, style: context.type.labelLarge);

  Widget _ordering(BuildContext context) {
    final c = context.copy;
    final order = {
      ...item.correctChoices.where(
        (index) => index >= 0 && index < item.choices.length,
      ),
      ...List.generate(item.choices.length, (index) => index),
    }.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        _section(
          context,
          c.exerciseOriginalItems,
          _fieldGrid(columns: 2, minWidth: 205, fields: _optionFields(context)),
        ),
        _section(
          context,
          c.exerciseCorrectOrder,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(c.exerciseOrderInstruction, style: context.type.bodySmall),
              OrderedAnswers<int>(
                order: order,
                label: (index) => _choiceLabel(context, index),
                stackOnNarrow: true,
                onChanged: busy
                    ? null
                    : (order) => change(item.copyWith(correctChoices: order)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _bank(BuildContext context) {
    final c = context.copy;
    final blanks = '____'.allMatches(item.prompt ?? '').length.clamp(1, 4);
    void select(int position, int value) {
      final keys = List.generate(blanks, _keyAt)..[position] = value;
      change(item.copyWith(correctChoices: keys));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (blanks == 1)
          _section(
            context,
            c.exerciseWordBank,
            RadioGroup<int>(
              groupValue: _keyAt(0),
              onChanged: (value) {
                if (!busy && value != null) select(0, value);
              },
              child: Column(
                spacing: 5,
                children: [
                  for (final (index, label) in item.choices.indexed)
                    Row(
                      children: [
                        Tooltip(
                          message: c.exerciseMarkCorrect(index + 1),
                          child: Radio<int>(value: index, enabled: !busy),
                        ),
                        Expanded(child: _choice(context, index, label)),
                      ],
                    ),
                ],
              ),
            ),
          )
        else ...[
          _section(
            context,
            c.exerciseWordBank,
            _fieldGrid(
              columns: 2,
              wideColumns: 4,
              minWidth: 125,
              fields: _optionFields(context),
            ),
          ),
          _section(
            context,
            c.exerciseCorrectAnswers,
            LayoutBuilder(
              builder: (context, constraints) {
                final inline =
                    constraints.maxWidth >=
                    MediaQuery.textScalerOf(context).scale(510);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 6,
                  children: [
                    for (var i = 0; i < blanks; i++)
                      _labeledRow(
                        context,
                        c.exerciseBlank(i + 1),
                        _select(
                          context,
                          c.exerciseBlank(i + 1),
                          item.choices,
                          _keyAt(i),
                          (value) => select(i, value),
                        ),
                        inline: inline,
                      ),
                  ],
                );
              },
            ),
          ),
        ],
        _validate(
          context,
          item.correctChoices.length == blanks &&
              item.correctChoices.every(
                (key) => key >= 0 && key < item.choices.length,
              ),
        ),
      ],
    );
  }

  Widget _labeledRow(
    BuildContext context,
    String label,
    Widget picker, {
    required bool inline,
  }) => inline
      ? Row(
          spacing: 8,
          children: [
            SizedBox(
              width: MediaQuery.textScalerOf(context).scale(86),
              child: _columnLabel(context, label),
            ),
            Expanded(child: picker),
          ],
        )
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [_columnLabel(context, label), picker],
        );

  String _choiceLabel(BuildContext context, int index) =>
      item.choices[index].isEmpty
      ? context.copy.practiceChoice(index + 1)
      : item.choices[index];

  List<Widget> _optionFields(BuildContext context) => [
    for (final (index, label) in item.choices.indexed)
      _choice(context, index, label),
  ];

  Widget _fieldGrid({
    required List<Widget> fields,
    required int columns,
    required double minWidth,
    int? wideColumns,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 8.0;
      final scale = MediaQuery.textScalerOf(context);
      final limit = constraints.maxWidth >= scale.scale(680)
          ? wideColumns ?? columns
          : columns;
      final fitting =
          ((constraints.maxWidth + gap) / (scale.scale(minWidth) + gap))
              .floor();
      final count = fitting.clamp(1, limit);
      final width = (constraints.maxWidth - (count - 1) * gap) / count;
      return Wrap(
        spacing: gap,
        runSpacing: 5,
        children: [
          for (final field in fields) SizedBox(width: width, child: field),
        ],
      );
    },
  );

  int _keyAt(int index) =>
      index < item.correctChoices.length ? item.correctChoices[index] : -1;

  Widget _select(
    BuildContext context,
    String label,
    List<String> values,
    int selected,
    ValueChanged<int> update,
  ) {
    final choices = {
      for (final (i, text) in values.indexed)
        i: text.isEmpty ? context.copy.practiceChoice(i + 1) : text,
    };
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        alignment: AlignmentDirectional.centerStart,
        minimumSize: const Size(48, 44),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        backgroundColor: context.color.surfaceContainerHigh,
        side: BorderSide(color: context.color.outline),
        foregroundColor: context.color.primary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      onPressed: busy
          ? null
          : () async {
              final value = await chooseAnswer(
                context,
                title: label,
                choices: choices,
                selected: selected,
              );
              if (context.mounted && value != null && value != selected) {
                update(value);
              }
            },
      child: Row(
        spacing: 6,
        children: [
          Expanded(child: Text(choices[selected] ?? label)),

          const Icon(Icons.expand_more, size: 18),
        ],
      ),
    );
  }

  Widget _validate(BuildContext context, bool valid) => FormField<void>(
    validator: (_) => valid ? null : context.copy.practiceCheckFields,
    builder: (state) => state.errorText == null
        ? const SizedBox.shrink()
        : Text(state.errorText!, style: TextStyle(color: context.color.error)),
  );

  Widget _choice(BuildContext context, int index, String value) =>
      _text(context, context.copy.practiceChoice(index + 1), value, (text) {
        final choices = [...item.choices]..[index] = text;
        change(item.copyWith(choices: choices));
      }, labeled: false);

  Widget _text(
    BuildContext context,
    String label,
    String value,
    ValueChanged<String> update, {
    int limit = 120,
    int minLines = 1,
    bool optional = false,
    bool labeled = true,
    bool showHint = true,
    TextStyle? style,
    TextInputType? keyboardType,
  }) {
    final field = TextFormField(
      initialValue: value,
      enabled: !busy,
      maxLength: limit,
      minLines: minLines,
      maxLines: keyboardType != null
          ? 1
          : limit == 500
          ? 5
          : 3,
      keyboardType: keyboardType,
      style: style,
      decoration: InputDecoration(
        labelText: labeled ? label : null,
        hintText: !labeled && showHint ? label : null,
        counterText: '',
      ),
      validator: (value) => optional || (value?.trim().isNotEmpty ?? false)
          ? null
          : context.copy.practiceCheckFields,
      onChanged: (value) => update(value.trim()),
    );
    return labeled ? field : Semantics(label: label, child: field);
  }
}

String calculationExpression(PracticeCalculation calculation) {
  final values = calculation.operands;
  return switch (calculation.operation) {
    'add' => values.join(' + '),
    'subtract' => values.join(' − '),
    'multiply' => values.join(' × '),
    'divide' => values.join(' ÷ '),
    _ => '${values[0]}/${values[1]} + ${values[2]}/${values[3]}',
  };
}
