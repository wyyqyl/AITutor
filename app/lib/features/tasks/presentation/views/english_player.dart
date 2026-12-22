import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/navigation/workspace_actions.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/answer_choices.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_audio.dart';
import 'package:ai_tutor/features/practice_sets/data/models/practice_set_models.dart';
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

class _EnglishFeedback extends StatelessWidget {
  const _EnglishFeedback(this.turn);
  final EnglishTurn turn;

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final (label, icon, accent) = switch (turn.status) {
      'correct' => (c.correct, Icons.check_circle, successColor(context)),
      'pending' => (c.enPending, Icons.schedule, warningColor(context)),
      'unknown' => (c.enUnknown, Icons.help_outline, context.color.primary),
      _ => (c.practiceNotQuite, Icons.cancel_outlined, context.color.error),
    };
    final answer = turn.revised ?? turn.checked ?? turn.original;
    final target = turn.target!;
    final caption = context.type.labelLarge?.copyWith(
      color: context.color.onSurfaceVariant,
    );
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Semantics(
            liveRegion: true,
            child: Row(
              spacing: 10,
              children: [
                Icon(icon, color: accent, size: 28),
                Expanded(
                  child: Text(
                    label,
                    style: context.type.headlineSmall?.copyWith(color: accent),
                  ),
                ),
              ],
            ),
          ),
          if (turn.prompt.isNotEmpty)
            Text(turn.prompt, style: context.type.bodyLarge),
          if (turn.gaps > 1)
            for (final (i, result) in turn.gapResults.indexed) ...[
              const Divider(),
              Text(
                '${c.enClueLabel} ${i + 1} · ${result == 'correct'
                    ? c.correct
                    : result == 'unknown'
                    ? c.enUnknown
                    : c.practiceNotQuite}',
                style: context.type.titleMedium?.copyWith(
                  color: result == 'correct' ? successColor(context) : accent,
                ),
              ),
              Text(
                '${turn.revised == null ? c.answerLabel : c.enCorrected} · ${answer?.split('\n').elementAtOrNull(i) ?? '—'}',
              ),
              if (result != 'correct')
                Text(
                  '${c.exerciseAnswer} · ${target.split('\n')[i]}',
                  style: context.type.titleMedium?.copyWith(
                    color: successColor(context),
                  ),
                ),
            ]
          else if (answer != null) ...[
            Text(
              turn.revised == null ? c.answerLabel : c.enCorrected,
              style: caption,
            ),
            SelectableText(answer, style: context.type.titleLarge),
          ],
          if (turn.gaps <= 1 && answer != target) ...[
            const Divider(),
            Text(
              turn.status == 'pending' ? c.enGuided : c.exerciseAnswer,
              style: caption,
            ),
            Text.rich(
              TextSpan(
                children: [
                  for (final (index, rune) in target.runes.indexed)
                    TextSpan(
                      text: String.fromCharCode(rune),
                      style: turn.highlight.contains(index)
                          ? TextStyle(
                              decoration: TextDecoration.underline,
                              decorationThickness: 2,
                              color: context.color.primary,
                            )
                          : null,
                    ),
                ],
              ),
              semanticsLabel: target,
              style: context.type.titleLarge?.copyWith(
                color: successColor(context),
              ),
            ),
          ],
          if (turn.original != null && turn.original != answer)
            Text('${c.enOriginal} · ${turn.original}', style: caption),
          if (turn.checked != null &&
              turn.checked != turn.original &&
              turn.checked != answer)
            Text('${c.enEdited} · ${turn.checked}', style: caption),
          if (turn.hint != null &&
              turn.readings == null &&
              turn.status != 'correct')
            Text(turn.hint!),
          if (turn.example != null && turn.example != target)
            Text('${c.enGuided} · ${turn.example}'),
        ],
      ),
    );
  }
}

class _EnglishPlayerState extends ConsumerState<EnglishPlayer> {
  final input = TextEditingController();
  final scroll = ScrollController();
  final checks = <String>{};
  List<int> order = [];
  List<int>? previous;
  String? failed;
  bool leaving = false;
  late var open = widget.practice?.open;
  late var preferences = widget.practice?.preferences;
  DictationModeOptions? get options => preferences?.options;
  double get rate => preferences?.rate ?? dictationNormalRate;

  void _remember(DictationModeOptions options, {double? rate}) {
    preferences = preferences!.withOptions(options, rate: rate);
    ref.read(_provider.notifier).remember(widget.practice!.task, preferences!);
  }

  EnglishRoundProvider get _provider => englishRoundProvider(
    widget.session,
    widget.child,
    widget.assignment,
    open: open,
  );

  Future<void> _review(EnglishTurn current) async {
    FocusScope.of(context).unfocus();
    final model = ref.read(_provider.notifier);
    final limit = (current.batch - 1) * maxExerciseQuestions + current.position;
    var position = limit - 1;
    var request = model.review(current, position);
    await showWorkspaceDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final c = context.copy;
          void go(int index) {
            if (index == limit) {
              Navigator.pop(context);
            } else {
              update(() {
                position = index;
                request = model.review(current, position);
              });
            }
          }

          return SheetPanel(
            title: CloseSheetTitle('${c.enEarlier} · $position'),
            content: FutureBuilder(
              key: ValueKey(position),
              future: request,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return IdentityLoadError(
                    error: snapshot.error!,
                    retry: () => go(position),
                  );
                }
                final turn = snapshot.data;
                if (turn == null) return const LinearProgressIndicator();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    if (turn.target != null)
                      _EnglishFeedback(turn)
                    else ...[
                      Text(c.enUnattempted),
                      if (turn.prompt.isNotEmpty) Text(turn.prompt),
                    ],
                    if (turn.audio)
                      PracticeAudio(
                        voices: [
                          options?.voice == 'en'
                              ? PracticeVoice.en
                              : PracticeVoice.uk,
                        ],
                        rate: rate,
                        load: (_) => model.audio(
                          turn.promptId,
                          voice: options?.voice,
                          readings: turn.readings == null ? null : 1,
                          rate: turn.readings == null ? null : rate,
                        ),
                      ),
                  ],
                );
              },
            ),
            actions: [
              if (position > 1)
                TextButton(
                  onPressed: () => go(position - 1),
                  child: Text(c.practicePreviousQuestion),
                ),
              FilledButton(
                onPressed: () => go(position + 1),
                child: Text(
                  position + 1 == limit ? c.enReturnPractice : c.practiceNext,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _editOptions() async {
    final updated = await showDictationOptions(
      context,
      mode: 'typing',
      voice: options!.voice,
      voices: widget.practice!.task.voices,
      options: options!,
      rate: rate,
    );
    if (mounted && updated != null) {
      setState(() => _remember(updated.options, rate: updated.rate));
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
      response: ['unknown', 'skip', 'next', 'compare'].contains(action)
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
    final response = turn.checked ?? turn.original ?? '';
    final editText =
        turn.stage == 'cops' ||
        (turn.stage == 'feedback' &&
            turn.status != 'correct' &&
            (turn.gaps > 1 || response.trim().contains(' ')));
    input.text = turn.draft ?? (editText ? response : '');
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
    final canRevise = turn.stage == 'feedback' && turn.status != 'correct';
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
                  if (turn.readings != null)
                    Text(
                      [
                        passageLabel(context, turn.context),
                        if (turn.batches > 1)
                          '${c.enBatch} ${turn.batch} / ${turn.batches}',
                      ].join(' · '),
                      style: context.type.titleSmall,
                    ),
                  if (!done &&
                      spelling &&
                      (turn.position > 1 || turn.batch > 1))
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        icon: const Icon(Icons.arrow_back),
                        label: Text(c.practicePreviousQuestion),
                        onPressed: enabled ? () => _review(turn) : null,
                      ),
                    ),
                  if (done) ...[
                    Text(c.enPracticeDone, style: context.type.headlineSmall),
                    FilledButton(
                      onPressed: widget.finish,
                      child: Text(c.finish),
                    ),
                  ] else ...[
                    if (feedback)
                      _EnglishFeedback(turn)
                    else
                      Panel(
                        tinted: ready,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 8,
                          children: [
                            if (turn.manual)
                              Text(
                                turn.readings == null
                                    ? c.enManual
                                    : c.enManualChunk,
                              ),
                            if (turn.context == 'letters')
                              Text(c.enLettersHelp),
                            if (turn.context == 'cloze')
                              Text(turn.gaps > 1 ? c.enGaps : c.enClue),
                            if (turn.comparison && turn.prompt.isNotEmpty)
                              Text(c.enComparison),
                            if (turn.prompt.isNotEmpty || !turn.manual)
                              Text(
                                turn.context == 'choice' &&
                                        turn.readings != null
                                    ? c.enPickSpelling
                                    : turn.prompt.isEmpty
                                    ? c.enListen
                                    : turn.prompt,
                                style: context.type.titleLarge,
                              ),
                            if (turn.audio)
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
                                    options?.repetitions.clamp(1, 5) ??
                                    turn.readings ??
                                    1,
                                load: (_) => ref
                                    .read(provider.notifier)
                                    .audio(
                                      turn.promptId,
                                      voice: options?.voice,
                                      readings: turn.readings == null
                                          ? null
                                          : options?.repetitions ??
                                                turn.readings,
                                      rate: turn.readings == null ? null : rate,
                                    ),
                              ),
                            if (turn.hint case final advice?) Text(advice),
                          ],
                        ),
                      ),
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
                    ] else if (turn.gaps > 1 && (!feedback || canRevise))
                      for (var i = 0; i < turn.gaps; i++)
                        TextFormField(
                          key: ValueKey((turn.promptId, turn.stage, i)),
                          initialValue:
                              input.text.split('\n').elementAtOrNull(i) ?? '',
                          enabled: enabled,
                          autofocus: i == 0 && !feedback,
                          autocorrect: false,
                          enableSuggestions: false,
                          enableIMEPersonalizedLearning: false,
                          maxLength: 249,
                          textInputAction: i + 1 == turn.gaps
                              ? TextInputAction.done
                              : TextInputAction.next,
                          onChanged: (value) {
                            final parts = input.text.split('\n');
                            while (parts.length < turn.gaps) {
                              parts.add('');
                            }
                            parts[i] = value;
                            input.text = parts.join('\n');
                          },
                          onFieldSubmitted: (_) {
                            if (i + 1 == turn.gaps &&
                                enabled &&
                                input.text.trim().isNotEmpty) {
                              _send(canRevise ? 'revise' : action);
                            }
                          },
                          decoration: InputDecoration(
                            labelText:
                                '${feedback ? c.enCorrected : c.enClueLabel} ${i + 1}',
                            counterText: '',
                          ),
                        )
                    else if (!feedback || canRevise)
                      TextField(
                        key: ValueKey((turn.promptId, turn.stage)),
                        controller: input,
                        enabled: enabled,
                        autofocus: !feedback,
                        keyboardType: TextInputType.text,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (value) {
                          if (enabled && value.trim().isNotEmpty) {
                            _send(canRevise ? 'revise' : action);
                          }
                        },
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
                      if (turn.compare)
                        OutlinedButton.icon(
                          icon: const Icon(Icons.compare_arrows),
                          onPressed: enabled ? () => _send('compare') : null,
                          label: Text(c.enCompare),
                        ),
                      if (canRevise)
                        ValueListenableBuilder(
                          valueListenable: input,
                          builder: (context, value, _) => OutlinedButton(
                            onPressed: busy || value.text.trim().isEmpty
                                ? null
                                : () => _send('revise'),
                            child: Text(c.enRevise),
                          ),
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
                  if (turn.suggested case final stage?
                      when done ||
                          turn.position < turn.total ||
                          turn.batch < turn.batches)
                    if (stage == 'break')
                      Text(c.enRest)
                    else if (open != null)
                      OutlinedButton.icon(
                        icon: const Icon(Icons.arrow_forward),
                        label: Text(
                          '${c.enTryNext} · ${passageLabel(context, stage)}',
                        ),
                        onPressed: enabled
                            ? () => setState(() {
                                _remember(
                                  options!.copyWith(practiceStage: stage),
                                );
                                open = EnglishAction(
                                  action: 'open',
                                  randomOrder: options!.randomOrder,
                                  practiceStage: stage,
                                  readings: options?.repetitions,
                                );
                              })
                            : null,
                      ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
