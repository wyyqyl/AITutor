import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:ai_tutor/core/session/identity_session.dart';

import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';
import 'package:ai_tutor/features/tutor/data/models/tutor_contract.dart';
import 'package:ai_tutor/features/tasks/data/models/task_models.dart';

import '../view_models/tutor_chat_view_model.dart';

class TutorHistory extends ConsumerWidget {
  const TutorHistory({super.key, required this.session, required this.child});
  final IdentitySession session;
  final String child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = tutorHistoryProvider(session, child);
    final c = context.copy, local = MaterialLocalizations.of(context);
    return SheetPanel(
      title: Text(c.tutorHistory),
      content: SizedBox(
        width: 560,
        child: ref
            .watch(provider)
            .when(
              loading: () => const LoadingSkeleton.rows(),
              error: (error, _) => IdentityLoadError(
                error: error,
                retry: () => ref.invalidate(provider),
              ),
              data: (entries) {
                if (entries.isEmpty) return Text(c.tutorHistoryEmpty);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    for (final entry in entries) ...[
                      Wrap(
                        spacing: 10,
                        runSpacing: 4,
                        children: [
                          Text(
                            subjectLabel(context, entry.subject),
                            style: context.type.titleSmall,
                          ),
                          Text(
                            '${local.formatShortDate(entry.time)} · ${local.formatTimeOfDay(TimeOfDay.fromDateTime(entry.time))}',
                          ),
                          if (entry.topic case final topic?)
                            IconButton(
                              tooltip: c.progressCreateRevision,
                              icon: const Icon(Icons.auto_awesome_outlined),
                              onPressed: () {
                                final RevisionSeed seed = (
                                  subject: entry.subject,
                                  prompt: c.progressPracticeSkill(
                                    c.tutorTopicName(topic),
                                  ),
                                  difficulty: 'mixed',
                                  original: null,
                                  format: null,
                                );
                                Navigator.pop(context, seed);
                              },
                            ),
                        ],
                      ),
                      if (entry.response case final value?)
                        Text('${c.progressResponse} · $value'),
                      _LessonResponse(entry.feedback),
                      const SizedBox(height: 8),
                    ],
                  ],
                );
              },
            ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(local.closeButtonLabel),
        ),
      ],
    );
  }
}

class _LessonResponse extends StatelessWidget {
  const _LessonResponse(this.response);
  final LessonFeedback response;
  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final status = switch (response.outcome) {
      PracticeOutcome.correct => c.correct,
      PracticeOutcome.incorrect => c.practiceIncorrect,
      PracticeOutcome.partial => c.practicePartial,
      PracticeOutcome.unassessed => c.progressUnscored,
      null => null,
    };
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (status != null) Text(status, style: context.type.titleSmall),
          if (response.aiGuided)
            Text(c.tutorAiGuidance, style: context.type.titleSmall)
          else if (response.fallback &&
              ['hint', 'explain', 'worked_example'].contains(response.action))
            Text(c.tutorVerifiedGuidance, style: context.type.titleSmall),
          Text(response.text),
          for (final source in response.sources)
            Text(
              '${source.name} · ${c.srcPage(source.page)} · ${c.progressRevision(source.revision)}',
              style: context.type.bodySmall,
            ),
        ],
      ),
    );
  }
}
