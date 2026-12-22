import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../data/models/task_models.dart';
import '../../data/repositories/dictation_preferences.dart';
import '../../data/repositories/task_repository.dart';
import 'dictation_setup_view_model.dart';
import 'task_view_models.dart';

part 'english_view_model.g.dart';

typedef RoundState = ({EnglishTurn turn, bool busy, Object? failure});

@riverpod
class EnglishRound extends _$EnglishRound {
  @override
  Future<RoundState> build(
    IdentitySession session,
    String child,
    String assignment, {
    EnglishAction? open,
  }) async => (
    turn: await session.request(
      ref.watch(taskRepositoryProvider.future),
      (repo) => repo.english(
        child,
        assignment,
        open ?? const EnglishAction(action: 'open'),
      ),
    ),
    busy: false,
    failure: null,
  );

  void remember(AssignedTask task, DictationPreferences preferences) {
    if (task.id != assignment ||
        task.childId != child ||
        session.actor?.childId != child) {
      return;
    }
    ref
        .read(dictationPreferencesRepositoryProvider)
        .write(task, preferences)
        .ignore();
    ref.invalidate(dictationSetupViewModelProvider(session, task));
  }

  Future<bool> send(
    String action, {
    String? response,
    List<String> checks = const [],
  }) async {
    final current = state.value?.turn;
    if (current == null || state.isLoading || state.value!.busy) return false;
    final command = EnglishAction(
      action: action,
      promptId: current.promptId,
      revision: current.revision,
      response: response,
      checks: checks,
    );
    state = AsyncData((turn: current, busy: true, failure: null));
    final result = await AsyncValue.guard(
      () => session.request(
        ref.read(taskRepositoryProvider.future),
        (repo) => repo.english(child, assignment, command),
      ),
    );
    if (!ref.mounted) return false;
    state = AsyncData((
      turn: result.value ?? current,
      busy: false,
      failure: result.error,
    ));
    if (result.value?.stage == 'done') {
      ref.invalidate(childTasksProvider(session, child));
    }
    return !result.hasError;
  }

  Future<EnglishTurn> review(EnglishTurn current, int position) =>
      session.request(
        ref.read(taskRepositoryProvider.future),
        (repo) => repo.english(
          child,
          assignment,
          EnglishAction(
            action: 'previous',
            promptId: current.promptId,
            revision: current.revision,
            reviewPosition: position,
          ),
        ),
      );

  Future<Uint8List> audio(
    String prompt, {
    String? voice,
    int? readings,
    double? rate,
  }) => session.request(
    ref.read(taskRepositoryProvider.future),
    (repo) => repo.englishAudio(
      child,
      assignment,
      prompt,
      voice: voice,
      readings: readings,
      rate: rate,
    ),
  );
}

@riverpod
class EnglishHistory extends _$EnglishHistory {
  @override
  Future<List<EnglishRecord>> build(IdentitySession session, String child) =>
      session.request(
        ref.watch(taskRepositoryProvider.future),
        (repo) => repo.englishHistory(child),
      );
  Future<List<ScannedRow>> scan(int count, String mime, Uint8List bytes) async {
    final scanned = await session.request(
      ref.read(taskRepositoryProvider.future),
      (repo) => repo.readPaper(
        DictationReferenceRequest(
          words: const [],
          paperRows: count,
          referencesAreNonPersonal: true,
          attachments: [DraftAttachment(mime: mime, data: base64Encode(bytes))],
        ),
      ),
    );
    final numbered = {for (final row in scanned) row.number: row};
    if (numbered.isEmpty ||
        numbered.length != scanned.length ||
        numbered.keys.any((n) => n < 1 || n > count)) {
      throw const IdentityFailure('DICTATION_READ_FAILED');
    }
    return [
      for (var i = 1; i <= count; i++)
        numbered[i] ?? ScannedRow(number: i, status: 'missing'),
    ];
  }

  Future<void> paper(
    List<PaperObservation> rows, {
    String? assignmentId,
    double? schoolPercent,
  }) async {
    await session.request(
      ref.read(taskRepositoryProvider.future),
      (repo) => repo.englishPaper(
        child,
        EnglishPaper(
          rows: rows,
          confirmed: true,
          assignmentId: assignmentId,
          schoolPercent: schoolPercent,
        ),
      ),
    );
    if (ref.mounted) ref.invalidateSelf();
  }

  Future<void> correct(String prompt, EnglishCorrection correction) async {
    await session.request(
      ref.read(taskRepositoryProvider.future),
      (repo) => repo.englishCorrect(child, prompt, correction),
    );
    if (ref.mounted) ref.invalidateSelf();
  }

  Future<void> assign(String prompt, bool different) async {
    await session.request(
      ref.read(taskRepositoryProvider.future),
      (repo) => repo.englishRetry(child, prompt, different),
    );
    if (!ref.mounted) return;
    ref.invalidate(householdTasksProvider(session));
    ref.invalidate(childTasksProvider(session, child));
  }
}
