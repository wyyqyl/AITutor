import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/learning/presentation/views/review_batch.dart';
import 'package:ai_tutor/features/learning/presentation/view_models/practice_view_model.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:ai_tutor/features/tasks/presentation/views/child_tasks.dart';
import 'package:ai_tutor/features/tasks/presentation/view_models/task_view_models.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class ChildToday extends HookConsumerWidget {
  const ChildToday({super.key, required this.session, required this.child});

  final IdentitySession session;
  final String child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.copy;
    final assignments = childTasksProvider(session, child);
    final assigned = ref.watch(assignments);
    final recall = reviewQueueProvider(session, child);
    final ticker = useSingleTickerProvider();
    final tabs = useMemoized(() => TabController(length: 2, vsync: ticker), [
      ticker,
    ]);
    useEffect(() => tabs.dispose, [tabs]);
    useListenable(tabs);
    final hasOpenedReviews = useState(false);
    final due = ref.watch(recall).value?.dueCount ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        TabBar(
          controller: tabs,
          labelPadding: const EdgeInsets.symmetric(horizontal: 4),
          tabs: [
            Tab(child: Text(c.tasksTab)),
            Tab(
              child: Text(
                due == 0 || MediaQuery.textScalerOf(context).scale(14) > 20
                    ? c.reviewsTab
                    : '${c.reviewsTab} · $due',
                semanticsLabel: due == 0 ? null : '${c.reviewsTab} · $due',
              ),
            ),
          ],
          onTap: (index) {
            if (index == 1) hasOpenedReviews.value = true;
          },
        ),
        Visibility(
          visible: tabs.index == 0,
          maintainState: true,
          child: ChildAssignments(
            openReviews: due == 0
                ? null
                : () {
                    hasOpenedReviews.value = true;
                    tabs.animateTo(1);
                  },
            assigned: assigned,
            refresh: () => ref.invalidate(assignments),
          ),
        ),
        if (hasOpenedReviews.value)
          Visibility(
            visible: tabs.index == 1,
            maintainState: true,
            child: ReviewBatchView(
              session: session,
              child: child,
              active: tabs.index == 1,
            ),
          ),
      ],
    );
  }
}
