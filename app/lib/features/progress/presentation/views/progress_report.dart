import 'dart:math' as math;

import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/core/ui/stat_card.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:ai_tutor/core/navigation/workspace_screen.dart';
import 'package:ai_tutor/features/tasks/presentation/views/parent_tasks.dart';
import 'package:ai_tutor/features/tasks/data/models/task_models.dart';
import 'package:ai_tutor/features/tasks/presentation/view_models/task_view_models.dart';
import 'package:go_router/go_router.dart';
import 'package:ai_tutor/features/tutor/presentation/views/tutor_history.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/progress_contract.dart';
import '../view_models/progress_view_models.dart';
import 'progress_screen.dart';

enum _Metric { reviews, pending, answers, accuracy, tutor }

const _controlGap = 8.0;
const _controlInset = 8.0;
const _controlBorderWidth = 1.0;

class ProgressOverview extends HookConsumerWidget {
  const ProgressOverview({
    super.key,
    required this.session,
    required this.child,
    this.parent = false,
    this.initialPeriod = ReportPeriod.today,
    this.grade,
  });
  final IdentitySession session;
  final String child;
  final bool parent;
  final ReportPeriod initialPeriod;
  final int? grade;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = useState(initialPeriod);
    final anchor = useState<DateTime?>(null);
    final selected = useState(_Metric.answers);
    final localNow = DateTime.now().toUtc().add(const Duration(hours: 8));
    final today = ReportPeriod.today.startOn(localNow);
    final start = period.value.startOn(anchor.value ?? today);
    final currentStart = period.value.startOn(today);
    final current = start == currentStart;
    final date = current ? null : start.toIso8601String().substring(0, 10);
    final hasPending = parent && current;
    final hasReviews = hasPending && period.value == ReportPeriod.today;
    final metric = switch (selected.value) {
      _Metric.pending when !hasPending => _Metric.answers,
      _Metric.reviews when !hasReviews => _Metric.answers,
      final value => value,
    };
    final pending = hasPending
        ? ref
              .watch(childTasksProvider(session, child))
              .value
              ?.where((task) => task.completedAt == null)
              .length
        : null;
    void openSubject(String kind, String subject, {SkillActivity? skill}) =>
        context.push(
          Uri(
            path: WorkspaceScreen.progressDetail.path,
            queryParameters: {
              'child': child,
              'kind': kind,
              'subject': subject,
              if (skill != null) 'task': 'skill:${skill.skillId}',
              'title': ?skill?.label,
              'difficulty': ?skill?.suggestedDifficulty,
              if (grade != null) 'grade': '$grade',
              'period': period.value.name,
              'date': ?date,
            },
          ).toString(),
        );
    final provider = progressActivityProvider(
      session,
      child,
      period.value,
      date: date,
    );
    final c = context.copy;
    final periods = [
      (ReportPeriod.today, c.today),
      (ReportPeriod.week, c.progressWeek),
      (ReportPeriod.month, c.progressMonth),
    ];
    void shift(int offset) {
      final target = period.value.shift(start, offset);
      anchor.value = target == currentStart ? null : target;
    }

    final dateLabel = _dateLabel(context, period.value, start, today);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final wide =
                MediaQuery.sizeOf(context).width >= compactWidth &&
                constraints.maxWidth >= 470 * textScale;
            final width = wide
                ? (constraints.maxWidth - 12) / 2
                : constraints.maxWidth;
            const textInset = 2 * (_controlInset + _controlBorderWidth);
            final chipTextWidth =
                (width - 2 * _controlGap) / periods.length - textInset;
            final dateTextWidth =
                width -
                2 * (kMinInteractiveDimension + _controlGap) -
                textInset;
            final height = _controlHeight(context, [
              for (final (_, label) in periods) (label, chipTextWidth),
              (dateLabel, dateTextWidth),
            ]);
            final filters = Row(
              key: const ValueKey('progress-period-filters'),
              spacing: _controlGap,
              children: [
                for (final (value, label) in periods)
                  Expanded(
                    child: ChoiceChip(
                      label: SizedBox(
                        height: height - 8 - 2 * _controlBorderWidth,
                        child: Center(
                          child: Builder(
                            builder: (context) => DefaultTextStyle(
                              style: DefaultTextStyle.of(context).style,
                              textAlign: TextAlign.center,
                              child: Text(label),
                            ),
                          ),
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: _controlInset,
                        vertical: 4,
                      ),
                      labelPadding: EdgeInsets.zero,
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      visualDensity: VisualDensity.standard,
                      side: BorderSide(
                        width: _controlBorderWidth,
                        color: period.value == value
                            ? Colors.transparent
                            : context.color.outlineVariant,
                      ),
                      selected: period.value == value,
                      showCheckmark: false,
                      onSelected: (_) {
                        period.value = value;
                        anchor.value = null;
                      },
                    ),
                  ),
              ],
            );
            final dateSwitch = _DateSwitch(
              label: dateLabel,
              height: height,
              previous: () => shift(-1),
              next: current ? null : () => shift(1),
            );
            return wide
                ? Row(
                    spacing: 12,
                    children: [
                      Expanded(child: filters),
                      Expanded(child: dateSwitch),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 6,
                    children: [filters, dateSwitch],
                  );
          },
        ),
        ref
            .watch(provider)
            .when(
              loading: () => const LoadingSkeleton.report(),
              error: (error, _) => IdentityLoadError(
                error: error,
                retry: () => ref.invalidate(provider),
              ),
              data: (report) {
                final usage = report.usage;
                final due = report.dueBySubject.entries
                    .where((e) => e.value > 0)
                    .firstOrNull;
                final options = [
                  if (hasPending)
                    (
                      _Metric.pending,
                      c.tasksPending,
                      pending?.toString() ?? '—',
                      Icons.assignment_outlined,
                    ),
                  if (hasReviews)
                    (
                      _Metric.reviews,
                      c.reviewStat,
                      '${report.dueCount}',
                      Icons.history_outlined,
                    ),
                  (
                    _Metric.answers,
                    c.statsRecorded,
                    '${report.answers}',
                    Icons.edit_note,
                  ),
                  (
                    _Metric.accuracy,
                    c.digestAccuracy,
                    report.independent == 0
                        ? '—'
                        : '${(report.correct * 100 / report.independent).round()}%',
                    Icons.task_alt_outlined,
                  ),
                  if (parent)
                    (
                      _Metric.tutor,
                      c.progressTutorTime,
                      usage == null
                          ? '—'
                          : '${usage.seconds ~/ 60}:${(usage.seconds % 60).toString().padLeft(2, '0')}',
                      Icons.timer_outlined,
                    ),
                ];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    if (metric == _Metric.answers && hasReviews && due != null)
                      Panel(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: 12,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            StatusLabel(
                              '${subjectLabel(context, due.key)} · ${c.exerciseCount(due.value)}',
                              Icons.history_outlined,
                            ),
                            FilledButton(
                              onPressed: () => openSubject('reviews', due.key),
                              child: Text(c.reviewQuestions),
                            ),
                          ],
                        ),
                      ),
                    StatCards(
                      children: [
                        for (final (option, label, value, icon) in options)
                          StatCard(
                            label: label,
                            value: value,
                            icon: icon,
                            selected: metric == option,
                            onTap: () => selected.value = option,
                          ),
                      ],
                    ),
                    if (metric == _Metric.accuracy && report.independent > 0)
                      Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          Tooltip(
                            message: c.progressIndependentHelp,
                            child: MetadataBadge(c.progressIndependentLabel),
                          ),
                          Tooltip(
                            message: c.practicePartsCorrect(
                              report.correct,
                              report.independent,
                            ),
                            child: MetadataBadge(
                              '${report.correct} / ${report.independent}',
                            ),
                          ),
                        ],
                      ),
                    if (period.value != ReportPeriod.today &&
                        (metric == _Metric.answers ||
                            metric == _Metric.accuracy) &&
                        report.dailyAnswers.isNotEmpty)
                      _DailyActivity(
                        dailyAnswers: report.dailyAnswers,
                        accuracy: metric == _Metric.accuracy
                            ? report.dailyAccuracy
                            : null,
                      ),
                    switch (metric) {
                      _Metric.pending => ParentTasks(
                        session: session,
                        child: child,
                        pendingOnly: true,
                      ),
                      _Metric.reviews => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 12,
                        children: [
                          if (report.dueBySubject.isEmpty)
                            EmptyPanel(Icons.task_alt, c.reviewEmpty),
                          for (final row in report.dueBySubject.entries)
                            _DetailCard(
                              title: subjectLabel(context, row.key),
                              trailing: '${row.value}',
                              roomy: true,
                              open: () => openSubject('reviews', row.key),
                            ),
                        ],
                      ),
                      _Metric.answers when parent => ChildProgress(
                        session: session,
                        child: child,
                        parent: true,
                        detail: 'answers',
                        grade: grade,
                        period: period.value,
                        date: date,
                      ),
                      _Metric.answers || _Metric.accuracy => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: metric == _Metric.accuracy ? 12 : 6,
                        children: [
                          if (metric == _Metric.answers &&
                              report.subjects.isEmpty)
                            EmptyPanel(Icons.edit_note, c.progressNoAnswers),
                          if (metric == _Metric.accuracy &&
                              report.independent == 0 &&
                              (!parent || report.skills.isEmpty))
                            EmptyPanel(
                              Icons.task_alt,
                              c.progressIndependentEmpty,
                            ),
                          for (final row in report.subjects)
                            if (metric == _Metric.answers ||
                                row.independent > 0)
                              _DetailCard(
                                title: subjectLabel(context, row.subject),
                                roomy: metric == _Metric.accuracy,
                                open: parent && metric == _Metric.accuracy
                                    ? () => openSubject('accuracy', row.subject)
                                    : null,
                                subtitle: metric == _Metric.accuracy
                                    ? LinearProgressIndicator(
                                        value: row.correct / row.independent,
                                        minHeight: 5,
                                        borderRadius: BorderRadius.circular(3),
                                      )
                                    : null,
                                trailing: metric == _Metric.answers
                                    ? '${row.answers}'
                                    : '${row.correct} / ${row.independent}',
                                badge: metric == _Metric.accuracy,
                              ),
                          if (parent &&
                              metric == _Metric.accuracy &&
                              report.skills.isNotEmpty) ...[
                            Text(
                              c.progressSkillAccuracy,
                              style: context.type.titleSmall,
                            ),
                            for (final skill in report.skills)
                              _DetailCard(
                                title: skill.label,
                                subtitle: Text(
                                  [
                                    subjectLabel(context, skill.subject),
                                    if (skill.masteryEstimate
                                        case final estimate?)
                                      c.progressMasteryEstimate(estimate)
                                    else
                                      c.progressMasteryInsufficient,
                                  ].join(' · '),
                                ),
                                trailing:
                                    '${skill.correct} / ${skill.independent}',
                                badge: true,
                                open: () => openSubject(
                                  'accuracy',
                                  skill.subject,
                                  skill: skill,
                                ),
                              ),
                          ],
                        ],
                      ),
                      _Metric.tutor => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 6,
                        children: [
                          if (usage != null) ...[
                            _DetailCard(
                              title: c.statsTurns,
                              trailing: '${usage.turns}',
                            ),
                            _DetailCard(
                              title: c.statsRedirects,
                              trailing: '${usage.redirects}',
                            ),
                          ],
                          _DetailCard(
                            title: c.tutorHistory,
                            open: () async {
                              final revision =
                                  await showWorkspaceDialog<RevisionSeed>(
                                    context: context,
                                    builder: (_) => TutorHistory(
                                      session: session,
                                      child: child,
                                    ),
                                  );
                              if (revision == null || !context.mounted) return;
                              context.push(
                                Uri(
                                  path: WorkspaceScreen.exercise.path,
                                  queryParameters: {
                                    if (grade != null) 'grade': '$grade',
                                  },
                                ).toString(),
                                extra: revision,
                              );
                            },
                          ),
                        ],
                      ),
                    },
                  ],
                );
              },
            ),
      ],
    );
  }
}

String _dateLabel(
  BuildContext context,
  ReportPeriod period,
  DateTime start,
  DateTime today,
) {
  final material = MaterialLocalizations.of(context);
  final last = period.shift(start, 1).subtract(const Duration(days: 1));
  final day = start.year == today.year
      ? material.formatMediumDate
      : material.formatShortDate;
  return switch (period) {
    ReportPeriod.today => day(start),
    ReportPeriod.week =>
      start.year == last.year && start.year == today.year
          ? '${material.formatShortMonthDay(start)} – ${material.formatShortMonthDay(last)}'
          : '${material.formatShortDate(start)} – ${material.formatShortDate(last)}',
    ReportPeriod.month => material.formatMonthYear(start),
  };
}

double _controlHeight(BuildContext context, List<(String, double)> labels) {
  // Give both controls room for the longest label at the active text scale.
  final painter = TextPainter(
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    locale: Localizations.localeOf(context),
  );
  var height = 36.0;
  for (final (label, width) in labels) {
    painter.text = TextSpan(text: label, style: context.type.labelLarge);
    painter.layout(maxWidth: math.max(1, width));
    height = math.max(height, painter.height + 8);
  }
  painter.dispose();
  return height;
}

class _DateSwitch extends StatelessWidget {
  const _DateSwitch({
    required this.label,
    required this.height,
    required this.previous,
    required this.next,
  });

  final String label;
  final double height;
  final VoidCallback previous;
  final VoidCallback? next;

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final background = context.color.surfaceContainerHigh;
    final border = BorderSide(
      width: _controlBorderWidth,
      color: context.color.outlineVariant,
    );
    final radius = BorderRadius.circular(10);
    Widget arrow(String tooltip, IconData icon, VoidCallback? action) =>
        IconButton.outlined(
          tooltip: tooltip,
          onPressed: action,
          style: IconButton.styleFrom(
            minimumSize: Size(36, height),
            iconSize: 20,
            tapTargetSize: MaterialTapTargetSize.padded,
            visualDensity: VisualDensity.standard,
            backgroundColor: background,
            disabledBackgroundColor: context.color.surfaceContainerLow,
            side: border,
            shape: RoundedRectangleBorder(borderRadius: radius),
          ),
          icon: Icon(icon),
        );
    return Row(
      key: const ValueKey('progress-date-switch'),
      spacing: _controlGap,
      children: [
        arrow(c.progressPreviousPeriod, Icons.chevron_left, previous),
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Container(
              height: height,
              padding: const EdgeInsets.symmetric(horizontal: _controlInset),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: background,
                border: Border.fromBorderSide(border),
                borderRadius: radius,
              ),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: context.type.labelLarge,
              ),
            ),
          ),
        ),
        arrow(c.progressNextPeriod, Icons.chevron_right, next),
      ],
    );
  }
}

class _DetailCard extends StatelessWidget {
  const _DetailCard({
    required this.title,
    this.trailing,
    this.subtitle,
    this.open,
    this.roomy = false,
    this.badge = false,
  });

  final String title;
  final String? trailing;
  final Widget? subtitle;
  final VoidCallback? open;
  final bool roomy, badge;

  @override
  Widget build(BuildContext context) => Panel(
    padding: EdgeInsets.zero,
    child: ListTile(
      contentPadding: EdgeInsets.symmetric(
        horizontal: 10,
        vertical: roomy ? 6 : 0,
      ),
      minTileHeight: 44,
      minVerticalPadding: roomy ? 10 : null,
      title: Text(title),
      trailing: switch (trailing) {
        final label? when badge => MetadataBadge(label),
        final label? => Text(label),
        null => null,
      },
      subtitle: subtitle,
      onTap: open,
    ),
  );
}

class _DailyActivity extends StatelessWidget {
  const _DailyActivity({required this.dailyAnswers, this.accuracy});
  final Map<String, int> dailyAnswers;
  final Map<String, DailyAccuracy>? accuracy;

  @override
  Widget build(BuildContext context) {
    const plotHeight = 76.0;
    final c = context.copy;
    final showingAccuracy = accuracy != null;
    final days = dailyAnswers.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final max = showingAccuracy
        ? 100
        : dailyAnswers.values.fold(
            1,
            (high, count) => count > high ? count : high,
          );
    final local = MaterialLocalizations.of(context);
    String label(String date) =>
        local.formatShortMonthDay(DateTime.parse(date));
    String axis(int value) =>
        showingAccuracy ? '$value%' : local.formatDecimal(value);

    Widget bar(MapEntry<String, int> day) {
      final score = accuracy?[day.key];
      final count = score?.independent ?? 0;
      final value = showingAccuracy
          ? (count == 0 ? null : score!.correct * 100 / count)
          : day.value.toDouble();
      final detail = showingAccuracy
          ? (value == null
                ? c.progressIndependentEmpty
                : '${axis(value.round())} · ${score!.correct} / $count')
          : local.formatDecimal(day.value);
      return Expanded(
        child: Tooltip(
          message: '${label(day.key)} · $detail',
          child: Align(
            alignment: Alignment.bottomCenter,
            child: value == null
                ? const SizedBox.shrink()
                : Container(
                    width: double.infinity,
                    height: (value / max * plotHeight).clamp(
                      showingAccuracy ? 4.0 : 2.0,
                      plotHeight,
                    ),
                    decoration: BoxDecoration(
                      color: value == 0 && !showingAccuracy
                          ? context.color.outlineVariant
                          : context.color.primary,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(4),
                      ),
                    ),
                  ),
          ),
        ),
      );
    }

    return Panel(
      key: ValueKey(
        showingAccuracy ? 'progress-accuracy-chart' : 'progress-answers-chart',
      ),
      child: Semantics(
        label: showingAccuracy
            ? c.progressDailyAccuracy
            : c.progressDailyAnswers,
        container: true,
        child: Row(
          spacing: 8,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: plotHeight,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(axis(max), style: context.type.bodySmall),
                  Text(axis(0), style: context.type.bodySmall),
                ],
              ),
            ),
            Expanded(
              child: Column(
                spacing: 6,
                children: [
                  SizedBox(
                    height: plotHeight,
                    child: Row(
                      spacing: days.length > 14 ? 2 : 4,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [for (final day in days) bar(day)],
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    spacing: 8,
                    children: [
                      Flexible(
                        child: Text(
                          label(days.first.key),
                          style: context.type.bodySmall,
                        ),
                      ),
                      if (days.length > 1)
                        Flexible(
                          child: Text(
                            label(days.last.key),
                            style: context.type.bodySmall,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
