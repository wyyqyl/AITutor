import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pdf;
import 'package:ai_tutor/features/practice_sets/data/models/practice_set_models.dart';
import 'package:ai_tutor/features/practice_sets/data/services/exercise_figure.dart';

import '../models/paper_question.dart';
import '../models/task_models.dart';

typedef PaperBlock = ({
  String text,
  bool heading,
  ExerciseInteraction? interaction,
  List<String> labels,
});

List<List<PaperBlock>> exercisePaperBlocks(
  HouseholdTask task, {
  required bool answerKey,
}) {
  final chinese = task.language.startsWith('zh');
  final shownPassages = <String>{};
  final marks = task.questions.fold(0, (sum, question) => sum + question.marks);
  PaperBlock body(String text) =>
      (text: text, heading: false, interaction: null, labels: []);
  PaperBlock heading(String text) =>
      (text: text, heading: true, interaction: null, labels: []);
  String points(int value) =>
      chinese ? '$value 分' : '$value ${value == 1 ? 'mark' : 'marks'}';
  return [
    [
      heading(task.title),
      body(
        [
          if (answerKey) chinese ? '答案及評分指引' : 'Answer key and marking guide',
          if (task.examMinutes case final minutes?)
            chinese ? '$minutes 分鐘' : '$minutes minutes',
          points(marks),
        ].join('  ·  '),
      ),
      if (!answerKey && task.instructions.isNotEmpty) body(task.instructions),
    ],
    for (final (index, question) in task.questions.indexed)
      [
        if (question.section case final section?) ...[
          heading(section.title),
          if (section.instructions.isNotEmpty) body(section.instructions),
        ],
        if (!answerKey)
          for (final passage in task.passages)
            if (passage.id == question.passageId &&
                shownPassages.add(passage.id))
              body(passage.text),
        heading(
          '${index + 1}. ${previewQuestion(task, index, includePassage: false).prompt}  [${points(question.marks)}]',
        ),
        if (answerKey) ...[
          if (question.audioScript case final script?) body(script),
          body(switch (question.format) {
            'numeric_answer' when question.calculation != null =>
              _calculationAnswer(
                question.calculation!.operation,
                question.calculation!.operands,
              ),
            'single_choice' || 'true_false' || 'image_choice' || 'listening' =>
              question.correctChoice == null
                  ? ''
                  : question.choices[question.correctChoice!],
            'matching' || 'classification' || 'label_diagram' => [
              for (final (i, target) in question.correctChoices.indexed)
                '${question.choices[i]} → ${question.targets[target]}',
            ].join('\n'),
            'multiple_choice' || 'ordering' || 'word_bank' || 'select_text' =>
              question.correctChoices
                  .map((i) => question.choices[i])
                  .join('  /  '),
            'graph_plotting' =>
              question.plotPoints
                  .map((point) => '(${point.join(', ')})')
                  .join(' · '),
            'read_aloud' => previewQuestion(
              task,
              index,
              includePassage: false,
            ).prompt,
            _ => [
              ?question.answer,
              ...question.variants,
              for (final slot in question.blankAnswers) slot.join(' / '),
            ].join('  /  '),
          }),
          for (final (index, criterion) in question.rubric.indexed)
            body(
              '• $criterion ${index < question.rubricMarks.length ? '[${points(question.rubricMarks[index])}]' : ''}',
            ),
          if (question.explanation case final explanation?) body(explanation),
        ] else ...[
          if (question.format == 'dictation' || question.format == 'listening')
            body(
              chinese
                  ? '由監考人員讀出答案紙上的詞句。'
                  : 'The examiner reads the entry from the answer key.',
            ),
          if (question.format == 'read_aloud' ||
              question.format == 'spoken_answer')
            body(chinese ? '請向監考人員口頭作答。' : 'Answer aloud for the examiner.'),
          if (question.interaction case final data?) ...[
            if (data.figures.isNotEmpty || data.grid != null)
              (
                text: '',
                heading: false,
                interaction: data,
                labels: question.format == 'image_choice'
                    ? question.choices
                    : [],
              ),
            for (final row in data.table) body(row.join('  │  ')),
            for (final (i, step) in data.steps.indexed)
              body('${i + 1}. $step  __________'),
          ],
          if (question.choices.isNotEmpty)
            body(switch (question.format) {
              'ordering' => _scramble(
                question.choices,
                question.correctChoices,
              ).join('  /  '),
              'word_bank' => question.choices.join('  /  '),
              'image_choice' || 'select_text' =>
                question.choices.map((choice) => '□ $choice').join('   '),
              'matching' || 'classification' || 'label_diagram' => [
                for (final (i, option) in question.choices.indexed)
                  '${i + 1}) $option  ______',
                _scramble(
                  question.targets,
                  question.correctChoices,
                ).join('  /  '),
              ].join('\n'),
              _ => question.choices.map((choice) => '□  $choice').join('\n'),
            }),
          if (!const {
            'single_choice',
            'multiple_choice',
            'true_false',
            'matching',
            'classification',
            'table_completion',
            'multi_step',
            'image_choice',
            'label_diagram',
            'graph_plotting',
            'select_text',
            'listening',
            'read_aloud',
            'spoken_answer',
          }.contains(question.format))
            body(
              List.filled(
                const {
                      'long_answer',
                      'drawing',
                      'handwriting',
                    }.contains(question.format)
                    ? 4
                    : 1,
                '_' * 48,
              ).join('\n'),
            ),
        ],
      ],
  ];
}

List<String> _scramble(List<String> values, List<int> correct) {
  if (values.length < 2 || correct.length != values.length) return values;
  for (final (position, key) in correct.indexed) {
    if (position != key) return values;
  }
  return [...values.skip(1), values.first];
}

String _calculationAnswer(String operation, List<int> operands) {
  final a = operands[0], b = operands[1];
  return switch (operation) {
    'subtract' => '${a - b}',
    'multiply' => '${a * b}',
    'divide' => '${a ~/ b}',
    'add_fractions' => _fraction(
      a * operands[3] + b * operands[2],
      b * operands[3],
    ),
    _ => '${a + b}',
  };
}

String _fraction(int top, int bottom) {
  final divisor = top.gcd(bottom);
  return bottom == divisor
      ? '${top ~/ divisor}'
      : '${top ~/ divisor}/${bottom ~/ divisor}';
}

Future<Uint8List> exportExercisePdf(
  HouseholdTask task, {
  required bool answerKey,
}) async {
  const format = PdfPageFormat.a4;
  const margin = 42.0;
  const scale = 2.0;
  final document = pdf.Document(title: task.title);
  final pageBottom = format.height - margin;
  var recorder = ui.PictureRecorder();
  var canvas = ui.Canvas(recorder)..scale(scale);
  var y = margin;
  var page = 1;

  TextPainter layout(String value, {bool heading = false}) => TextPainter(
    text: TextSpan(
      text: value,
      style: TextStyle(
        fontSize: heading ? 15 : 12,
        fontWeight: heading ? FontWeight.w600 : FontWeight.w400,
        fontFamily: 'sans-serif',
        height: 1.36,
        color: const ui.Color(0xff17212b),
        fontFamilyFallback: const ['FreeHKKai', 'NotoSansHKFixture'],
      ),
    ),
    textDirection: ui.TextDirection.ltr,
  )..layout(maxWidth: format.width - margin * 2);

  Future<void> finishPage() async {
    final footer = layout('$page');
    footer.paint(
      canvas,
      ui.Offset((format.width - footer.width) / 2, pageBottom + 10),
    );
    footer.dispose();
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      (format.width * scale).round(),
      (format.height * scale).round(),
    );
    picture.dispose();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final raster = pdf.MemoryImage(data!.buffer.asUint8List());
    document.addPage(
      pdf.Page(
        pageFormat: format,
        margin: pdf.EdgeInsets.zero,
        build: (_) => pdf.Image(raster),
      ),
    );
    page++;
    recorder = ui.PictureRecorder();
    canvas = ui.Canvas(recorder)..scale(scale);
    y = margin;
  }

  for (final group in exercisePaperBlocks(task, answerKey: answerKey)) {
    final paragraphs = [
      for (final block in group)
        (
          text: block.interaction == null
              ? layout(block.text, heading: block.heading)
              : null,
          interaction: block.interaction,
          labels: block.labels,
        ),
    ];
    final height = paragraphs.fold(
      0.0,
      (total, paragraph) => total + (paragraph.text?.height ?? 140) + 5,
    );
    if (y > margin && y + height > pageBottom) await finishPage();
    for (final paragraph in paragraphs) {
      final blockHeight = paragraph.text?.height ?? 140;
      if (y > margin && y + blockHeight > pageBottom) await finishPage();
      if (paragraph.text case final text?) {
        text.paint(canvas, ui.Offset(margin, y));
        text.dispose();
      } else if (paragraph.interaction case final visual?) {
        const ink = ui.Color(0xff17212b);
        final grid = visual.grid;
        if (grid != null) {
          final bounds = ui.Rect.fromLTWH(margin + 12, y + 8, 165, 112);
          final pen = ui.Paint()..color = const ui.Color(0xff8d969f);
          for (var i = 0; i <= grid[0]; i++) {
            final x = bounds.left + bounds.width * i / grid[0];
            canvas.drawLine(
              ui.Offset(x, bounds.top),
              ui.Offset(x, bounds.bottom),
              pen,
            );
            final label = layout('$i');
            label.paint(
              canvas,
              ui.Offset(x - label.width / 2, bounds.bottom + 2),
            );
            label.dispose();
          }
          for (var i = 0; i <= grid[1]; i++) {
            final line = bounds.bottom - bounds.height * i / grid[1];
            canvas.drawLine(
              ui.Offset(bounds.left, line),
              ui.Offset(bounds.right, line),
              pen,
            );
            final label = layout('$i');
            label.paint(
              canvas,
              ui.Offset(bounds.left - label.width - 2, line - label.height / 2),
            );
            label.dispose();
          }
        } else {
          for (final (i, figure) in visual.figures.indexed) {
            final bounds = ui.Rect.fromLTWH(
              margin + 10 + 118 * i,
              y + 10,
              92,
              92,
            );
            paintExerciseFigure(canvas, bounds, figure, ink);
            if (visual.figures.length > 1) {
              final option = layout(
                i < paragraph.labels.length ? paragraph.labels[i] : '${i + 1}',
              );
              option.paint(
                canvas,
                ui.Offset(
                  bounds.center.dx - option.width / 2,
                  bounds.bottom + 8,
                ),
              );
              option.dispose();
            }
            for (final (number, point) in visual.hotspots.indexed) {
              final x = bounds.left + bounds.width * point[0] / 20;
              final top = bounds.top + bounds.height * point[1] / 20;
              final text = layout('${number + 1}');
              canvas.drawCircle(
                ui.Offset(x, top),
                8,
                ui.Paint()..color = const ui.Color(0xffe5ebf1),
              );
              text.paint(
                canvas,
                ui.Offset(x - text.width / 2, top - text.height / 2),
              );
              text.dispose();
            }
          }
        }
      }
      y += blockHeight + 5;
    }
    y += 12;
  }
  if (y > margin) await finishPage();
  recorder.endRecording().dispose();
  return document.save();
}
