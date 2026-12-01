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

enum _DictationAction { previous, next, select, pause, reveal }

class _DictationPlayerState extends ConsumerState<DictationPlayer> {
  bool _confirming = false;
  bool _examInProgress = false;
  ({int position, String letter})? _characterSelection;
  _DictationAction? _pending;
  late final void Function() _removeBrowserWarning;
  late final Future<bool> Function() _back = _returnToModes;

  Future<void> _run(
    _DictationAction action,
    Future<void> Function() work,
  ) async {
    setState(() {
      _pending = action;
      if (action != _DictationAction.reveal) _characterSelection = null;
    });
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
    _removeBrowserWarning = warnBeforeBrowserExit(() => _examInProgress);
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
    if (state.turn?.mode != 'exam' || state.turn!.finished) {
      _characterSelection = null;
      return actions.leave();
    }
    final c = context.copy;
    _confirming = true;
    final restore = actions.holdForExit();
    try {
      final leave = await showConfirmationDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(c.dictationEndExam),
          content: Text(c.dictationExamDiscard),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(c.dictationStay),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(c.dictationEndExamAction),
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
    _examInProgress = turn?.mode == 'exam' && !turn!.finished;
    widget.exitGuard?.confirm = turn != null || state.busy ? _back : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        if (state.error case final error?)
          Semantics(
            liveRegion: true,
            child: Text(
              identityMessage(context, error),
              style: TextStyle(color: context.color.error),
            ),
          ),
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
          _lesson(context, turn, state, actions, chinese),
        ],
      ],
    );
  }

  Widget _lesson(
    BuildContext context,
    DictationTurn turn,
    DictationState state,
    DictationViewModel actions,
    bool chinese,
  ) {
    final word = turn.word;
    final letters = chinese && turn.mode != 'exam' && word != null
        ? chineseDictationCharacters(word)
        : const <String>{};
    final selected = _characterSelection;
    final character =
        selected?.position == turn.position &&
            letters.contains(selected?.letter)
        ? selected!.letter
        : letters.firstOrNull;
    final wordCard = _wordPanel(
      context,
      turn,
      state,
      actions,
      chinese: chinese,
      character: character,
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        wordCard,
        if (word != null && character != null)
          StrokeOrderPanel(
            key: ValueKey(word),
            word: word,
            character: character,
            showLoading: !state.busy,
            pronounce: actions.pronounce,
          ),
      ],
    );
    if (turn.mode != 'learn' ||
        MediaQuery.sizeOf(context).width < compactWidth ||
        actions.learnWords.isEmpty) {
      return content;
    }
    return LayoutBuilder(
      builder: (context, bounds) {
        const gap = 12.0;
        final listWidth = chinese
            ? (bounds.maxWidth * .26).clamp(144.0, 280.0)
            : (bounds.maxWidth - gap) / 2;
        final listHeight = chinese
            ? null
            : MediaQuery.sizeOf(context).height * .7;
        return Stack(
          key: const ValueKey('dictation-learn-layout'),
          children: [
            PositionedDirectional(
              start: 0,
              top: 0,
              bottom: chinese ? 0 : null,
              height: listHeight,
              width: listWidth,
              child: Panel(
                key: const ValueKey('dictation-learn-word-list'),
                padding: const EdgeInsets.all(8),
                child: Semantics(
                  label: context.copy.dictationWords,
                  container: true,
                  child: ListView.builder(
                    key: PageStorageKey(('dictation-learn-words', turn.id)),
                    primary: false,
                    itemCount: actions.learnWords.length,
                    itemBuilder: (context, index) => ListTile(
                      minTileHeight: 44,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      selected: index == turn.position,
                      selectedTileColor: context.color.primaryContainer,
                      selectedColor: context.color.onPrimaryContainer,
                      title: Text(
                        actions.learnWords[index],
                        style: chinese
                            ? chineseDictationStyle(context.type.titleMedium)
                            : null,
                      ),
                      onTap: state.busy || index == turn.position
                          ? null
                          : () => _run(
                              _DictationAction.select,
                              () => actions.selectWord(index),
                            ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsetsDirectional.only(start: listWidth + gap),
              child: listHeight == null
                  ? content
                  : ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: listWidth,
                        minHeight: listHeight,
                      ),
                      child: wordCard,
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _wordPanel(
    BuildContext context,
    DictationTurn turn,
    DictationState state,
    DictationViewModel actions, {
    required bool chinese,
    required String? character,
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
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 8,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 92),
            child: Center(
              child: character != null && word != null
                  ? _wordCharacters(
                      context,
                      turn.position,
                      word,
                      character,
                      state.busy,
                    )
                  : Semantics(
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
          if (state.writing case final seconds?)
            Text(c.dictationTimeLeft(seconds), style: context.type.titleLarge),
          if (turn.mode == 'practice')
            TextButton.icon(
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              icon: _pending == _DictationAction.reveal
                  ? const ActionSpinner()
                  : Icon(
                      word == null
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
              onPressed: state.busy
                  ? null
                  : word == null
                  ? () => _run(_DictationAction.reveal, actions.reveal)
                  : () {
                      _characterSelection = null;
                      actions.hideAnswer();
                    },
              label: Text(
                word == null ? c.practiceShowAnswer : c.practiceHideAnswer,
              ),
            ),
        ],
      ),
    );
  }

  Widget _wordCharacters(
    BuildContext context,
    int position,
    String word,
    String selected,
    bool busy,
  ) {
    final letters = chineseDictationCharacters(word);
    final style = chineseDictationStyle(context.type.displaySmall);
    return Semantics(
      label: context.copy.dictationCharacters,
      container: true,
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final letter in word.runes.map(String.fromCharCode))
            if (letters.contains(letter))
              Semantics(
                selected: letter == selected,
                child: TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size.square(44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4,
                    ),
                    foregroundColor: context.color.onPrimaryContainer,
                    backgroundColor: letter == selected
                        ? context.color.surface.withValues(alpha: 0.65)
                        : null,
                  ),
                  onPressed: busy
                      ? null
                      : () => setState(
                          () => _characterSelection = (
                            position: position,
                            letter: letter,
                          ),
                        ),
                  child: Text(letter, style: style),
                ),
              )
            else
              Text(
                letter,
                style: style?.copyWith(color: context.color.onPrimaryContainer),
              ),
        ],
      ),
    );
  }
}
