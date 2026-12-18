import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/platform/local_speech.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/features/learning/data/services/audio_playback.dart';
import 'package:ai_tutor/features/materials/data/models/material_contract.dart';
import 'package:ai_tutor/features/tasks/data/repositories/stroke_repository.dart';
import 'package:ai_tutor/features/tutor/data/models/tutor_contract.dart';
import 'package:ai_tutor/features/tutor/data/repositories/tutor_repository.dart';

part 'character_lookup_view_model.g.dart';

@riverpod
LocalSpeech lookupSpeech(Ref ref) => const LocalSpeech();

@riverpod
class CharacterLookupViewModel extends _$CharacterLookupViewModel {
  final _audio = AudioPlayback();
  DateTime _lastInput = DateTime.now();
  bool _shared = false;

  @override
  AsyncValue<HomeworkState> build(IdentitySession session, String child) {
    _shared = false;
    interact();
    final repository = ref.watch(tutorRepositoryProvider.future);
    Timer? timer;
    HomeworkState? owned;
    bool checking = false;

    Future<void> finish(HomeworkState focus) async {
      if (session.actor?.childId != child) return;
      try {
        await session.request(
          repository,
          (r) => r.homeworkCommand(child, focus, 'finish'),
        );
      } on IdentityFailure {
        // A lost connection or revoked device leaves only the short server lease.
      }
    }

    Future<void> update({HomeworkState? previous}) async {
      if (checking || !ref.mounted) return;
      checking = true;
      final result = await AsyncValue.guard(
        () => previous == null ? _open() : _refresh(previous),
      );
      checking = false;
      if (!_shared && result.hasValue) owned = result.value;
      if (!ref.mounted) {
        if (owned case final focus? when focus.active) await finish(focus);
        return;
      }
      state = result;
      timer?.cancel();
      if (result.value case final focus? when focus.active) {
        timer = Timer(
          const Duration(seconds: 3),
          () => update(previous: focus),
        );
      } else {
        _audio.stop();
      }
    }

    ref.onDispose(() {
      timer?.cancel();
      _audio.stop();
      if (owned case final focus? when !checking && focus.active) {
        unawaited(finish(focus));
      }
    });
    unawaited(Future<void>.microtask(update));
    return const AsyncLoading();
  }

  Future<T> _request<T>(Future<T> Function(TutorRepository) work) =>
      session.request(ref.read(tutorRepositoryProvider.future), work);

  Future<HomeworkState> _open() async {
    if (session.actor?.childId != child || session.workspaceIsParent != false) {
      throw const IdentityFailure('AUTH_REQUIRED');
    }
    final active = await _request((r) => r.activeTutorLesson(child));
    if (!ref.mounted) throw const IdentityFailure('AUTH_REQUIRED');
    if (active != null &&
        active.mode == 'homework' &&
        active.focus.active &&
        active.status == 'ready' &&
        active.controls.contains('ask')) {
      if (active.subject == 'chinese') {
        _shared = true;
        return active.focus;
      }
      // Only one subject can hold the child's active lease.
      await _request((r) => r.homeworkCommand(child, active.focus, 'pause'));
      if (!ref.mounted) throw const IdentityFailure('AUTH_REQUIRED');
    }
    return (await _request((r) => r.startCharacterLookup(child))).focus;
  }

  void interact() => _lastInput = DateTime.now();

  Future<HomeworkState> _check(HomeworkState focus) async {
    final lesson = await _request((r) => r.tutorLesson(child, focus.id!));
    if (_shared && !lesson.controls.contains('ask') && lesson.focus.active) {
      throw const IdentityFailure('HOMEWORK_SESSION_REQUIRED');
    }
    return lesson.focus;
  }

  Future<HomeworkState> _refresh(HomeworkState previous) async {
    final current = await _check(previous);
    if (!ref.mounted ||
        !current.active ||
        DateTime.parse(current.leaseUntil!)
                .difference(DateTime.now())
                .inSeconds >
            12) {
      return current;
    }
    final idle = DateTime.now().difference(_lastInput).inSeconds >= 60;
    return _request(
      (r) => r.homeworkCommand(child, current, idle ? 'pause' : 'heartbeat'),
    );
  }

  bool _live(HomeworkState? focus) =>
      focus != null &&
      focus.active &&
      DateTime.parse(focus.leaseUntil!).isAfter(DateTime.now());

  HomeworkState _access() {
    interact();
    final focus = state.value;
    if (!_live(focus)) throw const IdentityFailure('HOMEWORK_SESSION_REQUIRED');
    return focus!;
  }

  Future<TutorVoiceWindow> reserveLookupVoice() {
    final focus = _access();
    return _request((r) => r.reserveVoice(child, focus.id!));
  }

  Future<List<CharacterMatch>> findCharacters(
    String query,
    String language,
  ) async {
    final focus = _access();
    final matches = await ref
        .read(strokeRepositoryProvider)
        .find(query, language);
    if (!ref.mounted || !_live(await _check(focus))) {
      throw const IdentityFailure('HOMEWORK_SESSION_REQUIRED');
    }
    return matches;
  }

  Future<bool> pronounce(
    String character,
    String language,
    String reading,
  ) async {
    interact();
    try {
      final clips = await ref.read(pronunciationClipsProvider(language).future);
      if (!ref.mounted || !_live(state.value)) return false;
      final clip = clips.findFile('$reading.mp3');
      if (clip == null) return false;
      await _audio.play(clip.content, mediaType: 'audio/mpeg');
      return true;
    } on Object {
      return false;
    }
  }
}
