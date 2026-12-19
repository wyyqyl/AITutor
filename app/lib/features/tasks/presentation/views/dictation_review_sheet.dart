import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';
import '../view_models/dictation_review_view_model.dart';

Future<void> showDictationReview(
  BuildContext context,
  IdentitySession session,
  AssignedTask task,
  String? voice, {
  String? sentence,
}) => showWorkspaceDialog<void>(
  context: context,
  expanded: true,
  maxWidth: 720,
  builder: (context) => Consumer(
    builder: (context, ref, _) {
      final provider = dictationReviewViewModelProvider(session, task);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: ref
            .watch(provider)
            .when(
              skipLoadingOnRefresh: false,
              loading: () =>
                  const SingleChildScrollView(child: LoadingSkeleton.rows()),
              error: (error, _) => SingleChildScrollView(
                child: Column(
                  children: [
                    CloseSheetTitle(context.copy.dictationWordReview),
                    IdentityLoadError(
                      error: error,
                      retry: () => ref.invalidate(provider),
                    ),
                  ],
                ),
              ),
              data: (source) => _WordReview(
                source: source,
                model: ref.read(provider.notifier),
                sentences: sentence == null
                    ? source.sentences
                    : source.sentences
                          .where((value) => value == sentence)
                          .toList(),
                chinese: task.subject == 'chinese',
                voice: voice,
              ),
            ),
      );
    },
  ),
);

class _WordReview extends StatefulWidget {
  const _WordReview({
    required this.model,
    required this.source,
    required this.sentences,
    required this.chinese,
    required this.voice,
  });

  final DictationReviewViewModel model;
  final ReviewSource source;
  final List<String> sentences;
  final bool chinese;
  final String? voice;

  @override
  State<_WordReview> createState() => _WordReviewState();
}

class _WordReviewState extends State<_WordReview> {
  late final _lines = [
    for (final line in widget.sentences) sentenceWords(line).toList(),
  ];
  late final _cards = _pickerCards();
  late final _picked = widget.source.picked.toSet();
  late bool _join = widget.source.join;
  bool _saveFailed = false;
  List<ReviewWord> _round = const [];
  final _ratings = <int, bool>{};
  int _index = 0;
  bool _checking = false;
  bool _revealed = false;
  bool _hint = false;
  bool? _hasAudio;
  int _playId = 0;

  List<({String? sentence, List<ReviewWord> words})> _pickerCards() {
    final cards = <({String? sentence, List<ReviewWord> words})>[];
    final singles = <ReviewWord>[];
    for (final words in _lines) {
      if (words.length == 1) {
        if (singles.isEmpty) cards.add((sentence: null, words: singles));
        singles.add(words.single);
      } else if (words.isNotEmpty) {
        cards.add((sentence: words.first.sentence, words: words));
      }
    }
    return cards;
  }

  Future<void> _edit(VoidCallback update) async {
    setState(update);
    try {
      await widget.model.save(_picked, _join);
      if (mounted && _saveFailed) setState(() => _saveFailed = false);
    } on Object {
      if (mounted) setState(() => _saveFailed = true);
    }
  }

  Future<void> _listen() async {
    final id = ++_playId;
    final word = _round[_index];
    final played = await widget.model.listen(word, widget.voice);
    if (!mounted || id != _playId || _index >= _round.length) return;
    setState(() => _hasAudio = played);
  }

  Future<void> _start(List<ReviewWord> words) async {
    if (_checking || words.isEmpty) return;
    setState(() => _checking = true);
    final allowed = await widget.model.checkAccess();
    if (!mounted || !allowed) return;
    _checking = false;
    _round = List.unmodifiable(words);
    _ratings.clear();
    _showCard(0);
  }

  void _showCard(int index) {
    widget.model.stop();
    setState(() {
      _index = index;
      _revealed = false;
      _hint = false;
      _hasAudio = null;
    });
    if (_index < _round.length) _listen();
  }

  void _next(bool again) {
    _ratings[_index] = again;
    if (_ratings.length == _round.length) {
      _showCard(_round.length);
      return;
    }
    var next = (_index + 1) % _round.length;
    while (_ratings.containsKey(next)) {
      next = (next + 1) % _round.length;
    }
    _showCard(next);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final picking = _round.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        DefaultTextStyle.merge(
          style: context.type.titleLarge,
          child: CloseSheetTitle(
            picking ? c.dictationPickWords : c.dictationWordReview,
          ),
        ),
        if (picking)
          ..._picker(context)
        else
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: [
                  if (_index < _round.length)
                    ..._card(context, _round[_index])
                  else
                    ..._summary(context),
                ],
              ),
            ),
          ),
      ],
    );
  }

  List<Widget> _picker(BuildContext context) {
    final c = context.copy;
    final chosen = reviewWords(
      _lines.expand((line) => line).where(_picked.contains),
      join: _join,
    );
    final style = widget.chinese
        ? chineseDictationStyle(context.type.titleLarge)
        : context.type.titleMedium;
    return [
      Expanded(
        child: ListView.builder(
          key: const PageStorageKey('review-picker'),
          itemCount: _cards.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _cards.isEmpty ? c.empty : c.dictationPickHint,
                    style: context.type.bodyLarge,
                  ),
                  if (widget.chinese && _lines.any((words) => words.length > 1))
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(c.dictationJoinCharacters),
                      value: _join,
                      onChanged: _checking
                          ? null
                          : (value) => _edit(() => _join = value),
                    ),
                ],
              );
            }
            final card = _cards[index - 1];
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    if (card.sentence case final sentence?)
                      Text(sentence, style: style),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final word in card.words)
                          FilterChip(
                            label: Text(word.text, style: style),
                            selected: _picked.contains(word),
                            onSelected: _checking
                                ? null
                                : (value) => _edit(() {
                                    if (value) {
                                      _picked.add(word);
                                    } else {
                                      _picked.remove(word);
                                    }
                                  }),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
      Row(
        spacing: 12,
        children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.dictationPickedCount(chosen.length),
                    style: context.type.titleMedium,
                  ),
                  if (chosen.isNotEmpty)
                    Text(
                      chosen.map((word) => word.text).join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style,
                    ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: c.dictationClearWords,
            icon: const Icon(Icons.deselect),
            onPressed: _checking || chosen.isEmpty
                ? null
                : () => _edit(
                    () => _picked.removeAll(_lines.expand((line) => line)),
                  ),
          ),
        ],
      ),
      if (_saveFailed)
        Text(
          c.dictationPicksFailed,
          style: TextStyle(color: context.color.error),
        ),
      FilledButton.icon(
        icon: _checking ? const ActionSpinner() : const Icon(Icons.play_arrow),
        label: Text(c.dictationReviewSelected, textAlign: TextAlign.center),
        onPressed: _checking || chosen.isEmpty ? null : () => _start(chosen),
      ),
    ];
  }

  List<Widget> _card(BuildContext context, ReviewWord word) {
    final c = context.copy;
    final style = context.type.displaySmall;
    final blank = reviewClue(word);
    return [
      Row(
        children: [
          if (_round.length > 1)
            IconButton.filledTonal(
              tooltip: c.dictationPrevious,
              onPressed: _index == 0 ? null : () => _showCard(_index - 1),
              icon: const Icon(Icons.chevron_left),
            ),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                c.dictationWordProgress(_index + 1, _round.length),
                textAlign: TextAlign.center,
                style: context.type.titleMedium,
              ),
            ),
          ),
          if (_round.length > 1)
            IconButton.filledTonal(
              tooltip: c.dictationNext,
              onPressed: _index == _round.length - 1
                  ? null
                  : () => _showCard(_index + 1),
              icon: const Icon(Icons.chevron_right),
            ),
        ],
      ),
      LinearProgressIndicator(
        value: (_index + 1) / _round.length,
        minHeight: 6,
        borderRadius: BorderRadius.circular(6),
      ),
      Panel(
        tinted: true,
        child: Column(
          spacing: 16,
          children: [
            if (_hasAudio == true)
              FilledButton.icon(
                onPressed: _listen,
                icon: const Icon(Icons.volume_up_outlined),
                label: Text(c.practicePlayAudio),
              ),

            if (_revealed)
              Semantics(
                liveRegion: true,
                child: Text(
                  word.text,
                  textAlign: TextAlign.center,
                  style: widget.chinese ? chineseDictationStyle(style) : style,
                ),
              )
            else ...[
              if (_hasAudio == null)
                const ActionSpinner()
              else
                Text(
                  _hasAudio! ? c.dictationWrite : c.dictationUseClue,
                  style: context.type.titleMedium,
                  textAlign: TextAlign.center,
                ),
              if (_hint || _hasAudio == false)
                Text(
                  blank,
                  textAlign: TextAlign.center,
                  style: widget.chinese
                      ? chineseDictationStyle(context.type.headlineSmall)
                      : context.type.titleLarge,
                )
              else
                TextButton.icon(
                  onPressed: () => setState(() => _hint = true),
                  icon: const Icon(Icons.lightbulb_outline),
                  label: Text(c.hint),
                ),
            ],
          ],
        ),
      ),
      if (_revealed)
        TextButton.icon(
          onPressed: () => setState(() => _revealed = false),
          icon: const Icon(Icons.visibility_off_outlined),
          label: Text(c.practiceHideAnswer),
        ),
      if (_revealed)
        OverflowBar(
          alignment: MainAxisAlignment.center,
          spacing: 12,
          overflowSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: () => _next(true),
              icon: const Icon(Icons.replay),
              label: Text(c.dictationTryLater),
            ),
            FilledButton.icon(
              onPressed: () => _next(false),
              icon: const Icon(Icons.check),
              label: Text(c.dictationGotIt),
            ),
          ],
        )
      else
        FilledButton.tonalIcon(
          onPressed: () => setState(() => _revealed = true),
          icon: const Icon(Icons.visibility_outlined),
          label: Text(c.practiceShowAnswer),
        ),
    ];
  }

  List<Widget> _summary(BuildContext context) {
    final c = context.copy;
    final again = [
      for (final (index, word) in _round.indexed)
        if (_ratings[index] == true) word,
    ];
    return [
      Panel(
        child: Column(
          spacing: 12,
          children: [
            const IconTile(Icons.task_alt, size: 56),
            Text(
              again.isEmpty ? c.dictationReviewedAll : c.dictationTryAgain,
              style: context.type.headlineSmall,
              textAlign: TextAlign.center,
            ),
            if (again.isNotEmpty) Text(c.dictationRetryCount(again.length)),
          ],
        ),
      ),
      FilledButton.icon(
        icon: const Icon(Icons.replay),
        label: Text(again.isEmpty ? c.practiceAgain : c.dictationRetryWords),
        onPressed: _checking
            ? null
            : () => _start(again.isEmpty ? _round : again),
      ),
      OutlinedButton(
        onPressed: () => Navigator.pop(context),
        child: Text(c.exerciseDone),
      ),
    ];
  }
}
