import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';
import '../view_models/task_view_models.dart';
import 'dictation_setup_view.dart';
import 'exercise_browser_exit.dart';
import 'exercise_exit_guard.dart';
import 'stroke_order_panel.dart';

class AssignedDictationPage extends ConsumerWidget {
  const AssignedDictationPage({
    super.key,
    required this.session,
    required this.child,
    required this.assignmentId,
    required this.exitGuard,
  });
  final IdentitySession session;
  final String child;
  final String? assignmentId;
  final ExerciseExitGuard exitGuard;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = childTasksProvider(session, child);
    return ref
        .watch(provider)
        .when(
          loading: () => const LoadingSkeleton.form(),
          error: (error, _) => IdentityLoadError(
            error: error,
            retry: () => ref.invalidate(provider),
          ),
          data: (list) {
            final task = list
                .where(
                  (task) => task.id == assignmentId && task.kind == 'dictation',
                )
                .firstOrNull;
            if (task == null) {
              return Text(context.copy.practiceSourceUnavailable);
            }
            return DictationPlayer(
              key: ValueKey(task.id),
              session: session,
              task: task,
              exitGuard: exitGuard,
            );
          },
        );
  }
}

class DictationPlayer extends ConsumerStatefulWidget {
  const DictationPlayer({
    super.key,
    required this.session,
    required this.task,
    this.exitGuard,
  });
  final IdentitySession session;
  final AssignedTask task;
  final ExerciseExitGuard? exitGuard;
  @override
  ConsumerState<DictationPlayer> createState() => _DictationPlayerState();
}

enum _DictationAction { previous, next, pause, reveal }

class _DictationPlayerState extends ConsumerState<DictationPlayer> {
  bool _confirming = false;
  bool _inMode = false;
  _DictationAction? _pending;
  late final void Function() _removeBrowserWarning;
  late final Future<bool> Function() _back = _returnToModes;

  Future<void> _run(
    _DictationAction action,
    Future<void> Function() work,
  ) async {
    setState(() => _pending = action);
    try {
      await work();
    } finally {
      if (mounted) setState(() => _pending = null);
    }
  }

  DictationViewModelProvider get _provider => dictationViewModelProvider(
    widget.session,
    widget.task.childId,
    widget.task.id,
  );

  @override
  void initState() {
    super.initState();
    _removeBrowserWarning = warnBeforeBrowserExit(() => _inMode);
  }

  @override
  void dispose() {
    _removeBrowserWarning();
    if (widget.exitGuard?.confirm == _back) widget.exitGuard?.confirm = null;
    super.dispose();
  }

  Future<bool> _returnToModes() async {
    final state = ref.read(_provider);
    final actions = ref.read(_provider.notifier);
    if (_confirming || state.busy) return false;
    if (state.turn?.finished ?? true) return actions.leave();
    final c = context.copy;
    _confirming = true;
    final restore = actions.holdForExit();
    try {
      final exam = state.turn?.mode == 'exam';
      final leave = await showConfirmationDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(exam ? c.dictationEndExam : c.dictationLeaveTitle),
          content: Text(exam ? c.dictationExamDiscard : c.dictationLeaveBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(c.dictationStay),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(exam ? c.dictationEndExamAction : c.dictationLeave),
            ),
          ],
        ),
      );
      if (!mounted) return false;
      if (leave == true) return await actions.leave();
      restore();
      return false;
    } finally {
      _confirming = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final provider = _provider;
    final state = ref.watch(provider);
    final actions = ref.read(provider.notifier);
    final turn = state.turn;
    final chinese = widget.task.subject == 'chinese';
    _inMode = turn != null && !turn.finished;
    widget.exitGuard?.confirm = turn != null || state.busy ? _back : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        if (turn == null)
          DictationSetupView(
            session: widget.session,
            task: widget.task,
            run: actions,
            busy: state.busy,
          )
        else if (turn.finished)
          Panel(
            child: Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const IconTile(Icons.check_circle_outline),
                Text(c.dictationFinished, style: context.type.titleMedium),
                FilledButton.tonal(
                  onPressed: actions.leave,
                  child: Text(c.dictationModes),
                ),
              ],
            ),
          )
        else ...[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              SectionTitle(switch (turn.mode) {
                'learn' => c.dictationLearn,
                'exam' => c.dictationExam,
                _ => c.practice,
              }),
              StatusLabel(
                c.dictationWordProgress(turn.position + 1, turn.total),
                turn.mode == 'exam' ? Icons.timer_outlined : Icons.list_alt,
              ),
            ],
          ),
          _wordPanel(context, turn, state, actions, chinese: chinese),
          if (turn.word case final word? when chinese && turn.mode != 'exam')
            StrokeOrderPanel(
              key: ValueKey(word),
              word: word,
              showLoading: !state.busy,
              pronounce: actions.pronounce,
            ),
        ],
        if (state.error case final error?)
          Semantics(
            liveRegion: true,
            child: Text(
              identityMessage(context, error),
              style: TextStyle(color: context.color.error),
            ),
          ),
      ],
    );
  }

  Widget _wordPanel(
    BuildContext context,
    DictationTurn turn,
    DictationState state,
    DictationViewModel actions, {
    required bool chinese,
  }) {
    final c = context.copy;
    final word = turn.word;
    final exam = turn.mode == 'exam';
    final last = turn.position + 1 == turn.total;
    final primary = IconButton.styleFrom(minimumSize: const Size.square(54));
    if (exam) {
      return Panel(
        tinted: state.writing != null && !turn.paused,
        child: Column(
          spacing: 16,
          children: [
            Text(
              turn.paused
                  ? c.dictationPaused
                  : (state.writing != null
                        ? c.dictationWriteNow
                        : c.dictationListen),
              style: context.type.titleLarge,
              textAlign: TextAlign.center,
            ),
            if (state.writing case final seconds?)
              Text(
                c.dictationTimeLeft(seconds),
                style: context.type.displaySmall,
              ),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                IconButton.filledTonal(
                  style: primary,
                  onPressed: state.busy
                      ? null
                      : () => _run(
                          _DictationAction.pause,
                          actions.toggleExamPause,
                        ),
                  icon: _pending == _DictationAction.pause
                      ? const ActionSpinner(size: 20)
                      : Icon(turn.paused ? Icons.play_arrow : Icons.pause),
                  tooltip: turn.paused ? c.resume : c.pause,
                ),
                IconButton.filled(
                  style: primary,
                  onPressed: state.busy || turn.paused
                      ? null
                      : () => _run(
                          _DictationAction.next,
                          () => actions.next(manual: true),
                        ),
                  icon:
                      state.busy &&
                          (_pending == null ||
                              _pending == _DictationAction.next)
                      ? const ActionSpinner(size: 20)
                      : Icon(last ? Icons.check : Icons.skip_next),
                  tooltip: last ? c.finish : c.dictationNext,
                ),
                if (state.error != null &&
                    !actions.retryingNext &&
                    !turn.paused)
                  IconButton.outlined(
                    style: primary,
                    onPressed: actions.play,
                    icon: const Icon(Icons.replay),
                    tooltip: c.retry,
                  ),
              ],
            ),
          ],
        ),
      );
    }
    final wordStyle = context.type.displayMedium?.copyWith(
      color: context.color.onPrimaryContainer,
    );
    return Panel(
      tinted: word != null,
      child: Column(
        spacing: 8,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 92),
            child: Center(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  word ?? c.dictationWrite,
                  textAlign: TextAlign.center,
                  style: word == null
                      ? context.type.titleMedium
                      : (chinese
                            ? chineseDictationStyle(wordStyle)
                            : wordStyle),
                ),
              ),
            ),
          ),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              IconButton.outlined(
                style: primary,
                tooltip: c.dictationPrevious,
                icon: _pending == _DictationAction.previous
                    ? const ActionSpinner(size: 20)
                    : const Icon(Icons.skip_previous),
                onPressed: state.busy || turn.position == 0
                    ? null
                    : () => _run(_DictationAction.previous, actions.previous),
              ),
              IconButton.filledTonal(
                style: primary,
                icon: Icon(
                  state.playing ? Icons.stop : Icons.volume_up_outlined,
                ),
                onPressed: state.busy
                    ? null
                    : (state.playing ? actions.stop : actions.play),
                tooltip: state.playing
                    ? c.practiceStopAudio
                    : c.practicePlayAudio,
              ),
              IconButton.filled(
                style: primary,
                tooltip: last ? c.finish : c.dictationNext,
                icon:
                    state.busy &&
                        (_pending == null || _pending == _DictationAction.next)
                    ? const ActionSpinner(size: 20)
                    : Icon(last ? Icons.check : Icons.skip_next),
                onPressed: state.busy
                    ? null
                    : () => _run(_DictationAction.next, actions.next),
              ),
            ],
          ),
          if (turn.mode == 'practice' && word == null)
            TextButton.icon(
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              icon: _pending == _DictationAction.reveal
                  ? const ActionSpinner()
                  : const Icon(Icons.visibility_outlined),
              onPressed: state.busy
                  ? null
                  : () => _run(_DictationAction.reveal, actions.reveal),
              label: Text(c.practiceShowAnswer),
            ),
        ],
      ),
    );
  }
}
