import 'package:ai_tutor/features/practice_sets/data/models/practice_set_models.dart';

import '../../data/models/task_models.dart';

const maxPassageTargets = 4 * maxExerciseQuestions;
const passageStages = [
  'checkup',
  'choice',
  'letters',
  'word',
  'phrase',
  'cloze',
  'sentence',
  'passage',
];
const chunkStages = ['phrase', 'sentence', 'passage'];
final _sentenceEnd = RegExp(r'''[.!?]["'”’)]*$''');

// Match the server's sentence_chunks boundaries while the parent edits an unsaved script.
bool hasPhraseBreaks(String marked) {
  for (final line in marked.split(RegExp(r'[\r\n]'))) {
    final readings = line.split('|').where((s) => s.trim().isNotEmpty).toList();
    for (var i = 1; i < readings.length; i++) {
      final left = readings[i - 1].trimLeft();
      final right = readings[i].trimRight();
      if (!_sentenceEnd.hasMatch(left.trimRight()) &&
          left.length + right.length <= 160) {
        return true;
      }
    }
  }
  return false;
}

List<String> vocabulary(String text) {
  final distinct = <String, String>{};
  for (final match in RegExp(
    r"[\p{L}]+(?:['-][\p{L}]+)*",
    unicode: true,
  ).allMatches(text.replaceAll('’', "'"))) {
    final word = match[0]!;
    distinct.putIfAbsent(word.toLowerCase(), () => word);
  }
  return distinct.values.toList();
}

Map<String, List<String>> passagePatterns(List<String> words) {
  final groups = <String, List<String>>{};
  for (final word in words) {
    if (word[0] != word[0].toLowerCase()) continue;
    if (RegExp(r"(n't|'re|'ve|'ll|'d|'m)$").hasMatch(word)) {
      groups.putIfAbsent("'", () => []).add(word);
    }
    for (final ending in ['ed', 'ing', 'ies', 'est', 'er']) {
      if (word.length > ending.length + 2 && word.endsWith(ending)) {
        groups.putIfAbsent('-$ending', () => []).add(word);
      }
    }
    for (final pair in ['ai', 'ea', 'oa', 'ee', 'oo', 'igh', 'ay']) {
      if (word.contains(pair)) groups.putIfAbsent(pair, () => []).add(word);
    }
  }
  groups.removeWhere(
    (key, values) => values.length < 2 && !key.startsWith('-') && key != "'",
  );
  return groups;
}

// Only suggest groups of spellings actually present in the passage.
List<List<String>> passageFamilies(List<String> words) {
  final families = <String, List<String>>{};
  for (final word in words) {
    if (!RegExp(r'^[a-z]+$').hasMatch(word)) continue;
    final stem = switch (word) {
      'went' || 'gone' => 'go',
      'ran' => 'run',
      'made' => 'make',
      'took' || 'taken' => 'take',
      'wrote' || 'written' => 'write',
      _ =>
        word
            .replaceFirst(RegExp(r'(ied|ies)$'), 'y')
            .replaceFirst(RegExp(r'(?<=[sxz]|ch|sh)es$'), '')
            .replaceFirst(RegExp(r'(?<!s)s$'), '')
            .replaceFirst(RegExp(r'(ed|ing)$'), '')
            .replaceFirstMapped(RegExp(r'([bdgmnprt])\1$'), (m) => m[1]!),
    };
    final key = stem.replaceFirst(RegExp(r'(?<!e)e$'), '');
    if (key.length >= 2) families.putIfAbsent(key, () => []).add(word);
  }
  return families.values.where((group) => group.length > 1).toList();
}

enum GrammarGroup {
  be({'am', 'is', 'are', 'was', 'were', 'be', 'been', 'being'}),
  have({'has', 'have', 'had'}),
  doVerb({'do', 'does', 'did', "don't", "doesn't", "didn't"}),
  articles({'a', 'an', 'the'}),
  modals({'can', 'could', 'will', 'would', 'should', 'must', 'may', 'might'});

  const GrammarGroup(this.forms);
  final Set<String> forms;
}

List<String> chunks(String marked) => marked
    .split(RegExp(r'[|\r\n]'))
    .map((word) => word.trim())
    .where((word) => word.isNotEmpty)
    .toList();

String suggestChunks(String text, int size) {
  var previous = 0;
  var count = 0;
  var start = 0;
  final result = StringBuffer();
  final words = RegExp(r'\S+').allMatches(text).toList();
  for (final (i, word) in words.indexed) {
    count++;
    if (i + 1 == words.length) break;
    final next = words[i + 1];
    final gap = text.substring(word.end, next.start);
    if (gap.contains('\n') || gap.contains('\r')) {
      count = 0;
      start = next.start;
    } else if (_sentenceEnd.hasMatch(word[0]!) ||
        next.end - start > 160 ||
        (size > 0 &&
            count >= size &&
            !const {
              'a',
              'the',
              'an',
              'to',
              'of',
            }.contains(word[0]!.toLowerCase()))) {
      result.write(text.substring(previous, word.end));
      result.write('|');
      previous = word.end;
      start = next.start;
      count = 0;
    }
  }
  result.write(text.substring(previous));
  return result.toString();
}

String markedScript(HouseholdTask draft) {
  final text = draft.script!.text;
  var end = 0;
  final result = StringBuffer();
  for (final word in draft.words) {
    final index = text.indexOf(word, end);
    final gap = text.substring(end, index);
    if (end > 0 && !gap.contains('\n') && !gap.contains('\r')) {
      result.write('|');
    }
    result.write(gap);
    result.write(word);
    end = index + word.length;
  }
  return result.toString() + text.substring(end);
}

HouseholdTask passageDraft(String title, String text) {
  text = text.replaceAll('|', '[?]');
  final targets = vocabulary(text)
      .where((word) => word.length >= 4 && word[0] == word[0].toLowerCase())
      .take(maxPassageTargets)
      .toList();
  return HouseholdTask(
    title: title,
    subject: 'english',
    kind: 'dictation',
    voice: 'uk',
    script: PassageScript(
      text: text,
      targets: targets,
      start: targets.isEmpty ? 'passage' : 'checkup',
    ),
    words: chunks(suggestChunks(text, 0)),
  );
}
