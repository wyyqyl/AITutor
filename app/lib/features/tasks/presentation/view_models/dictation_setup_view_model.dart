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
  Map<String, List<int>?> selections,
});

@riverpod
class DictationSetupViewModel extends _$DictationSetupViewModel {
  @override
  Future<DictationSetupState> build(
    IdentitySession session,
    AssignedTask task,
  ) async {
    final store = ref.watch(dictationPreferencesRepositoryProvider);
    final (list, saved, learn, practice) = await (
      session.request(
        ref.watch(taskRepositoryProvider.future),
        (repo) => repo.dictationSetup(task.childId, task.id),
      ),
      store.read(task.childId, task.subject),
      store.readSelection(task, 'learn'),
      store.readSelection(task, 'practice'),
    ).wait;
    final mode = list.examActive
        ? 'exam'
        : const {'learn', 'practice', 'exam'}.contains(saved.mode)
        ? saved.mode
        : 'learn';
    return (
      list: list,
      preferences: saved.copyWith(mode: mode),
      selections: Map<String, List<int>?>.unmodifiable({
        'learn': learn,
        'practice': practice,
      }),
    );
  }

  void chooseMode(String mode) {
    final current = state.value!;
    if (current.list.examActive || current.preferences.mode == mode) return;
    _preferences(current.preferences.copyWith(mode: mode));
  }

  void setOptions(DictationModeOptions options) {
    final preferences = state.value!.preferences;
    _preferences(
      preferences.copyWith(
        modes: {...preferences.modes, preferences.mode: options},
      ),
    );
  }

  void _preferences(DictationPreferences preferences) {
    final current = state.value!;
    state = AsyncData((
      list: current.list,
      preferences: preferences,
      selections: current.selections,
    ));
    ref
        .read(dictationPreferencesRepositoryProvider)
        .write(task.childId, task.subject, preferences)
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
    final mode = current.preferences.mode;
    if (mode == 'exam' || current.list.examActive) return;
    state = AsyncData((
      list: current.list,
      preferences: current.preferences,
      selections: Map<String, List<int>?>.unmodifiable({
        ...current.selections,
        mode: List<int>.unmodifiable(selection),
      }),
    ));
    ref
        .read(dictationPreferencesRepositoryProvider)
        .writeSelection(task, mode, selection)
        .ignore();
  }
}

List<int> selectedWords(DictationSetupState state) {
  final count = state.list.total;
  final saved = state.selections[state.preferences.mode];
  return saved == null
        ? List.generate(count, (i) => i)
        : saved.where((i) => i >= 0 && i < count).toSet().toList()
    ..sort();
}
