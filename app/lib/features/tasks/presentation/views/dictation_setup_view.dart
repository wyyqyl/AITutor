import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_audio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';
import '../view_models/dictation_setup_view_model.dart';
import '../view_models/task_view_models.dart';
import 'dictation_review_sheet.dart';

class DictationSetupView extends ConsumerWidget {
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
            final options =
                state.preferences.modes[mode] ?? const DictationModeOptions();
            final voice = state.preferences.voice;
            final rate = state.preferences.rate;
            final setup = ref.read(provider.notifier);
            final learn = mode == 'learn';
            final count = state.list.total;
            final examActive = state.list.examActive;
            final selected = selectedWords(state);
            final all = selected.length == count;
            final wordStyle = task.subject == 'chinese'
                ? chineseDictationStyle(context.type.bodyLarge)
                : null;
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
                    padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    c.dictationWordsSelected(
                                      selected.length,
                                      count,
                                    ),
                                    style: context.type.titleSmall,
                                  ),
                                ),
                                IconButton(
                                  tooltip: all
                                      ? c.dictationClearWords
                                      : c.exerciseSelectAll,
                                  icon: Icon(
                                    all ? Icons.deselect : Icons.select_all,
                                  ),
                                  onPressed: busy || count == 0
                                      ? null
                                      : setup.toggleAll,
                                ),
                              ],
                            ),
                            if (state.list.words.isNotEmpty)
                              TextButton.icon(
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
                          ],
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 5,
                          children: [
                            for (final (index, word)
                                in state.list.words.indexed)
                              FilterChip(
                                selected: selected.contains(index),
                                label: Text(word, style: wordStyle),
                                onSelected: busy
                                    ? null
                                    : (_) => setup.toggleWord(index),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                Panel(
                  child: DictationAudioOptions(
                    voices: task.voices,
                    voice: voice,
                    rate: rate,
                    onVoiceChanged: busy
                        ? null
                        : (value) => setup.setAudio(voice: value, rate: rate),
                    onRateChanged: busy
                        ? null
                        : (value) => setup.setAudio(voice: voice, rate: value),
                  ),
                ),
                Panel(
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
                              showCheckmark: false,
                              labelPadding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              padding: const EdgeInsets.all(6),
                              label: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minWidth: 58,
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
                      DictationOptionsView(
                        mode: mode,
                        options: options,
                        onChanged: busy ? null : setup.setOptions,
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 56),
                        ),
                        onPressed: busy || (!examActive && selected.isEmpty)
                            ? null
                            : () => run.start(
                                StartDictation(
                                  mode: mode,
                                  voice: voice,
                                  repetitions: options.repetitions.clamp(1, 5),
                                  secondsPerCharacter: options
                                      .secondsPerCharacter
                                      .clamp(1, 30),
                                  positions: examActive || all
                                      ? null
                                      : selected,
                                ),
                                autoplay: options.autoplay,
                                automaticNext: options.automaticNext,
                                rate: rate,
                                learnWords: learn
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
    final learn = mode == 'learn';
    final exam = mode == 'exam';
    final repetitions = options.repetitions.clamp(1, 5);
    const maxPace = 30;
    final pace = options.secondsPerCharacter.clamp(1, maxPace);
    return Column(
      spacing: 4,
      children: [
        if (!exam)
          _setting(
            context,
            learn ? c.dictationAutoPlay : c.dictationAutoNext,
            Semantics(
              label: learn ? c.dictationAutoPlay : c.dictationAutoNext,
              child: Switch(
                value: learn ? options.autoplay : options.automaticNext,
                onChanged: onChanged == null
                    ? null
                    : (value) => onChanged!(
                        learn
                            ? options.copyWith(autoplay: value)
                            : options.copyWith(automaticNext: value),
                      ),
              ),
            ),
          ),
        if (exam || (!learn && options.automaticNext)) ...[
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
