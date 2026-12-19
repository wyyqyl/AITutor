import 'dart:convert';

import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/core/ui/question_labels.dart';
import 'package:ai_tutor/core/ui/workspace_content.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import '../../data/models/practice_contract.dart';
import 'exercise_interactions.dart';
import 'practice_answers.dart';
import 'practice_layout.dart';

bool practicePromptPanel(BuildContext context, PracticeQuestion question) {
  final width = MediaQuery.sizeOf(context).width;
  return width >= desktopWidth ||
      (width < compactWidth && question.format == AnswerFormat.ordering) ||
      (width >= compactWidth && question.format == AnswerFormat.classification);
}

class PracticeQuestionView extends StatelessWidget {
  const PracticeQuestionView({
    super.key,
    required this.question,
    this.controller,
    this.selection,
    this.result,
    this.submitted = false,
    this.panelPrompt = false,
    this.audio,
    this.responseLabel,
    this.responseStatus,
    this.onChoice,
    this.onText,
    this.onSubmitted,
  });

  final PracticeQuestion question;
  final TextEditingController? controller;
  final String? selection, responseLabel;
  final PracticeResult? result;
  final bool submitted, panelPrompt;
  final Widget? audio, responseStatus;
  final ValueChanged<String?>? onChoice;
  final ValueChanged<String>? onText, onSubmitted;

  @override
  Widget build(BuildContext context) {
    // Published sets separate a shared passage and its prompt with a blank line.
    final boundary = question.prompt.lastIndexOf('\n\n');
    if (boundary > 0 && question.prompt.substring(boundary).trim().isNotEmpty) {
      final passage = question.prompt.substring(0, boundary);
      final item = question.copyWith(
        prompt: question.prompt.substring(boundary + 2),
      );
      return LayoutBuilder(
        builder: (context, bounds) {
          final split =
              bounds.maxWidth >= MediaQuery.textScalerOf(context).scale(720);
          final width = split ? (bounds.maxWidth - 16) / 2 : bounds.maxWidth;
          return Wrap(
            spacing: 16,
            runSpacing: 12,
            children: [
              SizedBox(
                width: width,
                child: Panel(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: ExpansionTile(
                    key: PageStorageKey(('reading', question.id)),
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 16),
                    initiallyExpanded: true,
                    maintainState: true,
                    title: Text(
                      context.copy.exercisePassage,
                      style: context.type.titleMedium,
                    ),
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight:
                              MediaQuery.sizeOf(context).height *
                              (split ? 0.55 : 0.32),
                        ),
                        child: SingleChildScrollView(
                          primary: false,
                          key: PageStorageKey(('passage', question.id)),
                          child: Text(passage, style: context.type.bodyLarge),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(width: width, child: _content(context, item)),
            ],
          );
        },
      );
    }
    return _content(context, question);
  }

  Widget _content(BuildContext context, PracticeQuestion question) {
    final format = question.format;
    final interaction = question.interaction;
    final structured = format == AnswerFormat.choice || format.isIndexed;
    final inlinePrompt =
        (format == AnswerFormat.wordBank ||
            (format == AnswerFormat.fillBlanks && interaction == null)) &&
        responseStatus == null;
    final prompt = Semantics(
      header: true,
      child: Text(question.prompt, style: context.type.titleLarge),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (inlinePrompt)
          ?audio
        else if (audio != null)
          PracticePrompt(question.prompt, controls: audio)
        else if (panelPrompt)
          Panel(padding: const EdgeInsets.all(12), child: prompt)
        else
          prompt,
        if (interaction != null &&
            interaction.figures.isNotEmpty &&
            question.typeCode != 'image_choice')
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: QuestionFigure(
              interaction.figures.first,
              hotspots: interaction.hotspots,
            ),
          ),
        if (responseStatus case final status?)
          status
        else if (question.typeCode == 'image_choice' && interaction != null)
          ImageChoices(
            question: question,
            selection: selection,
            onChanged: onChoice,
          )
        else if (question.typeCode == 'select_text')
          TextChoices(
            choices: question.choices,
            selection: selection,
            onChanged: onChoice,
          )
        else if (format == AnswerFormat.graphPlotting &&
            interaction?.grid != null)
          PlotAnswer(
            key: ValueKey(question.id),
            grid: interaction!.grid!,
            response: controller?.text,
            onChanged: onText,
          )
        else if (format == AnswerFormat.drawing ||
            format == AnswerFormat.handwriting)
          InkAnswer(
            key: ValueKey(question.id),
            response: controller?.text,
            onChanged: onText,
          )
        else if (format == AnswerFormat.readAloud ||
            format == AnswerFormat.spokenAnswer)
          SpeechAnswer(
            key: ValueKey(question.id),
            language: question.language,
            response: controller?.text,
            onChanged: onText,
          )
        else if (format == AnswerFormat.fillBlanks)
          _InlineTextBlanks(
            key: ValueKey(question.id),
            question: question,
            controller: controller,
            onChanged: onText,
            onSubmitted: onSubmitted,
          )
        else if (structured)
          PracticeChoiceAnswer(
            key: ValueKey(question.id),
            question: question,
            selection: selection,
            result: result,
            submitted: submitted,
            onChanged: onChoice,
          )
        else if (controller case final input?)
          PracticeAnswer(
            question: question,
            controller: input,
            selectedChoice: selection,
            label: responseLabel,
            showInstruction: false,
            onTextChanged: onText,
            onSubmitted: onSubmitted,
          )
        else if (question.unit case final unit? when unit.isNotEmpty)
          Text(unit, style: context.type.bodySmall),
      ],
    );
  }
}

class _InlineTextBlanks extends HookWidget {
  const _InlineTextBlanks({
    super.key,
    required this.question,
    required this.controller,
    this.onChanged,
    this.onSubmitted,
  });

  final PracticeQuestion question;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged, onSubmitted;

  @override
  Widget build(BuildContext context) {
    final copy = context.copy;
    final prompt = question.prompt.split('\n\n');
    final segments = prompt.last.split('____');
    final state = useMemoized(() {
      final saved = blankValues(controller?.text);
      return List.generate(
        question.answerSlots,
        (i) => i < saved.length ? saved[i] : '',
      );
    }, [controller]);
    Widget field(int index) => TextFormField(
      initialValue: state[index],
      readOnly: onChanged == null,
      maxLength: 120,
      decoration: InputDecoration(
        labelText: copy.exerciseBlank(index + 1),
        counterText: '',
      ),
      onChanged: (value) {
        state[index] = value;
        onChanged?.call(jsonEncode(state));
      },
      onFieldSubmitted: (_) => onSubmitted?.call(jsonEncode(state)),
    );
    if (question.interaction case final data?) {
      var index = 0;
      if (data.table.isNotEmpty) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: const FixedColumnWidth(120),
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            border: TableBorder.all(color: context.color.outlineVariant),
            children: [
              for (final row in data.table)
                TableRow(
                  children: [
                    for (final cell in row)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: cell == '____' ? field(index++) : Text(cell),
                      ),
                  ],
                ),
            ],
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          for (final (i, step) in data.steps.indexed)
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 6,
                children: [
                  Text('${i + 1}. $step', style: context.type.titleSmall),
                  field(i),
                ],
              ),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        if (prompt.length > 1)
          Text(prompt.take(prompt.length - 1).join('\n\n')),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final (i, segment) in segments.indexed) ...[
              if (segment.trim().isNotEmpty)
                Text(segment.trim(), style: context.type.titleMedium),
              if (i < state.length) SizedBox(width: 128, child: field(i)),
            ],
          ],
        ),
      ],
    );
  }
}

class PracticeMetadata extends StatelessWidget {
  const PracticeMetadata({
    super.key,
    required this.subject,
    this.question,
    this.number,
    this.trailing,
    this.timed = false,
  });

  final String? subject;
  final PracticeQuestion? question;
  final int? number;
  final Widget? trailing;
  final bool timed;

  @override
  Widget build(BuildContext context) {
    final details = [
      ?exerciseFormatLabels(context)[question?.typeCode],
      if (timed) context.copy.timedPaper,
    ];
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 4,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          runSpacing: 3,
          children: [
            if (number case final index?)
              Semantics(
                label: context.copy.practiceSetQuestion(index),
                excludeSemantics: true,
                child: MetadataBadge(
                  MaterialLocalizations.of(context).formatDecimal(index),
                ),
              ),
            if (subject case final label?)
              StatusLabel(label, Icons.school_outlined),
            for (final (index, detail) in details.indexed) ...[
              if (subject != null || index > 0)
                const ExcludeSemantics(child: Text('·')),
              Text(detail, style: context.type.labelMedium),
            ],
          ],
        ),
        ?trailing,
      ],
    );
  }
}

class PracticeViewport extends StatelessWidget {
  const PracticeViewport({
    super.key,
    required this.body,
    required this.action,
    required this.onAction,
    this.scroll,
    this.busy = false,
  });

  final WidgetBuilder body;
  final String action;
  final VoidCallback? onAction;
  final ScrollController? scroll;
  final bool busy;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = MediaQuery.sizeOf(context).width;
      final compact = width < compactWidth;
      final inlineAction =
          constraints.maxHeight < MediaQuery.textScalerOf(context).scale(220);
      final inset = compact
          ? 16.0
          : constraints.maxWidth < 900
          ? 24.0
          : 32.0;
      final button = Align(
        alignment: AlignmentDirectional.centerEnd,
        child: SizedBox(
          width: compact ? double.infinity : null,
          child: FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(120, 48)),
            onPressed: onAction,
            child: ActionLabel(action, busy: busy),
          ),
        ),
      );
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  controller: scroll,
                  padding: EdgeInsets.fromLTRB(
                    inset,
                    compact ? 12 : 20,
                    inset,
                    16,
                  ),
                  child: SelectableContent(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 12,
                      children: [
                        Builder(builder: body),
                        if (inlineAction) button,
                      ],
                    ),
                  ),
                ),
              ),
              if (!inlineAction)
                SafeArea(
                  top: false,
                  minimum: EdgeInsets.symmetric(horizontal: inset),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Divider(height: 1),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: button,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
