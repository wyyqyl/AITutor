import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/features/learning/data/services/audio_playback.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../data/models/task_models.dart';
import '../../data/repositories/dictation_preferences.dart';
import '../../data/repositories/task_repository.dart';
import 'dictation_setup_view_model.dart';

part 'dictation_review_view_model.g.dart';

typedef ReviewWord = ({String sentence, int start, String text});

final _tokens = RegExp(
  r"[\u3400-\u9fff]|[\p{Script=Latin}\p{M}\p{N}]+(?:['’＇-][\p{Script=Latin}\p{M}\p{N}]+)*",
  unicode: true,
);

Iterable<ReviewWord> sentenceWords(String sentence) => _tokens
    .allMatches(sentence)
    .map((match) => (sentence: sentence, start: match.start, text: match[0]!));

List<ReviewWord> reviewWords(
  Iterable<ReviewWord> selected, {
  required bool join,
}) {
  final words = <ReviewWord>[];
  for (final word in selected) {
    final last = words.lastOrNull;
    if (join &&
        last != null &&
        last.sentence == word.sentence &&
        last.start + last.text.length == word.start) {
      words.last = (
        sentence: last.sentence,
        start: last.start,
        text: last.text + word.text,
      );
    } else {
      words.add(word);
    }
  }
  final seen = <String>{};
  return words.where((word) => seen.add(word.text)).toList();
}

String reviewClue(ReviewWord word) {
  final target = word.text.toLowerCase();
  final blank = word.sentence.replaceAllMapped(
    _tokens,
    (match) => match[0]!.toLowerCase() == target ? '____' : match[0]!,
  );
  final clue = blank == word.sentence
      ? word.sentence.replaceAll(word.text, '____')
      : blank;
  if (_tokens.hasMatch(clue)) return clue;
  final length = word.text.runes.length;
  if (length == 1) return '•';
  return '${String.fromCharCode(word.text.runes.first)} ${'• ' * (length - 1)}'
      .trimRight();
}

typedef ReviewSource = ({
  List<String> sentences,
  Set<ReviewWord> picked,
  bool join,
});

@riverpod
class DictationReviewViewModel extends _$DictationReviewViewModel {
  final _audio = AudioPlayback();
  int _generation = 0;

  @override
  Future<ReviewSource> build(IdentitySession session, AssignedTask task) async {
    final preferences = ref.watch(dictationPreferencesRepositoryProvider);
    void reset() => ref.invalidateSelf();

    session.addListener(reset);
    ref.onDispose(() {
      session.removeListener(reset);
      _generation++;
      _audio.stop();
    });
    final words = await _source(ref.watch(taskRepositoryProvider.future));
    final saved = await preferences.readReview(task);
    return (
      sentences: words,
      join: saved.join,
      picked: Set<ReviewWord>.unmodifiable({
        for (final (position, sentence) in words.indexed)
          for (final word in sentenceWords(sentence))
            if (saved.offsets.contains('$position.${word.start}')) word,
      }),
    );
  }

  Future<List<String>> _source(Future<TaskRepository> repository) async {
    if (session.actor?.childId != task.childId ||
        session.workspaceIsParent != false) {
      throw const IdentityFailure('AUTH_REQUIRED');
    }
    final list = await session.request(
      repository,
      (repo) => repo.dictationSetup(task.childId, task.id),
    );
    if (list.examActive) {
      if (ref.mounted) {
        ref.invalidate(dictationSetupViewModelProvider(session, task));
      }
      throw const IdentityFailure('EXAM_IN_PROGRESS');
    }
    return list.words;
  }

  // An exam may have started on a second device since the picker opened.
  Future<bool> checkAccess() async {
    final result = await AsyncValue.guard(() async {
      final before = state.requireValue;
      final words = await _source(ref.read(taskRepositoryProvider.future));
      if (!listEquals(words, before.sentences)) {
        throw const IdentityFailure('VERSION_CONFLICT');
      }
      return before;
    });
    if (!ref.mounted) return false;
    if (result.hasError) {
      stop();
      state = result;
      return false;
    }
    return true;
  }

  Future<void> save(Set<ReviewWord> picks, bool join) {
    final sentences = state.requireValue.sentences;
    return ref.read(dictationPreferencesRepositoryProvider).writeReview(task, (
      join: join,
      offsets: {
        for (final word in picks)
          '${sentences.indexOf(word.sentence)}.${word.start}',
      },
    ));
  }

  void stop() {
    _generation++;
    _audio.stop();
  }

  Future<bool> listen(ReviewWord word, String? voice) async {
    final position = state.value?.sentences.indexOf(word.sentence) ?? -1;
    if (position < 0 || !word.sentence.startsWith(word.text, word.start)) {
      return false;
    }
    final generation = ++_generation;
    try {
      if (voice == null || !task.voices.contains(voice)) return false;
      final body = ReviewAudio(
        position: position,
        start: word.sentence.substring(0, word.start).runes.length,
        length: word.text.runes.length,
        voice: voice,
      );
      final clip = await session.request(
        ref.read(taskRepositoryProvider.future),
        (repo) => repo.reviewAudio(task.childId, task.id, body),
      );
      if (!ref.mounted || generation != _generation) return false;
      await _audio.play(clip);
      return true;
    } on Object catch (error) {
      if (ref.mounted &&
          error is IdentityFailure &&
          error.code == 'EXAM_IN_PROGRESS') {
        ref.invalidate(dictationSetupViewModelProvider(session, task));
        ref.invalidateSelf();
      }
      return false;
    }
  }
}
