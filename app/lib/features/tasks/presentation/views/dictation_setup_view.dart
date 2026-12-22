import 'package:go_router/go_router.dart';
import 'package:ai_tutor/core/navigation/workspace_screen.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_audio.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';
import '../view_models/dictation_setup_view_model.dart';
import '../view_models/task_view_models.dart';
import 'dictation_review_sheet.dart';

String passageLabel(BuildContext context, String stage) {
  final c = context.copy;
  return switch (stage) {
    'checkup' => c.enCheckup,
    'choice' => c.enPickSpelling,
    'letters' => c.enLetters,
    'word' => c.enWord,
    'phrase' => c.enPhrase,
    'cloze' => c.enClueLabel,
    'sentence' => c.enSentences,
    'break' => c.enRest,
    _ => c.enPassage,
  };
}

String? passageHelp(BuildContext context, String stage) {
  final c = context.copy;
  return switch (stage) {
    'checkup' => c.enCheckupHelp,
    'letters' => c.enLettersHelp,
    'phrase' => c.enPhraseHelp,
    'sentence' => c.enSentenceHelp,
    'passage' => c.enPassageHelp,
    _ => null,
  };
}

class DictationSetupView extends HookConsumerWidget {
  const DictationSetupView({
    super.key,
    required this.session,
    required this.task,
    required this.run,
    required this.busy,
  });

  final IdentitySession session;
  final AssignedTask task;
  final DictationViewModel run;
  final bool busy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.copy;
    final expanded = useState(false);
    final provider = dictationSetupViewModelProvider(session, task);
    return ref
        .watch(provider)
        .when(
          loading: () => const LoadingSkeleton.form(),
          error: (error, _) => IdentityLoadError(
            error: error,
            retry: () => ref.invalidate(provider),
          ),
          data: (state) {
            final mode = state.preferences.mode;
            final options = state.preferences.options;
            final voice = state.preferences.voice;
            final rate = state.preferences.rate;
            final setup = ref.read(provider.notifier);
            final learn = mode == 'learn';
            final count = state.list.total;
            final examActive = state.list.examActive;
            final showingWords = expanded.value && state.list.words.isNotEmpty;
            final canType =
                mode == 'practice' && !examActive && task.subject == 'english';
            final typing = canType && options.typing;
            final selected = selectedWords(state);
            final all = selected.length == count;
            final currentStage = state.list.passage == null
                ? null
                : !all
                ? 'passage'
                : state.list.stages.contains(options.practiceStage)
                ? options.practiceStage
                : state.list.passage!.start;
            final summary = Text(
              c.dictationWordsSelected(selected.length, count),
              style: context.type.titleSmall,
            );
            final compact = TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 6),
            );
            final wordStyle = task.subject == 'chinese'
                ? chineseDictationStyle(context.type.bodyLarge)
                : null;
            final words = Wrap(
              spacing: 6,
              runSpacing: 5,
              children: [
                for (final (index, word) in state.list.words.indexed)
                  FilterChip(
                    selected: selected.contains(index),
                    label: Text(word, style: wordStyle),
                    onSelected: busy ? null : (_) => setup.toggleWord(index),
                  ),
              ],
            );
            final startLabel = switch (mode) {
              'learn' => c.dictationStartLearn,
              'exam' =>
                examActive ? c.dictationRestartExam : c.dictationStartExam,
              _ => c.dictationStartPractice,
            };
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                SectionTitle(task.title),
                if (examActive)
                  StatusLabel(
                    c.dictationExamWordCount(count),
                    Icons.list_alt_outlined,
                  )
                else
                  Panel(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        OverflowBar(
                          alignment: MainAxisAlignment.spaceBetween,
                          spacing: 4,
                          children: [
                            Tooltip(
                              message: c.dictationWords,
                              child: Semantics(
                                expanded: showingWords,
                                child: TextButton.icon(
                                  style: compact,
                                  onPressed: busy
                                      ? null
                                      : () {
                                          expanded.value = !showingWords;
                                          if (!showingWords) setup.loadWords();
                                        },
                                  icon: Icon(
                                    showingWords
                                        ? Icons.expand_less
                                        : Icons.expand_more,
                                  ),
                                  label: summary,
                                ),
                              ),
                            ),
                            TextButton(
                              style: compact,
                              onPressed: busy || count == 0
                                  ? null
                                  : setup.toggleAll,
                              child: Text(
                                all
                                    ? c.dictationClearWords
                                    : c.exerciseSelectAll,
                              ),
                            ),
                          ],
                        ),
                        if (count > 0) ...[
                          if (showingWords) words,
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TextButton.icon(
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                textStyle: context.type.labelLarge,
                              ),
                              onPressed: busy
                                  ? null
                                  : () => showDictationReview(
                                      context,
                                      session,
                                      task,
                                      voice,
                                    ),
                              icon: const Icon(Icons.spellcheck_rounded),
                              label: Text(c.dictationPickWords),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                Panel(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: ExpansionTile(
                    key: PageStorageKey(('dictation-settings', task.id)),
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 12),
                    title: Text(
                      c.roundSettings,
                      style: context.type.titleMedium,
                    ),
                    subtitle: Text(
                      [
                        if (voice != null) practiceVoiceLabel(context, voice),
                        [
                          c.dictationSpeedSlow,
                          c.dictationSpeedNormal,
                          c.dictationSpeedFast,
                        ][dictationPlaybackRates.indexOf(rate)],
                      ].join(' · '),
                    ),
                    leading: const IconTile(Icons.tune),
                    children: [
                      DictationAudioOptions(
                        voices: task.voices,
                        voice: voice,
                        rate: rate,
                        onVoiceChanged: busy
                            ? null
                            : (value) =>
                                  setup.setAudio(voice: value, rate: rate),
                        onRateChanged: busy
                            ? null
                            : (value) =>
                                  setup.setAudio(voice: voice, rate: value),
                      ),
                    ],
                  ),
                ),
                Panel(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 16,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final (value, label, icon) in [
                            (
                              'learn',
                              c.dictationLearn,
                              Icons.menu_book_outlined,
                            ),
                            ('practice', c.practice, Icons.edit_outlined),
                            (
                              'exam',
                              c.dictationExam,
                              Icons.assignment_outlined,
                            ),
                          ])
                            ChoiceChip(
                              selected: value == mode,
                              selectedColor: context.color.primaryContainer,
                              side: value == mode
                                  ? BorderSide(
                                      color: context.color.primary,
                                      width: 2,
                                    )
                                  : null,
                              showCheckmark: false,
                              labelPadding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              padding: const EdgeInsets.all(6),
                              label: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minWidth: 56,
                                  minHeight: 52,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  spacing: 4,
                                  children: [
                                    Icon(
                                      value == mode ? Icons.check_circle : icon,
                                    ),
                                    Text(
                                      label,
                                      textAlign: TextAlign.center,
                                      style: context.type.titleSmall,
                                    ),
                                  ],
                                ),
                              ),
                              onSelected: busy || examActive
                                  ? null
                                  : (selected) {
                                      if (selected) setup.chooseMode(value);
                                    },
                            ),
                        ],
                      ),
                      if (mode == 'exam')
                        StatusLabel(
                          c.examGuidance,
                          Icons.timer_outlined,
                          accent: warningColor(context),
                        ),
                      if (canType)
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(c.enType, style: context.type.titleSmall),
                          value: options.typing,
                          onChanged: busy
                              ? null
                              : (value) => setup.setOptions(
                                  options.copyWith(typing: value),
                                ),
                        ),
                      if (typing && currentStage != null)
                        if (all)
                          DropdownButtonFormField<String>(
                            key: ValueKey(currentStage),
                            isExpanded: true,
                            initialValue: currentStage,
                            decoration: InputDecoration(
                              labelText: c.enStartStage,
                              helperText: passageHelp(context, currentStage),
                              helperMaxLines: 12,
                            ),
                            items: [
                              for (final value in state.list.stages)
                                DropdownMenuItem(
                                  value: value,
                                  child: Text(passageLabel(context, value)),
                                ),
                            ],
                            onChanged: busy
                                ? null
                                : (value) => setup.setOptions(
                                    options.copyWith(practiceStage: value),
                                  ),
                          )
                        else
                          Text(c.enSubset),
                      if (!learn &&
                          !examActive &&
                          !(typing && currentStage == 'checkup'))
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            c.dictationRandomOrder,
                            style: context.type.titleSmall,
                          ),
                          value: options.randomOrder,
                          onChanged: busy
                              ? null
                              : (value) => setup.setOptions(
                                  options.copyWith(randomOrder: value),
                                ),
                        ),
                      DictationOptionsView(
                        mode: typing ? 'typing' : mode,
                        options: options,
                        onChanged: busy ? null : setup.setOptions,
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 56),
                        ),
                        onPressed: busy || (!examActive && selected.isEmpty)
                            ? null
                            : typing
                            ? () => context.push(
                                Uri(
                                  path: WorkspaceScreen.player.path,
                                  queryParameters: {'english': task.id},
                                ).toString(),
                                extra: (
                                  open: EnglishAction(
                                    action: 'open',
                                    randomOrder: options.randomOrder,
                                    practiceStage: currentStage,
                                    readings: currentStage == null
                                        ? null
                                        : options.repetitions,
                                    positions: selected,
                                  ),
                                  preferences: state.preferences,
                                  task: task,
                                ),
                              )
                            : () => run.start(
                                StartDictation(
                                  mode: mode,
                                  randomOrder:
                                      !learn &&
                                      !examActive &&
                                      options.randomOrder,
                                  voice: voice,
                                  repetitions: options.repetitions.clamp(1, 5),
                                  secondsPerCharacter: options
                                      .secondsPerCharacter
                                      .clamp(1, 30),
                                  positions: examActive || all
                                      ? null
                                      : selected,
                                ),
                                preferences: state.preferences,
                                learnWords: learn && state.list.words.isNotEmpty
                                    ? [
                                        for (final index in selected)
                                          state.list.words[index],
                                      ]
                                    : const [],
                              ),
                        icon: busy
                            ? const ActionSpinner(size: 20)
                            : const Icon(Icons.play_arrow),
                        label: Text(startLabel),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
  }
}

class DictationRoundHeader extends StatelessWidget {
  const DictationRoundHeader({
    super.key,
    required this.mode,
    required this.position,
    required this.total,
    required this.onSettings,
    this.saving = false,
  });
  final String mode;
  final int position, total;
  final VoidCallback? onSettings;
  final bool saving;

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            SectionTitle(switch (mode) {
              'typing' => c.enSpelling,
              'learn' => c.dictationLearn,
              'exam' => c.dictationExam,
              _ => c.practice,
            }),
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                TextButton.icon(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 52),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: saving
                      ? const ActionSpinner(size: 20)
                      : const Icon(Icons.tune),
                  onPressed: onSettings,
                  label: Text(c.identitySettings),
                ),
                Flexible(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      c.dictationWordProgress(position, total),
                      style: context.type.labelLarge?.copyWith(
                        color: context.color.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        LinearProgressIndicator(
          value: position / total,
          borderRadius: BorderRadius.circular(6),
          minHeight: 6,
          semanticsLabel: c.dictationWordProgress(position, total),
        ),
      ],
    );
  }
}

Future<({DictationModeOptions options, double rate})?> showDictationOptions(
  BuildContext context, {
  required String mode,
  required String? voice,
  required List<String> voices,
  required DictationModeOptions options,
  required double rate,
}) {
  final c = context.copy;
  final exam = mode == 'exam';
  return showWorkspaceDialog<({DictationModeOptions options, double rate})>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (context, setOptions) => SheetPanel(
        title: Text(c.identitySettings),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            DictationAudioOptions(
              voices: voices,
              voice: exam ? voice : options.voice ?? voice,
              rate: rate,
              onVoiceChanged: exam
                  ? null
                  : (voice) => setOptions(
                      () => options = options.copyWith(voice: voice),
                    ),
              onRateChanged: (value) => setOptions(() => rate = value),
            ),
            if (!exam)
              DictationOptionsView(
                mode: mode,
                options: options,
                onChanged: (value) => setOptions(() => options = value),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialog, (options: options, rate: rate)),
            child: Text(c.planSave),
          ),
        ],
      ),
    ),
  );
}

class DictationOptionsView extends StatelessWidget {
  const DictationOptionsView({
    super.key,
    required this.mode,
    required this.options,
    required this.onChanged,
  });

  final String mode;
  final DictationModeOptions options;
  final ValueChanged<DictationModeOptions>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final typing = mode == 'typing';
    final playback = mode == 'learn' || typing;
    final exam = mode == 'exam';
    final repetitions = options.repetitions.clamp(1, 5);
    const maxPace = 30;
    final pace = options.secondsPerCharacter.clamp(1, maxPace);
    return Column(
      spacing: 4,
      children: [
        if (!exam)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              playback ? c.dictationAutoPlay : c.dictationAutoNext,
              style: context.type.titleSmall,
            ),
            value: playback ? options.autoplay : options.automaticNext,
            onChanged: onChanged == null
                ? null
                : (value) => onChanged!(
                    playback
                        ? options.copyWith(autoplay: value)
                        : options.copyWith(automaticNext: value),
                  ),
          ),
        if (typing || exam || (!playback && options.automaticNext))
          _setting(
            context,
            c.dictationRepetitions,
            _stepper(
              context,
              c.dictationRepetitions,
              '$repetitions',
              repetitions,
              5,
              onChanged == null
                  ? null
                  : (value) => onChanged!(options.copyWith(repetitions: value)),
            ),
          ),
        if (exam || (!playback && options.automaticNext))
          _setting(
            context,
            c.dictationPace,
            _stepper(
              context,
              c.dictationPace,
              c.dictationTimeLeft(pace),
              pace,
              maxPace,
              onChanged == null
                  ? null
                  : (value) => onChanged!(
                      options.copyWith(secondsPerCharacter: value),
                    ),
            ),
          ),
      ],
    );
  }

  Widget _setting(BuildContext context, String label, Widget value) =>
      LayoutBuilder(
        builder: (context, bounds) => Row(
          spacing: 8,
          children: [
            Expanded(child: Text(label, style: context.type.titleSmall)),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: bounds.maxWidth * .72,
                minHeight: 48,
              ),
              child: value,
            ),
          ],
        ),
      );

  Widget _stepper(
    BuildContext context,
    String label,
    String display,
    int value,
    int max,
    ValueChanged<int>? change,
  ) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: context.copy.dictationDecrease(label),
        onPressed: change != null && value > 1 ? () => change(value - 1) : null,
        icon: const Icon(Icons.remove),
      ),
      SizedBox(
        width: 48,
        child: Text(
          display,
          textAlign: TextAlign.center,
          style: context.type.labelLarge,
        ),
      ),
      IconButton(
        tooltip: context.copy.dictationIncrease(label),
        onPressed: change != null && value < max
            ? () => change(value + 1)
            : null,
        icon: const Icon(Icons.add),
      ),
    ],
  );
}

class DictationAudioOptions extends StatelessWidget {
  const DictationAudioOptions({
    super.key,
    required this.voices,
    required this.voice,
    required this.rate,
    required this.onVoiceChanged,
    required this.onRateChanged,
  });

  final List<String> voices;
  final String? voice;
  final double rate;
  final ValueChanged<String>? onVoiceChanged;
  final ValueChanged<double>? onRateChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final stops = [
      c.dictationSpeedSlow,
      c.dictationSpeedNormal,
      c.dictationSpeedFast,
    ];
    final chosen = dictationPlaybackRates.indexOf(rate);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (voices.isNotEmpty)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(c.dictationVoice, style: context.type.titleSmall),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final option in voices)
                    ChoiceChip(
                      label: Text(practiceVoiceLabel(context, option)),
                      selected: option == voice,
                      onSelected: onVoiceChanged == null || voices.length == 1
                          ? null
                          : (_) => onVoiceChanged!(option),
                    ),
                ],
              ),
            ],
          ),
        Row(
          spacing: 12,
          children: [
            Expanded(
              flex: 2,
              child: Text(
                c.dictationPlaybackSpeed,
                style: context.type.titleSmall,
              ),
            ),
            Expanded(
              flex: 3,
              child: Column(
                children: [
                  Semantics(
                    label: c.dictationPlaybackSpeed,
                    child: SizedBox(
                      height: 48,
                      child: Slider(
                        max: 2,
                        divisions: 2,
                        value: chosen.toDouble(),
                        label: stops[chosen],
                        semanticFormatterCallback: (value) =>
                            stops[value.round()],
                        onChanged: onRateChanged == null
                            ? null
                            : (value) => onRateChanged!(
                                dictationPlaybackRates[value.round()],
                              ),
                      ),
                    ),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (index, label) in stops.indexed)
                        Expanded(
                          child: Text(
                            label,
                            textAlign: const [
                              TextAlign.start,
                              TextAlign.center,
                              TextAlign.end,
                            ][index],
                            style: index == chosen
                                ? context.type.labelMedium?.copyWith(
                                    color: context.color.primary,
                                  )
                                : context.type.labelMedium,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
