import 'dart:typed_data';

import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';
import 'package:ai_tutor/features/learning/data/repositories/learning_repository.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../data/models/progress_contract.dart';
import '../../data/repositories/progress_repository.dart';

part 'progress_view_models.freezed.dart';
part 'progress_view_models.g.dart';

@Freezed(toStringOverride: false)
abstract class ProgressReport with _$ProgressReport {
  const factory ProgressReport({
    @Default([]) List<EvidenceEntry> evidence,
    @Default(false) bool more,
    @Default(false) bool paging,
    Object? pageError,
  }) = _ProgressReport;
}

@riverpod
Future<ProgressActivity> progressActivity(
  Ref ref,
  IdentitySession session,
  String child,
  ReportPeriod period, {
  String? date,
}) => session.request(
  ref.watch(progressRepositoryProvider.future),
  (repo) => repo.activity(child, period, date: date),
);

@riverpod
class DueQuestions extends _$DueQuestions {
  @override
  Future<List<PracticeQuestion>> build(
    IdentitySession session,
    String child,
    String subject,
    String language,
  ) => session.request(
    ref.watch(progressRepositoryProvider.future),
    (repo) => repo.dueQuestions(child, subject, language),
  );

  Future<Uint8List> audio(String item, PracticeVoice voice) => session.request(
    ref.read(progressRepositoryProvider.future),
    (repo) => repo.dueQuestionAudio(child, item, voice),
  );
}

@riverpod
class ChildProgressViewModel extends _$ChildProgressViewModel {
  int _generation = 0;

  @override
  Future<ProgressReport> build(
    IdentitySession session,
    String child,
    String language,
    bool parent, {
    String? task,
    bool independent = false,
    ReportPeriod? period,
    String? date,
    String? subject,
    PracticeOutcome? outcome,
  }) async {
    _generation++;
    final repository = ref.watch(progressRepositoryProvider.future);
    if (!parent) return const ProgressReport();
    final evidence = await session.request(
      repository,
      (repo) => repo.evidence(
        child,
        language,
        task: task,
        independent: independent,
        period: period,
        date: date,
        subject: subject,
        outcome: outcome,
      ),
    );
    return ProgressReport(
      evidence: evidence,
      more: evidence.length == evidencePageSize,
    );
  }

  void refresh() {
    _generation++;
    ref.invalidateSelf();
    ref.invalidate(progressActivityProvider);
    ref.invalidate(childProgressViewModelProvider);
  }

  Future<void> loadEarlier() async {
    final report = state.value;
    if (report == null || report.paging || !report.more) return;
    final generation = _generation;
    state = AsyncData(report.copyWith(paging: true, pageError: null));
    try {
      final page = await session.request(
        ref.read(progressRepositoryProvider.future),
        (repo) => repo.evidence(
          child,
          language,
          before: report.evidence.last.id,
          task: task,
          independent: independent,
          period: period,
          date: date,
          subject: subject,
          outcome: outcome,
        ),
      );
      if (!ref.mounted || generation != _generation) return;
      state = AsyncData(
        report.copyWith(
          evidence: [...report.evidence, ...page],
          more: page.length == evidencePageSize,
        ),
      );
    } catch (error) {
      if (ref.mounted && generation == _generation) {
        state = AsyncData(report.copyWith(pageError: error));
      }
    }
  }
}

typedef CorrectionState = ({bool busy, bool conflict, Object? error});

@riverpod
class EvidenceViewModel extends _$EvidenceViewModel {
  @override
  CorrectionState build(
    IdentitySession session,
    String child,
    String attempt,
  ) => (busy: false, conflict: false, error: null);

  Future<Uint8List> audio(PracticeVoice voice) => session.request(
    ref.read(learningRepositoryProvider.future),
    (repo) => repo.evidenceAudio(child, attempt, voice),
  );

  Future<bool> correct(
    EvidenceEntry entry,
    PracticeOutcome outcome,
    String reason, {
    double? earnedMarks,
  }) async {
    if (state.busy || state.conflict) return false;
    state = (busy: true, conflict: false, error: null);
    try {
      await session.request(
        ref.read(progressRepositoryProvider.future),
        (repo) => repo.correctEvidence(
          entry,
          outcome,
          reason,
          earnedMarks: earnedMarks,
        ),
      );
      if (ref.mounted) state = (busy: false, conflict: false, error: null);
      return true;
    } catch (error) {
      if (ref.mounted) {
        state = (
          busy: false,
          conflict:
              error is IdentityFailure && error.code == 'VERSION_CONFLICT',
          error: error,
        );
      }
      return false;
    }
  }
}

@riverpod
class StudyLimitsViewModel extends _$StudyLimitsViewModel {
  @override
  Future<FocusPolicy> build(IdentitySession session, String child) =>
      session.request(
        ref.watch(progressRepositoryProvider.future),
        (repo) => repo.focusPolicy(child),
      );

  Future<void> save(
    int version,
    Map<LimitField, int> values,
    List<String> subjects,
    bool homeworkSolutions,
  ) => session.request(
    ref.read(progressRepositoryProvider.future),
    (repo) => repo.saveFocusPolicy(
      child,
      version,
      values,
      subjects,
      homeworkSolutions: homeworkSolutions,
    ),
  );
}
