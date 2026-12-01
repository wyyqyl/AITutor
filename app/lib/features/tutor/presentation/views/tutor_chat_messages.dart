import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';
import 'package:ai_tutor/features/tutor/data/models/tutor_contract.dart';

import 'tutor_chat_files.dart';

class TutorChatMessages extends StatelessWidget {
  const TutorChatMessages({
    super.key,
    required this.conversation,
    required this.pendingText,
    required this.busy,
    required this.preview,
    required this.sendAction,
    required this.recover,
    required this.focusAction,
    required this.fill,
  });

  final TutorConversation? conversation;
  final String? pendingText;
  final bool busy;
  final Future<Uint8List> Function(String, String, int) preview;
  final Future<void> Function(String, {String? value, String? shown})
  sendAction;
  final VoidCallback recover;
  final ValueChanged<String> focusAction, fill;

  @override
  Widget build(BuildContext context) {
    final chat = conversation;
    final lesson = chat?.lesson;
    final c = context.copy;
    final last = chat?.turns.lastOrNull;
    final savesPendingResponse =
        last != null &&
        last.feedback == null &&
        last.response != null &&
        last.response == pendingText;
    final pending =
        busy && (pendingText != null || last?.feedback == null) ||
        lesson?.status == 'pending';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        if (chat != null &&
            (chat.question != null || chat.attachments.isNotEmpty))
          _ChildMessage(
            text: chat.question,
            attachments: [
              for (final file in chat.attachments)
                TutorSavedFile(
                  key: ValueKey(file.id),
                  file: file,
                  load: (page) => preview(chat.summary.id, file.id, page),
                ),
            ],
          ),
        for (final (index, turn)
            in (chat?.turns ?? <TutorConversationTurn>[]).indexed) ...[
          if (turn.response case final response?) _ChildMessage(text: response),
          if (turn.feedback case final response?)
            _TutorMessage(
              feedback: response,
              original: index == 0 ? chat?.question : null,
              label: index == 0 || turn.response != null,
            ),
        ],
        if (pendingText case final text? when !savesPendingResponse)
          _ChildMessage(text: text),
        if (pending)
          _TutorMessage(
            content: Semantics(liveRegion: true, child: Text(c.tutorPending)),
          ),
        if (lesson?.status == 'retryable')
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: busy ? null : recover,
              child: Text(c.tutorRecover),
            ),
          ),
        if (lesson != null && lesson.status == 'ready')
          _ChatActions(
            lesson: lesson,
            busy: busy,
            send: sendAction,
            focusAction: focusAction,
            fill: fill,
          ),
      ],
    );
  }
}

TextStyle? _readingStyle(BuildContext context) =>
    context.type.bodyLarge?.copyWith(height: 1.55);

class _ChildMessage extends StatelessWidget {
  const _ChildMessage({this.text, this.attachments = const []});
  final String? text;
  final List<Widget> attachments;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) => Align(
      alignment: AlignmentDirectional.centerEnd,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: (size.maxWidth * .88).clamp(0, 600),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: context.color.primaryContainer,
            borderRadius: const BorderRadiusDirectional.only(
              topStart: Radius.circular(12),
              topEnd: Radius.circular(12),
              bottomStart: Radius.circular(12),
              bottomEnd: Radius.circular(4),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                ...attachments,
                if (text case final value?)
                  Text(
                    value,
                    style: _readingStyle(context)
                        ?.copyWith(color: context.color.onPrimaryContainer),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _TutorMessage extends StatelessWidget {
  const _TutorMessage({
    this.feedback,
    this.original,
    this.content,
    this.label = true,
  });
  final LessonFeedback? feedback;
  final String? original;
  final Widget? content;
  final bool label;

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final response = feedback;
    final result = switch (response?.outcome) {
      PracticeOutcome.correct => c.correct,
      PracticeOutcome.incorrect => c.practiceIncorrect,
      PracticeOutcome.partial => c.practicePartial,
      PracticeOutcome.unassessed => c.progressUnscored,
      null => null,
    };
    final diagram = original == null
        ? null
        : _FractionDiagram.fromQuestion(original!);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 9,
      children: [
        if (label)
          const IconTile(Icons.school_outlined, size: 30)
        else
          const SizedBox(width: 30),
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.topStart,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  if (label)
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Text(
                        c.tutorChatAccountLabel,
                        style: context.type.labelLarge?.copyWith(
                          color: context.color.primary,
                        ),
                      ),
                    ),
                  if (result != null) MetadataBadge(result),
                  if (response != null) ...[
                    if (const {
                      'hint',
                      'explain',
                      'worked_example',
                    }.contains(response.action))
                      MetadataBadge(
                        response.aiGuided
                            ? c.tutorAiGuidance
                            : c.tutorChatLocalGuidance,
                      ),
                    _TutorText(response.text),
                    if (diagram != null &&
                        const {'hint', 'explain'}.contains(response.action))
                      diagram,
                    for (final source in response.sources)
                      Text(
                        '${source.name} · ${c.srcPage(source.page)}',
                        style: context.type.bodySmall?.copyWith(
                          color: context.color.onSurfaceVariant,
                        ),
                      ),
                  ],
                  ?content,
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TutorText extends StatelessWidget {
  const _TutorText(this.text);
  final String text;
  static final _inline = RegExp(
    r'\*\*([^*\n]+)\*\*|`([^`\n]+)`|\*([^*\n]+)\*|\\frac\{([0-9]+)\}\{([0-9]+)\}',
  );
  static final _heading = RegExp(r'^#{1,3}\s+');
  static final _bullet = RegExp(r'^\s*[-+*]\s+');

  TextSpan _line(String text, TextStyle? style) {
    final heading = _heading.hasMatch(text);
    final line = heading
        ? text.replaceFirst(_heading, '')
        : text.replaceFirst(_bullet, '• ');
    final spans = <TextSpan>[];
    var offset = 0;
    for (final match in _inline.allMatches(line)) {
      spans.add(TextSpan(text: line.substring(offset, match.start)));
      spans.add(
        TextSpan(
          text: match[1] ?? match[2] ?? match[3] ?? '${match[4]}/${match[5]}',
          style: switch (match) {
            _ when match[1] != null => const TextStyle(
              fontWeight: FontWeight.w700,
            ),
            _ when match[2] != null => const TextStyle(fontFamily: 'monospace'),
            _ when match[3] != null => const TextStyle(
              fontStyle: FontStyle.italic,
            ),
            _ => null,
          },
        ),
      );
      offset = match.end;
    }
    spans.add(TextSpan(text: line.substring(offset)));
    return TextSpan(style: heading ? style : null, children: spans);
  }

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        for (final (index, line) in text.split('\n').indexed) ...[
          if (index > 0) const TextSpan(text: '\n'),
          _line(line, context.type.titleMedium),
        ],
      ],
    ),
    style: _readingStyle(context),
  );
}

class _FractionDiagram extends StatelessWidget {
  const _FractionDiagram(this.numerator, this.denominator, this.multiple);
  final int numerator, denominator, multiple;
  static final _prompt = RegExp(
    r'(\d{1,2})\s*/\s*(\d{1,2})\s*[+＋]\s*\d{1,2}\s*/\s*(\d{1,2})(?!\d)',
  );

  static _FractionDiagram? fromQuestion(String question) {
    final match = _prompt.firstMatch(question);
    if (match == null) return null;
    final a = int.parse(match[1]!);
    final b = int.parse(match[2]!);
    final d = int.parse(match[3]!);
    if (a < 1 || b < 2 || d < 2 || a >= b || b == d) return null;
    final multiple = b * d ~/ b.gcd(d);
    return multiple <= 12 ? _FractionDiagram(a, b, multiple) : null;
  }

  @override
  Widget build(BuildContext context) {
    final equivalent = numerator * multiple ~/ denominator;
    return Panel(
      padding: const EdgeInsets.all(10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 7,
        children: [
          for (final (filled, parts) in [
            (numerator, denominator),
            (equivalent, multiple),
          ])
            Row(
              spacing: 8,
              children: [
                SizedBox(width: 48, child: Text('$filled/$parts')),
                Expanded(
                  child: ExcludeSemantics(
                    child: Row(
                      spacing: 3,
                      children: [
                        for (var index = 0; index < parts; index++)
                          Expanded(
                            child: Container(
                              height: 16,
                              decoration: BoxDecoration(
                                color: index < filled
                                    ? context.color.primary
                                    : context.color.surface,
                                border: Border.all(
                                  color: context.color.outlineVariant,
                                ),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _ChatActions extends StatelessWidget {
  const _ChatActions({
    required this.lesson,
    required this.busy,
    required this.send,
    required this.focusAction,
    required this.fill,
  });
  final TutorLesson lesson;
  final bool busy;
  final ValueChanged<String> send, focusAction, fill;

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final actions = lesson.controls;
    final focus = lesson.focus;
    final question = lesson.question;
    final transfer = lesson.stage == 'transfer';
    if (!focus.active) {
      final canResume = const {
        'PAUSED',
        'LEASE_EXPIRED',
        'LEASE_IN_USE',
        'IDLE',
      }.contains(focus.reason);
      return Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Text(
            focus.reason == 'FINISHED'
                ? c.tutorChatClosed
                : focus.reason == 'PAUSED'
                ? c.lessonPaused
                : c.focusReason(focus.reason),
          ),
          if (canResume)
            OutlinedButton(
              onPressed: busy ? null : () => focusAction('resume'),
              child: Text(c.resume),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        if (transfer && question != null) ...[
          MetadataBadge(c.tutorIndependent),
          Text(question.prompt, style: _readingStyle(context)),
          if (question.choices.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final choice in question.choices)
                  OutlinedButton(
                    onPressed: busy ? null : () => fill(choice.label),
                    child: Text(choice.label),
                  ),
              ],
            ),
        ],
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final (command, label) in [
              ('next', c.tutorTrySimilar),
              ('hint', c.hint),
              ('example', c.tutorWorkedExample),
              ('solution', c.tutorShowSolution),
            ])
              if (actions.contains(command))
                OutlinedButton(
                  onPressed: busy ? null : () => send(command),
                  child: Text(label),
                ),
          ],
        ),
      ],
    );
  }
}
