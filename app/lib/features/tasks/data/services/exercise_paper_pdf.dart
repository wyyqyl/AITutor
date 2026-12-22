import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:ai_tutor/features/practice_sets/data/models/practice_set_models.dart';
import 'package:ai_tutor/features/practice_sets/data/services/exercise_figure.dart';
import 'package:flutter/painting.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pdf;

import '../models/paper_question.dart';
import '../models/task_models.dart';

enum PaperStyle { title, metadata, section, passage, question, body, writing }

class PaperBlock {
  const PaperBlock(
    this.style, {
    this.text = '',
    this.number,
    this.marks,
    this.interaction,
    this.lines = 0,
  });

  final PaperStyle style;
  final String text;
  final int? number;
  final int? marks;
  final ExerciseInteraction? interaction;
  final int lines;
}

List<List<PaperBlock>> exercisePaperBlocks(
  HouseholdTask task, {
  required bool answerKey,
}) {
  if (task.script != null) {
    return [
      [
        PaperBlock(
          PaperStyle.title,
          text: answerKey ? 'Reading script' : 'English dictation',
        ),
      ],
      for (final (index, chunk) in task.words.indexed)
        [
          PaperBlock(
            PaperStyle.question,
            number: index + 1,
            text: answerKey ? chunk : '',
          ),
          if (!answerKey)
            PaperBlock(PaperStyle.writing, lines: 2 + chunk.length ~/ 50),
        ],
    ];
  }
  if (answerKey) {
    return [
      for (final (index, question) in task.questions.indexed)
        [
          PaperBlock(
            PaperStyle.question,
            number: index + 1,
            text: _answerText(task, index, question),
          ),
        ],
    ];
  }
  final chinese = task.language.startsWith('zh');
  final shownPassages = <String>{};
  final marks = task.questions.fold(0, (sum, question) => sum + question.marks);
  String points(int value) =>
      chinese ? '$value 分' : '$value ${value == 1 ? 'mark' : 'marks'}';
  return [
    [
      PaperBlock(PaperStyle.title, text: task.title),
      PaperBlock(
        PaperStyle.metadata,
        text: [
          if (task.examMinutes case final minutes?)
            chinese ? '$minutes 分鐘' : '$minutes minutes',
          points(marks),
        ].join('   ·   '),
      ),
      PaperBlock(
        PaperStyle.metadata,
        text: chinese
            ? '姓名 ____________________________       日期 ______________'
            : 'Name ____________________________       Date ______________',
      ),
      if (task.instructions.isNotEmpty)
        PaperBlock(PaperStyle.passage, text: task.instructions),
    ],
    for (final (index, question) in task.questions.indexed)
      [
        if (question.section case final section?) ...[
          PaperBlock(PaperStyle.section, text: section.title),
          if (section.instructions.isNotEmpty)
            PaperBlock(PaperStyle.passage, text: section.instructions),
        ],
        for (final passage in task.passages)
          if (passage.id == question.passageId && shownPassages.add(passage.id))
            PaperBlock(PaperStyle.passage, text: passage.text),
        PaperBlock(
          PaperStyle.question,
          number: index + 1,
          marks: question.marks,
          text: previewQuestion(
            task,
            index,
            includePassage: false,
          ).prompt.replaceAll('____', '__________'),
        ),
        if (question.format == 'listening')
          PaperBlock(
            PaperStyle.body,
            text: chinese
                ? '請先聆聽錄音。'
                : 'Listen to the recording before answering.',
          ),
        if (question.format == 'read_aloud' ||
            question.format == 'spoken_answer')
          PaperBlock(
            PaperStyle.body,
            text: chinese ? '請向監考人員口頭作答。' : 'Answer aloud for the examiner.',
          ),
        if (question.interaction case final data?) ...[
          if (data.figures.isNotEmpty ||
              data.grid != null ||
              data.table.isNotEmpty)
            PaperBlock(PaperStyle.body, interaction: data),
          for (final (i, step) in data.steps.indexed)
            PaperBlock(PaperStyle.body, text: '${i + 1}) $step  __________'),
        ],
        if (question.choices.isNotEmpty && question.format != 'image_choice')
          for (final line in _optionLines(question))
            PaperBlock(PaperStyle.body, text: line),
        if (question.format == 'drawing')
          const PaperBlock(PaperStyle.writing)
        else if (question.format == 'long_answer' ||
            question.format == 'handwriting')
          const PaperBlock(PaperStyle.writing, lines: 4)
        else if (const {
          'dictation',
          'numeric_answer',
          'short_answer',
          'error_correction',
          'ordering',
        }.contains(question.format))
          const PaperBlock(PaperStyle.writing, lines: 1),
      ],
  ];
}

String _letter(int index) => String.fromCharCode(65 + index);

List<String> _optionLines(PracticeQuestionDraft question) =>
    switch (question.format) {
      'ordering' => [
        _scramble(question.choices, question.correctChoices).join('  /  '),
      ],
      'word_bank' => [question.choices.join('  /  ')],
      'label_diagram' => [
        _scramble(question.targets, question.correctChoices).join('  /  '),
        for (final choice in question.choices) '$choice) __________',
      ],
      'matching' || 'classification' => [
        _scramble(question.targets, question.correctChoices).join('  /  '),
        for (final (i, choice) in question.choices.indexed)
          '${i + 1}) $choice  __________',
      ],
      _ => [
        for (final (i, choice) in question.choices.indexed)
          '${_letter(i)}. $choice',
      ],
    };

String _answerText(
  HouseholdTask task,
  int index,
  PracticeQuestionDraft question,
) {
  if (question.calculation case final calculation?) {
    return _calculationAnswer(calculation.operation, calculation.operands);
  }
  if (question.correctChoice case final choice?) {
    return question.format == 'image_choice'
        ? _letter(choice)
        : '${_letter(choice)}. ${question.choices[choice]}';
  }
  return switch (question.format) {
    'multiple_choice' || 'select_text' => [
      for (final choice in question.correctChoices)
        '${_letter(choice)}. ${question.choices[choice]}',
    ].join('\n'),
    'matching' || 'classification' || 'label_diagram' => [
      for (final (i, target) in question.correctChoices.indexed)
        '${i + 1}) ${question.targets[target]}',
    ].join('\n'),
    'ordering' || 'word_bank' => [
      for (final choice in question.correctChoices) question.choices[choice],
    ].join('  /  '),
    'graph_plotting' =>
      question.plotPoints.map((point) => '(${point.join(', ')})').join('  '),
    'read_aloud' => previewQuestion(task, index, includePassage: false).prompt,
    _ when question.blankAnswers.isNotEmpty => [
      for (final (i, slot) in question.blankAnswers.indexed)
        '${i + 1}) ${slot.join(' / ')}',
    ].join('\n'),
    _ => [?question.answer, ...question.variants].join('  /  '),
  };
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
  const margin = 40.0;
  const gutter = 26.0;
  const scale = 2.0;
  const ink = ui.Color(0xff17212b);
  const mutedInk = ui.Color(0xff44515d);
  final rule = ui.Paint()..color = const ui.Color(0xffa6aeb7);
  final document = pdf.Document(
    title: task.script == null
        ? task.title
        : answerKey
        ? 'Reading script'
        : 'English dictation',
  );
  final pageBottom = format.height - margin;
  final contentWidth = format.width - 2 * margin;
  var recorder = ui.PictureRecorder();
  var canvas = ui.Canvas(recorder)..scale(scale);
  var y = margin;
  var page = 1;

  TextPainter layout(
    String value, {
    double? width,
    double size = 11,
    FontWeight weight = FontWeight.w400,
    ui.Color color = ink,
  }) => TextPainter(
    text: TextSpan(
      text: value,
      style: TextStyle(
        fontSize: size,
        fontWeight: weight,
        fontFamily: 'sans-serif',
        height: 1.32,
        color: color,
        fontFamilyFallback: const ['FreeHKKai', 'NotoSansHKFixture'],
      ),
    ),
    textDirection: ui.TextDirection.ltr,
  )..layout(maxWidth: width ?? contentWidth);

  void label(String value, double x, double top, {double size = 10}) {
    final painter = layout(value, size: size, color: mutedInk);
    painter.paint(canvas, ui.Offset(x, top));
    painter.dispose();
  }

  Future<void> finishPage() async {
    if (!answerKey) {
      final footer = layout('$page', size: 9, color: mutedInk);
      footer.paint(
        canvas,
        ui.Offset((format.width - footer.width) / 2, pageBottom + 12),
      );
      footer.dispose();
    }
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
        build: (_) =>
            pdf.Image(raster, width: format.width, height: format.height),
      ),
    );
    page++;
    recorder = ui.PictureRecorder();
    canvas = ui.Canvas(recorder)..scale(scale);
    y = margin;
  }

  void paintVisual(ExerciseInteraction visual) {
    final grid = visual.grid;
    if (grid != null) {
      final bounds = ui.Rect.fromLTWH(margin + gutter + 16, y + 6, 124, 124);
      for (var i = 0; i <= grid[0]; i++) {
        final x = bounds.left + bounds.width * i / grid[0];
        canvas.drawLine(
          ui.Offset(x, bounds.top),
          ui.Offset(x, bounds.bottom),
          rule,
        );
        label('$i', x - 3, bounds.bottom + 3, size: 8);
      }
      for (var i = 1; i <= grid[1]; i++) {
        final line = bounds.bottom - bounds.height * i / grid[1];
        canvas.drawLine(
          ui.Offset(bounds.left, line),
          ui.Offset(bounds.right, line),
          rule,
        );
        label('$i', bounds.left - 14, line - 5, size: 8);
      }
      canvas.drawLine(
        bounds.bottomLeft,
        bounds.bottomRight,
        ui.Paint()..color = ink,
      );
      canvas.drawLine(
        bounds.topLeft,
        bounds.bottomLeft,
        ui.Paint()..color = ink,
      );
      return;
    }
    for (final (i, figure) in visual.figures.indexed) {
      final bounds = ui.Rect.fromLTWH(
        margin + gutter + 8 + 112 * i,
        y + 5,
        90,
        90,
      );
      paintExerciseFigure(canvas, bounds, figure, ink);
      if (visual.figures.length > 1) {
        label(_letter(i), bounds.center.dx - 3, bounds.bottom + 5);
      }
      for (final (number, point) in visual.hotspots.indexed) {
        final x = bounds.left + bounds.width * point[0] / 20;
        final top = bounds.top + bounds.height * point[1] / 20;
        canvas.drawCircle(
          ui.Offset(x, top),
          8,
          ui.Paint()..color = const ui.Color(0xffe8edf1),
        );
        label('${number + 1}', x - 3, top - 6, size: 9);
      }
    }
  }

  ({double height, void Function() paint}) place(PaperBlock block) {
    final indent =
        block.style == PaperStyle.question ||
            block.style == PaperStyle.body ||
            block.style == PaperStyle.writing
        ? gutter
        : 0.0;
    final x = margin + indent;
    final width = contentWidth - indent;
    if (block.interaction case final visual?) {
      if (visual.table.isEmpty) {
        return (
          height: visual.grid == null ? 118 : 150,
          paint: () => paintVisual(visual),
        );
      }
      final cellWidth = width / visual.table.first.length;
      final rows = [
        for (final row in visual.table)
          [
            for (final cell in row)
              layout(cell == '____' ? '' : cell, width: cellWidth - 12),
          ],
      ];
      final heights = [
        for (final row in rows)
          row.fold(
                0.0,
                (height, cell) => cell.height > height ? cell.height : height,
              ) +
              14,
      ];
      return (
        height: heights.fold(0.0, (sum, height) => sum + height) + 6,
        paint: () {
          var top = y;
          for (final (row, cells) in rows.indexed) {
            for (final (column, cell) in cells.indexed) {
              final left = x + column * cellWidth;
              canvas.drawRect(
                ui.Rect.fromLTWH(left, top, cellWidth, heights[row]),
                ui.Paint()
                  ..color = rule.color
                  ..style = ui.PaintingStyle.stroke,
              );
              cell.paint(canvas, ui.Offset(left + 6, top + 7));
              cell.dispose();
            }
            top += heights[row];
          }
        },
      );
    }
    if (block.style == PaperStyle.writing) {
      return (
        height: block.lines == 0 ? 111 : 21.0 * block.lines + 3,
        paint: () {
          if (block.lines == 0) {
            canvas.drawRect(
              ui.Rect.fromLTWH(x, y + 3, width, 103),
              ui.Paint()
                ..color = rule.color
                ..style = ui.PaintingStyle.stroke,
            );
          }
          for (var i = 1; i <= block.lines; i++) {
            final line = y + 21 * i;
            canvas.drawLine(
              ui.Offset(x, line),
              ui.Offset(x + (block.lines == 1 ? 218 : width), line),
              rule,
            );
          }
        },
      );
    }
    final (size, weight, spacing) = switch (block.style) {
      PaperStyle.title => (23.0, FontWeight.w700, 7.0),
      PaperStyle.metadata => (10.5, FontWeight.w400, 9.0),
      PaperStyle.section => (14.0, FontWeight.w700, 12.0),
      PaperStyle.passage => (11.0, FontWeight.w400, 10.0),
      PaperStyle.question => (11.5, FontWeight.w500, answerKey ? 2.0 : 6.0),
      _ => (11.0, FontWeight.w400, 4.0),
    };
    final markColumn = block.marks == null ? 0.0 : 32.0;
    final painter = layout(
      block.text,
      width: width - markColumn,
      size: size,
      weight: weight,
    );
    return (
      height: painter.height + spacing,
      paint: () {
        if (block.number case final number?) {
          label('$number.', margin, y, size: size);
        }
        if (block.marks case final marks?) {
          label('[$marks]', format.width - margin - 22, y, size: 9);
        }
        if (block.style == PaperStyle.section) {
          final line = y + painter.height + 3;
          canvas.drawLine(ui.Offset(x, line), ui.Offset(x + width, line), rule);
        }
        painter.paint(canvas, ui.Offset(x, y));
        painter.dispose();
      },
    );
  }

  final gap = answerKey ? 6.0 : 13.0;
  for (final group in exercisePaperBlocks(task, answerKey: answerKey)) {
    final blocks = group.map(place).toList();
    final height = blocks.fold(0.0, (sum, block) => sum + block.height);
    if (y > margin && y + height > pageBottom) await finishPage();
    for (final block in blocks) {
      if (y > margin && y + block.height > pageBottom) await finishPage();
      block.paint();
      y += block.height;
    }
    y += gap;
  }
  if (y > margin || page == 1) await finishPage();
  recorder.endRecording().dispose();
  return document.save();
}
