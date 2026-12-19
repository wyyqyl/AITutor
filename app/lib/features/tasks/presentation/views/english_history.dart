import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:ai_tutor/features/settings/presentation/views/parent_child_panel.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';
import '../view_models/english_view_model.dart';

Future<RevisionSeed?> showEnglishHistory(
  BuildContext context,
  IdentitySession session,
  String child,
) => showWorkspaceDialog<RevisionSeed>(
  context: context,
  expanded: true,
  builder: (_) => _History(session: session, child: child),
);

String _label(BuildContext context, String value) {
  final c = context.copy;
  return switch (value) {
    'observed' => c.enObserved,
    'blank' => c.enBlank,
    'unclear' => c.enUnclear,
    'unattempted' => c.enUnattempted,
    'read' => c.enRead,
    'pending' => c.enPending,
    'correct' => c.correct,
    'unknown' => c.enUnknown,
    'miss' => c.practiceNotQuite,
    'app' => c.enApp,
    'paper' => c.enExternal,
    'parent' => c.enParent,
    'spelling' => c.enSpelling,
    'reading' => c.enReading,
    'recognition' => c.enRecognition,
    'sentence' || 'write' => c.enSentences,
    'order' => c.enOrder,
    'choice' || 'fill' => c.enRecognition,
    'cloze' => c.enClueLabel,
    'word' => c.enWord,
    'hint' => c.hint,
    'replay' => c.practicePlayAudio,
    'no_audio' => c.enNoAudio,
    'seen' => c.enSeen,
    'revision' => c.enRevised,
    'capitals' => c.enCaps,
    'punctuation' => c.enPunctuation,
    'grammar.has_have' => c.enHas,
    'grammar.be_agreement' => c.enBe,
    'grammar.past_be' => c.enPast,
    'grammar.mass_noun' => c.enMass,
    'grammar.present_s' => c.enPresent,
    'grammar.did_base' => c.enDid,
    'grammar.where_past' => c.enWhere,
    'grammar.negative' => c.enNegatives,
    'grammar.complete_clause' => c.enClause,
    'limited' => c.enNotEnough,
    'unstable' => c.enUnstable,
    'mastered' => c.enMastered,
    'learning' => c.enLearning,
    'check_again' => c.enCheckAgain,
    _ => value.startsWith('spell.') ? value.substring(6) : value,
  };
}

class _History extends HookConsumerWidget {
  const _History({required this.session, required this.child});
  final IdentitySession session;
  final String child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = useState(true);
    final spelling = tab.value;
    final provider = englishHistoryProvider(session, child);
    final c = context.copy;
    final records = ref.watch(provider);
    final groups = <String, List<EnglishRecord>>{};
    for (final r in records.value ?? const <EnglishRecord>[]) {
      if (spelling == (r.modality == 'spelling' || r.modality == 'reading')) {
        (groups[r.targetId] ??= []).add(r);
      }
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CloseSheetTitle(c.enHistory),
          Wrap(
            spacing: 8,
            children: [
              for (final (value, label) in [
                (true, c.enSpelling),
                (false, c.enSentences),
              ])
                ChoiceChip(
                  selected: spelling == value,
                  label: Text(label),
                  onSelected: (_) => tab.value = value,
                ),
            ],
          ),
          Wrap(
            spacing: 12,
            alignment: WrapAlignment.spaceBetween,
            children: [
              LearnerLabel(session: session, child: child),
              Text(c.enResultHistory),
            ],
          ),
          if (spelling)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                icon: const Icon(Icons.post_add),
                label: Text(c.enPaper),
                onPressed: () => showWorkspaceDialog<void>(
                  context: context,
                  expanded: true,
                  dismissible: false,
                  builder: (_) => _Paper(session: session, child: child),
                ),
              ),
            ),
          if (records.isLoading)
            const LinearProgressIndicator()
          else if (records.hasError)
            IdentityLoadError(
              error: records.error!,
              retry: () => ref.invalidate(provider),
            )
          else if (groups.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(c.enNoHistory),
            )
          else
            Expanded(
              child: ListView(
                children: [
                  for (final group in groups.values)
                    ExpansionTile(
                      key: PageStorageKey(group.first.targetId),
                      tilePadding: EdgeInsets.zero,
                      title: Text(group.first.target),
                      subtitle: Text(
                        [
                          group.first.day,
                          _label(context, group.first.modality),
                          _label(context, group.first.status),
                        ].join(' · '),
                      ),
                      children: [
                        for (final (index, r) in group.indexed)
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 6,
                            children: [
                              Text(
                                {
                                  r.day,
                                  _label(context, r.source),
                                  _label(context, r.modality),
                                  _label(context, r.context),
                                }.join(' · '),
                                style: context.type.titleSmall,
                              ),
                              Text(
                                {
                                  _label(context, r.status),
                                  r.independent ? c.enIndependent : c.enSupport,
                                  if (r.held) c.enHeld,
                                  if (r.plays > 0) '${c.enPlays} ${r.plays}',
                                  ...r.support.map((v) => _label(context, v)),
                                }.join(' · '),
                              ),
                              for (final (label, value, grade) in [
                                (c.enOriginal, r.original, r.judgement),
                                (c.enObserved, r.observed, null),
                                (c.enEdited, r.checked, r.selfCheck),
                                (c.enRevised, r.revised, r.revisionGrade),
                              ])
                                if (value != null)
                                  Text(
                                    [
                                      label,
                                      value,
                                      if (grade != null &&
                                          label != c.enOriginal)
                                        _label(
                                          context,
                                          grade['status'] as String,
                                        ),
                                      if (grade?['capitals'] == false) c.enCaps,
                                      if (grade?['punctuation'] == false)
                                        c.enPunctuation,
                                    ].join(' · '),
                                  ),
                              if (r.corrected)
                                Text([c.enCorrected, ?r.reason].join(' · ')),
                              if (r.checks.isNotEmpty)
                                Text(
                                  r.checks
                                      .map((v) => _label(context, v))
                                      .join(' · '),
                                ),
                              if (!group
                                  .take(index)
                                  .any(
                                    (prior) => prior.modality == r.modality,
                                  )) ...[
                                for (final (label, counts) in [
                                  (c.enIndependent, r.word),
                                  (
                                    _label(context, r.skill ?? c.enSkill),
                                    r.pattern,
                                  ),
                                ])
                                  if (counts != null)
                                    Text(
                                      [
                                        label,
                                        counts.state == 'unknown'
                                            ? c.enNoMarks
                                            : _label(context, counts.state),
                                        if (counts.attempts > 0)
                                          '${counts.correct}/${counts.attempts}',
                                        '${c.enDays} ${counts.days}',
                                        '${c.enItems} ${counts.items}',
                                        if (counts.practice > 0)
                                          '${c.enSupport} ${counts.practice}',
                                        if (counts.delayed > 0)
                                          '${c.enDelayed} ${counts.delayed}',
                                      ].join(' · '),
                                    ),
                              ],
                              Wrap(
                                spacing: 8,
                                children: [
                                  TextButton(
                                    onPressed: () => showWorkspaceDialog<void>(
                                      context: context,
                                      dismissible: false,
                                      builder: (_) => _Correction(
                                        session: session,
                                        child: child,
                                        record: r,
                                      ),
                                    ),
                                    child: Text(c.enCorrect),
                                  ),
                                  if (r.modality != 'reading')
                                    TextButton(
                                      onPressed: () => _retry(context, ref, r),
                                      child: Text(
                                        spelling
                                            ? c.enReviewWord
                                            : c.enRetryAssign,
                                      ),
                                    ),
                                  if (!spelling && index == 0)
                                    TextButton.icon(
                                      icon: const Icon(
                                        Icons.auto_awesome_outlined,
                                      ),
                                      onPressed: () {
                                        final RevisionSeed seed = (
                                          subject: 'english',
                                          prompt: c.progressPracticeQuestion(
                                            r.target,
                                          ),
                                          difficulty: 'mixed',
                                          original: null,
                                          format: 'sentence_practice',
                                        );
                                        Navigator.pop(context, seed);
                                      },
                                      label: Text(c.progressCreateRevision),
                                    ),
                                  if (spelling &&
                                      r.modality != 'reading' &&
                                      r.suggestion != null)
                                    TextButton(
                                      onPressed: () => _retry(
                                        context,
                                        ref,
                                        r,
                                        different: true,
                                      ),
                                      child: Text(
                                        '${c.enOther} · ${r.suggestion}',
                                      ),
                                    ),
                                ],
                              ),
                              const Divider(),
                            ],
                          ),
                      ],
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _retry(
    BuildContext context,
    WidgetRef ref,
    EnglishRecord r, {
    bool different = false,
  }) async {
    final c = context.copy;
    final word = different ? r.suggestion! : r.target;
    final spelling = r.modality == 'spelling' || r.modality == 'reading';
    final title = spelling ? c.enReviewWord : c.enPack;
    final yes = await showConfirmationDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            LearnerLabel(session: session, child: child),
            Text(word),
            if (spelling) Text(c.enManualHelp),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(c.taskAssign),
          ),
        ],
      ),
    );
    if (yes != true || !context.mounted) return;
    try {
      await ref
          .read(englishHistoryProvider(session, child).notifier)
          .assign(r.promptId, different);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(c.assignedNotice)));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(identityMessage(context, error))),
        );
      }
    }
  }
}

class _Correction extends ConsumerStatefulWidget {
  const _Correction({
    required this.session,
    required this.child,
    required this.record,
  });
  final IdentitySession session;
  final String child;
  final EnglishRecord record;
  @override
  ConsumerState<_Correction> createState() => _CorrectionState();
}

class _CorrectionState extends ConsumerState<_Correction> {
  late String status = widget.record.source == 'paper'
      ? 'transcribed'
      : 'correct';
  String reason = '', response = '';
  bool busy = false;
  Object? error;
  @override
  Widget build(BuildContext context) {
    final r = widget.record;
    final c = context.copy;
    return SheetPanel(
      title: CloseSheetTitle(c.enCorrect, enabled: !busy),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        mainAxisSize: MainAxisSize.min,
        children: [
          LearnerLabel(session: widget.session, child: widget.child),
          Text([r.target, ?r.original, ?r.observed].join(' · ')),
          Wrap(
            spacing: 6,
            children: [
              for (final value in [
                if (r.source == 'paper') 'transcribed',
                'correct',
                'miss',
                'pending',
              ])
                ChoiceChip(
                  label: Text(
                    value == 'transcribed'
                        ? c.enConfirmText
                        : _label(context, value),
                  ),
                  selected: value == status,
                  onSelected: busy
                      ? null
                      : (_) => setState(() => status = value),
                ),
            ],
          ),
          if (status == 'transcribed')
            TextField(
              enabled: !busy,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(labelText: c.enObserved),
              onChanged: (v) => setState(() => response = v),
            ),
          TextField(
            enabled: !busy,
            decoration: InputDecoration(labelText: c.enReason),
            onChanged: (v) => setState(() => reason = v),
          ),
          if (error != null)
            Text(
              identityMessage(context, error!),
              style: TextStyle(color: context.color.error),
            ),
        ],
      ),
      actions: [
        FilledButton(
          onPressed:
              busy ||
                  reason.trim().isEmpty ||
                  status == 'transcribed' && response.trim().isEmpty
              ? null
              : () async {
                  setState(() => busy = true);
                  try {
                    await ref
                        .read(
                          englishHistoryProvider(
                            widget.session,
                            widget.child,
                          ).notifier,
                        )
                        .correct(
                          r.promptId,
                          EnglishCorrection(
                            revision: r.revision,
                            reason: reason,
                            status: status,
                            response: status == 'transcribed' ? response : null,
                          ),
                        );
                    if (context.mounted) Navigator.pop(context);
                  } catch (e) {
                    if (mounted) {
                      setState(() {
                        busy = false;
                        error = e;
                      });
                    }
                  }
                },
          child: Text(c.planSave),
        ),
      ],
    );
  }
}

class _Paper extends ConsumerStatefulWidget {
  const _Paper({required this.session, required this.child});
  final IdentitySession session;
  final String child;
  @override
  ConsumerState<_Paper> createState() => _PaperState();
}

class _PaperState extends ConsumerState<_Paper> {
  static const empty = PaperObservation(target: '', status: 'observed');
  final rows = [empty];
  bool preview = false, busy = false;
  int version = 0;
  Object? error;

  void move(int from, int to) {
    setState(() {
      final a = rows[from], b = rows[to];
      rows[from] = b.copyWith(target: a.target);
      rows[to] = a.copyWith(target: b.target);
      version++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final valid = rows.every(
      (r) =>
          r.target.trim().isNotEmpty &&
          (r.status != 'observed' || (r.response ?? '').trim().isNotEmpty),
    );
    return Padding(
      padding: const EdgeInsets.all(16),
      child: ListView(
        children: [
          CloseSheetTitle(c.enPaper, enabled: !busy),
          LearnerLabel(session: widget.session, child: widget.child),
          Text(
            preview ? c.enPreview : c.enPaperHelp,
            style: context.type.titleMedium,
          ),
          for (final (i, r) in rows.indexed)
            if (preview)
              ListTile(
                title: Text('${i + 1}. ${r.target}'),
                subtitle: Text(
                  r.response ??
                      (r.status == 'miss'
                          ? c.enReadMiss
                          : _label(context, r.status)),
                ),
              )
            else
              Padding(
                key: ValueKey((i, version)),
                padding: const EdgeInsets.only(top: 12),
                child: Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: [
                      TextFormField(
                        initialValue: r.target,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: InputDecoration(
                          labelText: '${i + 1}. ${c.enTarget}',
                        ),
                        onChanged: (v) => setState(
                          () => rows[i] = rows[i].copyWith(target: v),
                        ),
                      ),
                      DropdownButtonFormField<String>(
                        initialValue: r.status,
                        isExpanded: true,
                        items: [
                          for (final s in [
                            'observed',
                            'blank',
                            'unattempted',
                            'unclear',
                            'read',
                            'miss',
                          ])
                            DropdownMenuItem(
                              value: s,
                              child: Text(
                                s == 'miss' ? c.enReadMiss : _label(context, s),
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(
                          () =>
                              rows[i] = r.copyWith(status: v!, response: null),
                        ),
                      ),
                      if (r.status == 'observed')
                        TextFormField(
                          initialValue: r.response,
                          autocorrect: false,
                          enableSuggestions: false,
                          decoration: InputDecoration(labelText: c.enObserved),
                          onChanged: (v) => setState(
                            () => rows[i] = rows[i].copyWith(response: v),
                          ),
                        ),
                      if (rows.length > 1)
                        Wrap(
                          children: [
                            IconButton(
                              tooltip: c.enMoveUp,
                              onPressed: i == 0 ? null : () => move(i, i - 1),
                              icon: const Icon(Icons.arrow_upward),
                            ),
                            IconButton(
                              tooltip: c.enMoveDown,
                              onPressed: i == rows.length - 1
                                  ? null
                                  : () => move(i, i + 1),
                              icon: const Icon(Icons.arrow_downward),
                            ),
                            IconButton(
                              tooltip: c.enRemoveRow,
                              onPressed: () => setState(() {
                                rows.removeAt(i);
                                version++;
                              }),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
          if (!preview && rows.length < 50)
            TextButton.icon(
              onPressed: () => setState(() => rows.add(empty)),
              icon: const Icon(Icons.add),
              label: Text(c.enAdd),
            ),
          if (preview)
            TextButton(
              onPressed: busy ? null : () => setState(() => preview = false),
              child: Text(c.enBack),
            ),
          if (error != null)
            Text(
              identityMessage(context, error!),
              style: TextStyle(color: context.color.error),
            ),
          FilledButton(
            onPressed: busy || !valid
                ? null
                : () async {
                    if (!preview) {
                      FocusScope.of(context).unfocus();
                      setState(() => preview = true);
                      return;
                    }
                    setState(() => busy = true);
                    try {
                      await ref
                          .read(
                            englishHistoryProvider(
                              widget.session,
                              widget.child,
                            ).notifier,
                          )
                          .paper(rows.toList());
                      if (context.mounted) Navigator.pop(context);
                    } catch (e) {
                      if (mounted) {
                        setState(() {
                          busy = false;
                          error = e;
                        });
                      }
                    }
                  },
            child: Text(preview ? c.enConfirm : c.enPreview),
          ),
        ],
      ),
    );
  }
}
