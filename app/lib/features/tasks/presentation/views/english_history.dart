import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/materials/data/services/material_file_picker.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:ai_tutor/features/settings/presentation/views/parent_child_panel.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';
import '../view_models/english_view_model.dart';
import '../view_models/task_view_models.dart';
import 'dictation_photo_crop.dart';
import 'dictation_setup_view.dart';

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
    'phrase' ||
    'letters' ||
    'passage' ||
    'checkup' => passageLabel(context, value),
    'omitted' => c.enOmitted,
    'duplicated' => c.enRepeated,
    'inserted' => c.enInserted,
    'transposed' => c.enSwapped,
    'substituted' => c.enReplaced,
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
    final focus = useState<({String id, String word})?>(null);
    Iterable<Map<String, dynamic>> words(EnglishRecord record) =>
        (record.judgement['words'] as List? ?? const [])
            .whereType<Map<String, dynamic>>();
    final groups = <String, List<EnglishRecord>>{};
    for (final r in records.value ?? const <EnglishRecord>[]) {
      if (spelling &&
          focus.value != null &&
          r.targetId != focus.value!.id &&
          !words(r).any((t) => t['target_id'] == focus.value!.id)) {
        continue;
      }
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
          if (spelling && focus.value != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: InputChip(
                label: Text(focus.value!.word),
                onDeleted: () => focus.value = null,
              ),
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
                  if (spelling && focus.value == null)
                    for (final record
                        in records.value ?? const <EnglishRecord>[])
                      if (record.paperTitle != null)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text('${record.paperTitle} · ${record.day}'),
                          subtitle: Text(
                            [
                              if (record.schoolPercent case final mark?)
                                '${c.enSchoolMark} · $mark',
                              '${c.enPaperTotals} · ${c.enTokens} ${record.paperWords} · ${c.enDistinct} ${record.paperDistinct}',
                            ].join('\n'),
                          ),
                        ),
                  for (final group in groups.values)
                    ExpansionTile(
                      key: PageStorageKey((
                        group.first.targetId,
                        focus.value?.id,
                      )),
                      initiallyExpanded: spelling && focus.value != null,
                      tilePadding: EdgeInsets.zero,
                      title: Text(group.first.target.replaceAll('\n', ' · ')),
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
                                  if (r.readings != null && r.plays > 0)
                                    '${c.enPlanned} ${r.readings}',
                                  if (r.plays > 0) '${c.enPlays} ${r.plays}',
                                  ...r.support.map((v) => _label(context, v)),
                                }.join(' · '),
                              ),
                              for (final (label, value, grade) in [
                                (c.enOriginal, r.original, r.judgement),
                                (c.enObserved, r.observed, r.judgement),
                                (c.enEdited, r.checked, r.selfCheck),
                                (c.enRevised, r.revised, r.revisionGrade),
                              ])
                                if (value != null)
                                  Text(
                                    [
                                      label,
                                      value,
                                      if (grade != null &&
                                          label != c.enOriginal &&
                                          label != c.enObserved)
                                        _label(
                                          context,
                                          grade['status'] as String,
                                        ),
                                      if (grade?['capitals'] == false) c.enCaps,
                                      if (grade?['punctuation'] == false)
                                        c.enPunctuation,
                                    ].join(' · '),
                                  ),
                              if (r.judgement['occurrences'] != null) ...[
                                Text(
                                  '${c.enTokens} ${r.judgement['occurrences']} · ${c.enDistinct} ${r.judgement['distinct']}',
                                ),
                                for (final edit in r.judgement['edits'] as List)
                                  Text(
                                    [
                                      _label(context, edit['kind'] as String),
                                      if (edit['expected'] != '')
                                        edit['expected'],
                                      if (edit['actual'] != '') edit['actual'],
                                    ].join(' · '),
                                  ),
                              ],
                              for (final token in words(r))
                                if (r.targetId != token['target_id'] &&
                                    (focus.value == null ||
                                        focus.value!.id == token['target_id']))
                                  ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(
                                      '${token['word']} · ${_label(context, token['status'] as String)}',
                                    ),
                                    subtitle: Text(
                                      [
                                        token['independent'] == true
                                            ? c.enIndependent
                                            : c.enSupport,
                                        token['counts']['state'] == 'unknown'
                                            ? c.enNoMarks
                                            : _label(
                                                context,
                                                token['counts']['state']
                                                    as String,
                                              ),
                                        if (token['counts']['attempts'] > 0)
                                          '${token['counts']['correct']}/${token['counts']['attempts']}',
                                        '${c.enSupport} ${token['counts']['practice']}',
                                      ].join(' · '),
                                    ),
                                    trailing: const Icon(Icons.history),
                                    onTap: () => focus.value = (
                                      id: token['target_id'] as String,
                                      word: token['word'] as String,
                                    ),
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
  List<ScannedRow> scan = [];
  bool checked = false;
  AssignedTask? passage;
  String schoolMark = '';
  bool preview = false, busy = false;
  int version = 0;
  Object? error;

  Future<void> _scan(bool camera) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final picker = ref.read(materialFilePickerProvider);
      const limit = 8 * 1024 * 1024;
      final photo = camera
          ? await picker.captureExerciseSource(limit: limit)
          : (await picker.choosePhotos(1, limit)).firstOrNull;
      if (!mounted || photo == null) return;
      final crop = await showDictationPhotoCrop(context, photo);
      if (!mounted || crop == null) return;
      final result = await ref
          .read(englishHistoryProvider(widget.session, widget.child).notifier)
          .scan(rows.length, crop.mime, crop.bytes);
      if (!mounted) return;
      final firstPage = scan.isEmpty;
      if (firstPage) scan = result;
      for (final (i, original) in scan.indexed) {
        if (!firstPage &&
            (original.status != 'missing' || rows[i].status != 'unattempted')) {
          continue;
        }
        final row = result[original.number - 1];
        scan[i] = row;
        rows[i] = rows[i].copyWith(
          status: switch (row.status) {
            'missing' => 'unattempted',
            'crossed_out' => row.response == null ? 'unclear' : 'observed',
            _ => row.status,
          },
          response: row.response,
        );
      }
      version++;
    } catch (e) {
      if (mounted) error = e;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void move(int from, int to) {
    setState(() {
      final a = rows[from], b = rows[to];
      rows[from] = b.copyWith(target: a.target);
      rows[to] = a.copyWith(target: b.target);
      if (scan.isNotEmpty) {
        final row = scan[from];
        scan[from] = scan[to];
        scan[to] = row;
      }
      version++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final assignments = ref.watch(
      childTasksProvider(widget.session, widget.child),
    );
    final percent = double.tryParse(schoolMark);
    final canScan =
        !busy &&
        (scan.isEmpty
            ? rows.every(
                (r) => r.status == 'observed' && (r.response ?? '').isEmpty,
              )
            : scan.indexed.any(
                (e) =>
                    e.$2.status == 'missing' &&
                    rows[e.$1].status == 'unattempted',
              ));
    final validMark =
        schoolMark.isEmpty ||
        (percent != null && percent >= 0 && percent <= 100);
    final valid =
        validMark &&
        rows.every(
          (r) =>
              r.target.trim().isNotEmpty &&
              (r.status != 'observed' || (r.response ?? '').trim().isNotEmpty),
        );
    return Padding(
      padding: const EdgeInsets.all(16),
      child: ListView(
        children: [
          CloseSheetTitle(c.enPaper, enabled: !busy),
          if (passage != null)
            Text(passage!.title, style: context.type.titleMedium)
          else if (assignments.isLoading && !assignments.hasValue)
            const LinearProgressIndicator()
          else if (assignments.hasError)
            IdentityLoadError(
              error: assignments.error!,
              retry: () => ref.invalidate(
                childTasksProvider(widget.session, widget.child),
              ),
            )
          else if (!preview && rows.length == 1 && rows.first == empty)
            for (final task in assignments.value ?? const <AssignedTask>[])
              if (task.paperChunks.isNotEmpty)
                OutlinedButton.icon(
                  icon: const Icon(Icons.description_outlined),
                  label: Text('${c.enPassage} · ${task.title}'),
                  onPressed: () => setState(() {
                    passage = task;
                    rows
                      ..clear()
                      ..addAll(
                        task.paperChunks.map(
                          (target) => empty.copyWith(target: target),
                        ),
                      );
                    version++;
                  }),
                ),
          LearnerLabel(session: widget.session, child: widget.child),
          Text(
            preview ? c.enPreview : c.enPaperHelp,
            style: context.type.titleMedium,
          ),
          if (!preview &&
              passage != null &&
              (scan.isEmpty || scan.any((row) => row.status == 'missing'))) ...[
            Text(c.enScanHelp),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: canScan ? () => _scan(false) : null,
                  icon: const Icon(Icons.document_scanner_outlined),
                  label: Text(c.enScan),
                ),
                if (MaterialFilePicker.hasPhotoLibrary)
                  OutlinedButton.icon(
                    onPressed: canScan ? () => _scan(true) : null,
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: Text(c.dictationTakePhoto),
                  ),
              ],
            ),
            if (busy) const LinearProgressIndicator(),
          ],
          if (!preview && error != null)
            Text(
              identityMessage(context, error!),
              style: TextStyle(color: context.color.error),
            ),
          for (final (i, r) in rows.indexed) ...[
            if (scan.isNotEmpty)
              Text(
                [
                  '${c.enScanRow} ${scan[i].number}',
                  if (scan[i].status == 'crossed_out') c.enCrossed,
                  if (scan[i].status == 'missing') c.enMissingRow,
                  if (scan[i].status == 'unclear') c.enUnclear,
                ].join(' · '),
                style: context.type.labelLarge?.copyWith(
                  color: scan[i].status == 'observed'
                      ? null
                      : warningColor(context),
                ),
              ),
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
                        readOnly: passage != null,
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
                            if (scan.isEmpty) 'read',
                            if (scan.isEmpty) 'miss',
                          ])
                            DropdownMenuItem(
                              value: s,
                              child: Text(
                                s == 'miss' ? c.enReadMiss : _label(context, s),
                              ),
                            ),
                        ],
                        onChanged: busy
                            ? null
                            : (v) => setState(
                                () => rows[i] = r.copyWith(
                                  status: v!,
                                  response: null,
                                ),
                              ),
                      ),
                      if (r.status == 'observed')
                        TextFormField(
                          enabled: !busy,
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
                              onPressed: busy || i == 0
                                  ? null
                                  : () => move(i, i - 1),
                              icon: const Icon(Icons.arrow_upward),
                            ),
                            IconButton(
                              tooltip: c.enMoveDown,
                              onPressed: busy || i == rows.length - 1
                                  ? null
                                  : () => move(i, i + 1),
                              icon: const Icon(Icons.arrow_downward),
                            ),
                            if (passage == null)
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
          ],
          if (passage != null && !preview)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: TextFormField(
                key: const ValueKey('school-mark'),
                initialValue: schoolMark,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: c.enSchoolMark,
                  helperText: c.enSchoolHelp,
                  helperMaxLines: 3,
                  errorText: validMark ? null : c.enSchoolError,
                  errorMaxLines: 2,
                ),
                onChanged: (value) => setState(() => schoolMark = value.trim()),
              ),
            )
          else if (preview && percent != null)
            Text('${c.enSchoolMark} · $schoolMark'),
          if (!preview && passage == null && rows.length < 50)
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
          if (preview && scan.isNotEmpty)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(c.enScanConfirm),
              value: checked,
              onChanged: busy ? null : (v) => setState(() => checked = v!),
            ),
          if (preview && error != null)
            Text(
              identityMessage(context, error!),
              style: TextStyle(color: context.color.error),
            ),
          FilledButton(
            onPressed:
                busy || !valid || (preview && scan.isNotEmpty && !checked)
                ? null
                : () async {
                    if (!preview) {
                      FocusScope.of(context).unfocus();
                      setState(() {
                        preview = true;
                        checked = false;
                        error = null;
                      });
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
                          .paper(
                            rows.toList(),
                            assignmentId: passage?.id,
                            schoolPercent: percent,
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
            child: Text(preview ? c.enConfirm : c.enPreview),
          ),
        ],
      ),
    );
  }
}
