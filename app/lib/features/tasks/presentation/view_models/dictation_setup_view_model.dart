import 'dart:async';

import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../data/models/task_models.dart';
import '../../data/repositories/dictation_preferences.dart';
import '../../data/repositories/task_repository.dart';

part 'dictation_setup_view_model.g.dart';

typedef DictationSetupState = ({
  DictationSetup list,
  DictationPreferences preferences,
  List<int>? selection,
});

@riverpod
class DictationSetupViewModel extends _$DictationSetupViewModel {
  @override
  Future<DictationSetupState> build(
    IdentitySession session,
    AssignedTask task,
  ) async {
    final store = ref.watch(dictationPreferencesRepositoryProvider);
    final (list, selection) = await (
      session.request(
        ref.watch(taskRepositoryProvider.future),
        (repo) =>
            repo.dictationSetup(task.childId, task.id, includeWords: false),
      ),
      store.readSelection(task),
    ).wait;
    final passage = list.passage;
    final saved =
        await store.read(
          task,
          useLegacy: passage == null && !list.examActive,
        ) ??
        DictationPreferences(
          rate: passage?.rate ?? dictationNormalRate,
          modes: {
            if (passage != null)
              for (final mode in ['learn', 'practice', 'exam'])
                mode: DictationModeOptions(
                  repetitions: passage.repetitions,
                  secondsPerCharacter: passage.secondsPerCharacter,
                ),
          },
        );
    final mode = list.examActive
        ? 'exam'
        : const {'learn', 'practice', 'exam'}.contains(saved.mode)
        ? saved.mode
        : 'learn';
    final voice =
        saved.voice ??
        saved.modes[saved.mode]?.voice ??
        saved.modes.values.map((options) => options.voice).nonNulls.firstOrNull;
    return (
      list: list,
      preferences: saved.copyWith(
        mode: mode,
        voice: task.voices.contains(voice) ? voice : task.voices.firstOrNull,
        rate: dictationPlaybackRates.contains(saved.rate)
            ? saved.rate
            : passage?.rate ?? dictationNormalRate,
      ),
      selection: selection == null ? null : List<int>.unmodifiable(selection),
    );
  }

  Future<void> loadWords() async {
    final current = state.value!;
    if (current.list.examActive || current.list.words.isNotEmpty) return;
    state = const AsyncLoading();
    final result = await AsyncValue.guard(() async {
      final list = await session.request(
        ref.read(taskRepositoryProvider.future),
        (repo) => repo.dictationSetup(task.childId, task.id),
      );
      return (
        list: list,
        preferences: list.examActive
            ? current.preferences.copyWith(mode: 'exam')
            : current.preferences,
        selection: current.selection,
      );
    });
    if (ref.mounted) state = result;
  }

  void chooseMode(String mode) {
    final current = state.value!;
    if (current.list.examActive || current.preferences.mode == mode) return;
    _preferences(current.preferences.copyWith(mode: mode));
  }

  void setOptions(DictationModeOptions options) =>
      _preferences(state.value!.preferences.withOptions(options));

  void setAudio({required String? voice, required double rate}) =>
      _preferences(state.value!.preferences.copyWith(voice: voice, rate: rate));

  void _preferences(DictationPreferences preferences) {
    final current = state.value!;
    state = AsyncData((
      list: current.list,
      preferences: preferences,
      selection: current.selection,
    ));
    ref
        .read(dictationPreferencesRepositoryProvider)
        .write(task, preferences)
        .ignore();
  }

  void toggleWord(int index) {
    final selection = selectedWords(state.value!).toSet();
    if (!selection.add(index)) selection.remove(index);
    _select(selection.toList()..sort());
  }

  void toggleAll() {
    final current = state.value!;
    _select(
      selectedWords(current).length == current.list.total
          ? []
          : List.generate(current.list.total, (i) => i),
    );
  }

  void _select(List<int> selection) {
    final current = state.value!;
    if (current.list.examActive) return;
    state = AsyncData((
      list: current.list,
      preferences: current.preferences,
      selection: List<int>.unmodifiable(selection),
    ));
    ref
        .read(dictationPreferencesRepositoryProvider)
        .writeSelection(task, selection)
        .ignore();
  }
}

List<int> selectedWords(DictationSetupState state) {
  final count = state.list.total;
  final saved = state.selection;
  return saved == null
        ? List.generate(count, (i) => i)
        : saved.where((i) => i >= 0 && i < count).toSet().toList()
    ..sort();
}
