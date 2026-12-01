import 'package:ai_tutor/core/navigation/workspace_actions.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_audio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';
import '../view_models/dictation_setup_view_model.dart';
import '../view_models/task_view_models.dart';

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
            final voice = task.voices.contains(options.voice)
                ? options.voice
                : task.voices.firstOrNull;
            final repetitions = options.repetitions.clamp(1, 5);
            const maxPace = 30;
            final pace = options.secondsPerCharacter.clamp(1, maxPace);
            final setup = ref.read(provider.notifier);
            final exam = mode == 'exam';
            final learn = mode == 'learn';
            final count = state.list.total;
            final examActive = state.list.examActive;
            final selected = selectedWords(state);
            final all = selected.length == count;
            final wordStyle = task.subject == 'chinese'
                ? chineseDictationStyle(context.type.bodyLarge)
                : null;
            final settings = Panel(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Column(
                spacing: 4,
                children: [
                  if (task.voices.isNotEmpty)
                    _setting(
                      context,
                      c.dictationVoice,
                      Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 4,
                        children: [
                          for (final option in task.voices)
                            ChoiceChip(
                              labelPadding: const EdgeInsets.symmetric(
                                horizontal: 2,
                              ),
                              showCheckmark: false,
                              label: Text(practiceVoiceLabel(context, option)),
                              selected: voice == option,
                              onSelected: busy || task.voices.length == 1
                                  ? null
                                  : (_) => setup.setOptions(
                                      options.copyWith(voice: option),
                                    ),
                            ),
                        ],
                      ),
                    ),
                  if (!exam)
                    _setting(
                      context,
                      learn ? c.dictationAutoPlay : c.dictationAutoNext,
                      Semantics(
                        label: learn
                            ? c.dictationAutoPlay
                            : c.dictationAutoNext,
                        child: Switch(
                          value: learn
                              ? options.autoplay
                              : options.automaticNext,
                          onChanged: busy
                              ? null
                              : (value) => setup.setOptions(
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
                        busy
                            ? null
                            : (value) => setup.setOptions(
                                options.copyWith(repetitions: value),
                              ),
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
                        busy
                            ? null
                            : (value) => setup.setOptions(
                                options.copyWith(secondsPerCharacter: value),
                              ),
                      ),
                    ),
                  ],
                ],
              ),
            );
            return WorkspaceActions(
              actions: [
                IconButton.filledTonal(
                  tooltip: c.dictationStart,
                  onPressed: busy || (!examActive && selected.isEmpty)
                      ? null
                      : () => run.start(
                          StartDictation(
                            mode: mode,
                            voice: voice,
                            repetitions: repetitions,
                            secondsPerCharacter: pace,
                            positions: examActive || all ? null : selected,
                          ),
                          autoplay: options.autoplay,
                          automaticNext: options.automaticNext,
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
                ),
              ],
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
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
                          Row(
                            children: [
                              Expanded(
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
                  DefaultTabController(
                    key: ValueKey(mode),
                    length: 3,
                    initialIndex: const [
                      'learn',
                      'practice',
                      'exam',
                    ].indexOf(mode),
                    child: ExcludeFocus(
                      excluding: busy || examActive,
                      child: IgnorePointer(
                        ignoring: busy || examActive,
                        child: TabBar(
                          tabs: [
                            Tab(text: c.dictationLearn),
                            Tab(text: c.practice),
                            Tab(text: c.dictationExam),
                          ],
                          onTap: (index) => setup.chooseMode(
                            const ['learn', 'practice', 'exam'][index],
                          ),
                        ),
                      ),
                    ),
                  ),
                  settings,
                ],
              ),
            );
          },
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
