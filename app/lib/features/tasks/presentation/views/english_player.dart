import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/navigation/workspace_actions.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/answer_choices.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_audio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';
import '../view_models/english_view_model.dart';
import 'dictation_setup_view.dart';
import 'exercise_exit_guard.dart';

class EnglishPlayer extends ConsumerStatefulWidget {
  const EnglishPlayer({
    super.key,
    required this.session,
    required this.child,
    required this.assignment,
    required this.finish,
    required this.exitGuard,
    this.practice,
  });
  final IdentitySession session;
  final String child, assignment;
  final VoidCallback finish;
  final ExerciseExitGuard exitGuard;
  final TypedPractice? practice;
  @override
  ConsumerState<EnglishPlayer> createState() => _EnglishPlayerState();
}

class _EnglishPlayerState extends ConsumerState<EnglishPlayer> {
  final input = TextEditingController();
  final scroll = ScrollController();
  final checks = <String>{};
  List<int> order = [];
  List<int>? previous;
  String? failed;
  bool leaving = false;
  late var options = widget.practice?.options;
  late var rate = widget.practice?.rate ?? dictationNormalRate;

  EnglishRoundProvider get _provider => englishRoundProvider(
    widget.session,
    widget.child,
    widget.assignment,
    open: widget.practice?.open,
  );

  Future<void> _editOptions() async {
    final updated = await showDictationOptions(
      context,
      mode: 'typing',
      voice: options!.voice,
      voices: widget.practice!.voices,
      options: options!,
      rate: rate,
    );
    if (mounted && updated != null) {
      setState(() {
        options = updated.options;
        rate = updated.rate;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    widget.exitGuard.confirm = _leave;
  }

  @override
  void dispose() {
    if (widget.exitGuard.confirm == _leave) widget.exitGuard.confirm = null;
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<bool> _leave() async {
    if (leaving || widget.session.actor?.childId != widget.child) return true;
    final view = ref.read(_provider);
    if (view.value?.busy == true) return false;
    final error = view.value?.failure;
    if (error is IdentityFailure && error.code == 'EXAM_IN_PROGRESS') {
      return true;
    }
    final turn = view.value?.turn;
    if (turn == null || turn.stage == 'done' || turn.stage == 'revised') {
      return true;
    }
    if (input.text == (turn.draft ?? '') &&
        failed == null &&
        checks.length == turn.checks.length &&
        checks.containsAll(turn.checks)) {
      return true;
    }
    if (await _send('pause')) return true;
    if (!mounted) return false;
    final c = context.copy;
    return await showConfirmationDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(c.saveFailed),
            content: Text(c.exerciseUnsavedBody),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(c.exerciseDiscard),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(c.exerciseKeepEditing),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<bool> _send(String action) async {
    final model = ref.read(_provider.notifier);
    final ok = await model.send(
      action,
      response: ['unknown', 'skip', 'next'].contains(action)
          ? null
          : input.text,
      checks: action == 'check' || action == 'pause'
          ? checks.toList()
          : const [],
    );
    if (!mounted) return false;
    setState(() => failed = ok ? null : action);
    return ok;
  }

  void _reset(EnglishTurn turn) {
    input.text =
        turn.draft ??
        (turn.stage == 'cops'
            ? turn.original
            : turn.stage == 'feedback'
            ? turn.checked ?? turn.original
            : null) ??
        '';
    order = List.generate(turn.choices.length, (i) => i);
    if (turn.context == 'order' && turn.draft != null) {
      final available = order.toList();
      final restored = <int>[];
      for (final word in turn.draft!.split(' ')) {
        final i = available.where((i) => turn.choices[i] == word).firstOrNull;
        if (i != null) {
          restored.add(i);
          available.remove(i);
        }
      }
      if (available.isEmpty) order = restored;
    }
    previous = null;
    checks
      ..clear()
      ..addAll(turn.checks);
    failed = null;
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final provider = _provider;
    final state = ref.watch(provider);
    ref.listen(provider, (before, after) {
      final next = after.value?.turn;
      if (next != null &&
          (before?.value?.turn.promptId != next.promptId ||
              before?.value?.turn.stage != next.stage)) {
        _reset(next);
      }
    });
    final turn = state.value?.turn;
    final c = context.copy;
    if (turn == null) {
      return Center(
        child: state.hasError
            ? IdentityLoadError(
                error: state.error!,
                retry: () => ref.invalidate(provider),
              )
            : const LoadingSkeleton.form(),
      );
    }
    final busy = state.isLoading || state.value!.busy;
    final failure = state.value!.failure;
    final done = turn.stage == 'done';
    final ready = turn.stage == 'ready';
    final cops = turn.stage == 'cops';
    final feedback = turn.target != null;
    final spelling = turn.modality == 'spelling';
    final blocked =
        failure is IdentityFailure && failure.code == 'EXAM_IN_PROGRESS';
    final conflict =
        failure is IdentityFailure && failure.code == 'VERSION_CONFLICT';
    if (blocked) {
      return Center(child: Text(c.timedPaperInProgress));
    }
    final action = cops
        ? 'check'
        : feedback
        ? 'next'
        : 'submit';
    final enabled = !busy && !conflict;
    void update(List<int> value) {
      order = value;
      input.text = value.map((i) => turn.choices[i]).join(' ');
    }

    return WorkspaceActions(
      actions: [
        if (!done)
          TextButton.icon(
            icon: const Icon(Icons.pause),
            label: Text(c.pause),
            onPressed: busy
                ? null
                : () async {
                    if ((turn.stage == 'revised' || await _send('pause')) &&
                        mounted) {
                      leaving = true;
                      widget.finish();
                    }
                  },
          ),
      ],
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            controller: scroll,
            padding: const EdgeInsets.all(16),
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  if (options != null && !done)
                    DictationRoundHeader(
                      mode: 'typing',
                      position: turn.position,
                      total: turn.total,
                      onSettings: enabled ? _editOptions : null,
                    )
                  else ...[
                    Text(
                      '${spelling ? c.enSpelling : c.enSentences}  ·  ${turn.position} / ${turn.total}',
                      style: context.type.titleMedium,
                    ),
                    LinearProgressIndicator(
                      value: turn.position / turn.total,
                      semanticsLabel: spelling ? c.enSpelling : c.enSentences,
                    ),
                  ],
                  if (done) ...[
                    Text(c.enPracticeDone, style: context.type.headlineSmall),
                    FilledButton(
                      onPressed: widget.finish,
                      child: Text(c.finish),
                    ),
                  ] else ...[
                    if (!feedback ||
                        turn.prompt.isNotEmpty ||
                        turn.hint != null)
                      Panel(
                        tinted: ready,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 8,
                          children: [
                            if (turn.manual && !feedback) Text(c.enManual),
                            if (turn.context == 'cloze' && !feedback)
                              Text(c.enClue),
                            if (!feedback || turn.prompt.isNotEmpty)
                              Text(
                                turn.prompt.isEmpty
                                    ? (turn.manual ? c.enSpelling : c.enListen)
                                    : turn.prompt,
                                style: context.type.titleLarge,
                              ),
                            if (turn.audio && !feedback)
                              PracticeAudio(
                                key: ValueKey((turn.promptId, options, rate)),
                                voices: [
                                  options?.voice == 'en'
                                      ? PracticeVoice.en
                                      : PracticeVoice.uk,
                                ],
                                rate: rate,
                                autoplay: options?.autoplay ?? false,
                                repetitions:
                                    options?.repetitions.clamp(1, 5) ?? 1,
                                load: (_) => ref
                                    .read(provider.notifier)
                                    .audio(
                                      turn.promptId,
                                      voice: options?.voice,
                                    ),
                              ),
                            if (turn.hint case final advice?) Text(advice),
                          ],
                        ),
                      ),
                    if (feedback) ...[
                      Semantics(
                        liveRegion: true,
                        child: Text(switch (turn.status) {
                          'correct' => c.correct,
                          'pending' => c.enPending,
                          _ => c.practiceNotQuite,
                        }, style: context.type.titleMedium),
                      ),
                      for (final (label, value) in [
                        (c.enOriginal, turn.original),
                        (c.enEdited, turn.checked),
                        (c.enRevised, turn.revised),
                      ])
                        if (value != null) SelectableText('$label  ·  $value'),
                      Text.rich(
                        TextSpan(
                          children: [
                            for (final (index, rune)
                                in turn.target!.runes.indexed)
                              TextSpan(
                                text: String.fromCharCode(rune),
                                style: turn.highlight.contains(index)
                                    ? TextStyle(
                                        decoration: TextDecoration.underline,
                                        color: context.color.primary,
                                      )
                                    : null,
                              ),
                          ],
                        ),
                        semanticsLabel: turn.target,
                        style: context.type.headlineSmall,
                      ),
                      if (turn.example != null && turn.example != turn.target)
                        Text('${c.enGuided}  ·  ${turn.example}'),
                    ],
                    if (cops) ...[
                      Text(c.enChange, style: context.type.titleMedium),
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final (key, label) in [
                            ('capitals', c.enCaps),
                            ('order', c.enOrder),
                            ('punctuation', c.enPunctuation),
                            ('spelling', c.enSpelling),
                          ])
                            FilterChip(
                              selected: checks.contains(key),
                              onSelected: busy
                                  ? null
                                  : (yes) => setState(() {
                                      yes
                                          ? checks.add(key)
                                          : checks.remove(key);
                                    }),
                              label: Text(label),
                            ),
                        ],
                      ),
                      Text(c.enCops),
                    ],
                    if (ready && turn.context == 'choice')
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final option in turn.choices)
                            ChoiceChip(
                              label: Text(option),
                              selected: input.text == option,
                              onSelected: enabled
                                  ? (_) => setState(() => input.text = option)
                                  : null,
                            ),
                        ],
                      )
                    else if (ready && turn.context == 'order') ...[
                      OrderedAnswers<int>(
                        vertical: true,
                        order: order,
                        label: (i) => turn.choices[i],
                        onChanged: enabled
                            ? (v) => setState(() {
                                previous = order;
                                update(v);
                              })
                            : null,
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.undo),
                        label: Text(c.undoOrder),
                        onPressed: previous == null || !enabled
                            ? null
                            : () => setState(() {
                                update(previous!);
                                previous = null;
                              }),
                      ),
                    ] else if (!feedback ||
                        turn.stage == 'feedback' && turn.status != 'correct')
                      TextField(
                        controller: input,
                        enabled: enabled,
                        autocorrect: false,
                        enableSuggestions: false,
                        enableIMEPersonalizedLearning: false,
                        maxLines: 3,
                        minLines: 1,
                        maxLength: 500,
                        decoration: InputDecoration(
                          labelText: feedback ? c.enCorrected : c.answerLabel,
                          counterText: '',
                        ),
                      ),
                    if (failure != null)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          conflict ? c.enConflict : c.enRetry,
                          style: TextStyle(color: context.color.error),
                        ),
                      ),
                    if (conflict)
                      FilledButton(
                        onPressed: () => ref.invalidate(provider),
                        child: Text(c.retry),
                      )
                    else ...[
                      if (feedback &&
                          turn.stage == 'feedback' &&
                          turn.status != 'correct')
                        OutlinedButton(
                          onPressed: busy ? null : () => _send('revise'),
                          child: Text(c.enRevise),
                        ),
                      ValueListenableBuilder(
                        valueListenable: input,
                        builder: (context, value, _) => FilledButton(
                          onPressed:
                              busy || (!feedback && value.text.trim().isEmpty)
                              ? null
                              : () => _send(action),
                          child: busy
                              ? const ActionSpinner()
                              : Text(
                                  failed == action
                                      ? c.retry
                                      : feedback
                                      ? c.practiceNext
                                      : cops || turn.modality != 'sentence'
                                      ? c.enCheck
                                      : c.enReview,
                                ),
                        ),
                      ),
                      if (ready)
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 8,
                          children: [
                            if (turn.hint == null)
                              TextButton(
                                onPressed: busy ? null : () => _send('hint'),
                                child: Text(c.hint),
                              ),
                            TextButton(
                              onPressed: busy ? null : () => _send('unknown'),
                              child: Text(c.enUnknown),
                            ),
                            if (turn.audio)
                              TextButton(
                                onPressed: busy ? null : () => _send('skip'),
                                child: Text(c.practiceSkipQuestion),
                              ),
                          ],
                        ),
                    ],
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
