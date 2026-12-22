import 'dart:typed_data';

import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_audio.dart';
import 'package:ai_tutor/features/practice_sets/data/models/practice_set_models.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';
import '../../data/services/exercise_paper_pdf.dart';
import '../view_models/passage_draft.dart';
import '../view_models/task_view_models.dart';
import 'dictation_setup_view.dart';

class PassageEditor extends StatefulWidget {
  const PassageEditor({
    super.key,
    required this.draft,
    required this.saved,
    required this.commands,
    required this.busy,
    required this.change,
  });
  final HouseholdTask draft, saved;
  final TaskCommands commands;
  final bool busy;
  final ValueChanged<HouseholdTask> change;
  @override
  State<PassageEditor> createState() => _PassageEditorState();
}

class _PassageEditorState extends State<PassageEditor> {
  bool sheet = false;
  PassagePreview? lastPreview;
  Future<Uint8List>? lastClip;
  late final input = TextEditingController(text: markedScript(widget.draft));

  Future<Uint8List> _listen(PassagePreview preview) async {
    if (lastPreview == preview && lastClip != null) return lastClip!;
    lastPreview = preview;
    final clip = lastClip = widget.commands.previewPassageAudio(preview);
    try {
      return await clip;
    } catch (_) {
      if (lastClip == clip) lastClip = null;
      rethrow;
    }
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void _edit(String value) {
    final text = value.replaceAll('|', '');
    final script = widget.draft.script!;
    final available = vocabulary(text).toSet();
    final selected = script.targets.where(available.contains).toList();
    widget.change(
      widget.draft.copyWith(
        words: chunks(value),
        script: script.copyWith(
          text: text,
          targets: selected,
          start: script.start == 'phrase' && !hasPhraseBreaks(value)
              ? 'sentence'
              : selected.isEmpty && !chunkStages.contains(script.start)
              ? 'passage'
              : script.start,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final draft = widget.draft;
    final script = draft.script!;
    final manual = draft.englishPack != null;
    final targets = script.targets;
    final stages = [
      for (final stage in targets.isEmpty ? chunkStages : passageStages)
        if (stage != 'phrase' || hasPhraseBreaks(input.text)) stage,
    ];
    final start = stages.contains(script.start) ? script.start : 'sentence';
    final words = vocabulary(script.text);
    final patterns = passagePatterns(words);
    final families = passageFamilies(words);
    final grammar = {
      for (final rule in GrammarGroup.values)
        rule: words
            .where((word) => rule.forms.contains(word.toLowerCase()))
            .toList(),
    }..removeWhere((_, group) => group.isEmpty);
    final busy = widget.busy;
    void update(PassageScript script) =>
        widget.change(draft.copyWith(script: script));
    final picked = targets.toSet();
    Widget targetChip(String label, List<String> group) {
      final extra = group.where((word) => !picked.contains(word)).length;
      final selected = extra == 0;
      return FilterChip(
        label: Text(label),
        selected: selected,
        onSelected: busy || targets.length + extra > maxPassageTargets
            ? null
            : (choose) {
                final included = targets.toSet()..addAll(group);
                if (!choose) included.removeAll(group);
                final next = words.where(included.contains).toList();
                update(
                  script.copyWith(
                    targets: next,
                    start: next.isEmpty && !chunkStages.contains(script.start)
                        ? 'passage'
                        : script.start,
                  ),
                );
              },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text(c.enChunks, style: context.type.titleMedium),
        Text(c.enChunkHelp),
        TextFormField(
          controller: input,
          enabled: !busy,
          minLines: 4,
          maxLines: 12,
          onChanged: _edit,
          decoration: InputDecoration(labelText: c.enPassage, errorMaxLines: 4),
          validator: (value) =>
              draft.words.isEmpty ||
                  script.text.length > maxExerciseQuestions * 162 ||
                  RegExp(r'\S\|\S|\[\?\]').hasMatch(value!) ||
                  draft.words.any(
                    (word) => !RegExp(r'\p{L}', unicode: true).hasMatch(word),
                  )
              ? c.enCheckChunks
              : null,
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final (size, label) in [
              (2, c.enShort),
              (4, c.enMedium),
              (0, c.enSentences),
            ])
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () {
                        input.text = suggestChunks(script.text, size);
                        _edit(input.text);
                      },
                child: Text(label),
              ),
          ],
        ),
        ExpansionTile(
          key: const PageStorageKey('passage-chunks'),
          tilePadding: EdgeInsets.zero,
          title: Text('${c.exercisePreview} · ${draft.words.length}'),
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(c.enBlankSheet),
              value: sheet,
              onChanged: (value) => setState(() => sheet = value),
            ),
            if (sheet)
              for (final row in exercisePaperBlocks(
                draft,
                answerKey: false,
              ).skip(1))
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${row.first.number}.'),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        children: [
                          for (var i = 0; i < row.last.lines; i++)
                            const Divider(height: 32),
                        ],
                      ),
                    ),
                  ],
                )
            else ...[
              if (!manual) Text(c.enPreviewSpeech),
              for (final (i, chunk) in draft.words.indexed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${i + 1}. $chunk'),
                  subtitle:
                      !manual &&
                          chunk.runes.length <= 160 &&
                          !chunk.contains('[?]')
                      ? PracticeAudio(
                          key: ValueKey((i, chunk, draft.voice, script)),
                          voices: [
                            draft.voice == 'en'
                                ? PracticeVoice.en
                                : PracticeVoice.uk,
                          ],
                          rate: script.rate,
                          repetitions: script.repetitions,
                          load: (voice) {
                            final clip = AudioIssue(
                              position: i,
                              voice: voice.name,
                            );
                            if (widget.saved.words.elementAtOrNull(i) ==
                                    chunk &&
                                widget.saved.script?.punctuation ==
                                    script.punctuation &&
                                widget.saved.audioClips.contains(clip)) {
                              return widget.commands.previewDictationAudio(
                                widget.saved,
                                clip,
                              );
                            }
                            return _listen(
                              PassagePreview(
                                word: chunk,
                                voice: voice.name,
                                punctuation: script.punctuation,
                              ),
                            );
                          },
                        )
                      : null,
                ),
            ],
          ],
        ),
        if (!manual) ...[
          ExpansionTile(
            key: const PageStorageKey('passage-targets'),
            tilePadding: EdgeInsets.zero,
            title: Text('${c.exerciseSelectText} · ${targets.length}'),
            children: [
              Text(c.enPassageTargets),
              if (families.isNotEmpty || grammar.isNotEmpty) ...[
                Text(c.enReviewRules, style: context.type.titleSmall),
                Text(c.enRuleHelp),
                for (final family in families)
                  targetChip('${c.enFamily} · ${family.join(' / ')}', family),
                for (final entry in grammar.entries)
                  targetChip(
                    '${switch (entry.key) {
                      GrammarGroup.be => c.enBe,
                      GrammarGroup.have => c.enHave,
                      GrammarGroup.doVerb => c.enDo,
                      GrammarGroup.articles => c.enArticles,
                      GrammarGroup.modals => c.enModals,
                    }} · ${entry.value.join(' / ')}',
                    entry.value,
                  ),
                const Divider(),
              ],
              if (patterns.isNotEmpty) ...[
                Text(c.enPatternGroups, style: context.type.titleSmall),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final entry in patterns.entries)
                      targetChip(
                        entry.key == "'"
                            ? c.enContractions
                            : entry.key.startsWith('-')
                            ? '${c.enEndings} ${entry.key}'
                            : entry.key,
                        entry.value,
                      ),
                  ],
                ),
                const Divider(),
              ],
              Wrap(
                spacing: 6,
                children: [
                  for (final word in words) targetChip(word, [word]),
                ],
              ),
            ],
          ),
          DropdownButtonFormField<String>(
            key: ValueKey(start),
            decoration: InputDecoration(
              labelText: c.enStartStage,
              helperText: passageHelp(context, start),
              helperMaxLines: 12,
            ),
            isExpanded: true,
            initialValue: start,
            items: [
              for (final stage in stages)
                DropdownMenuItem(
                  value: stage,
                  child: Text(passageLabel(context, stage)),
                ),
            ],
            onChanged: busy
                ? null
                : (value) => update(script.copyWith(start: value!)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(c.enPunctuationVoice),
            subtitle: Text(script.punctuation ? c.enReadMarks : c.enNatural),
            value: script.punctuation,
            onChanged: busy
                ? null
                : (value) => update(script.copyWith(punctuation: value)),
          ),
          DictationAudioOptions(
            voices: const ['uk', 'en'],
            voice: draft.voice,
            rate: script.rate,
            onVoiceChanged: busy
                ? null
                : (value) => widget.change(draft.copyWith(voice: value)),
            onRateChanged: busy
                ? null
                : (value) => update(script.copyWith(rate: value)),
          ),
          DictationOptionsView(
            mode: 'exam',
            options: DictationModeOptions(
              repetitions: script.repetitions,
              secondsPerCharacter: script.secondsPerCharacter,
            ),
            onChanged: busy
                ? null
                : (value) => update(
                    script.copyWith(
                      repetitions: value.repetitions,
                      secondsPerCharacter: value.secondsPerCharacter,
                    ),
                  ),
          ),
        ],
      ],
    );
  }
}
