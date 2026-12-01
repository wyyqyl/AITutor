import 'dart:typed_data';

import 'package:ai_tutor/core/service_providers.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';
import 'package:ai_tutor/features/progress/data/models/progress_contract.dart';
import 'package:ai_tutor/features/progress/data/services/progress_api.dart';

import '../models/progress_dto.dart';

part 'progress_repository.g.dart';

const evidencePageSize = 10;

abstract interface class ProgressRepository {
  Future<ReviewQueueStatus> reviewQueueStatus(String child);
  Future<ProgressActivity> activity(
    String child,
    ReportPeriod period, {
    String? date,
  });
  Future<List<PracticeQuestion>> dueQuestions(
    String child,
    String subject,
    String language,
  );
  Future<Uint8List> dueQuestionAudio(
    String child,
    String item,
    PracticeVoice voice,
  );
  Future<List<EvidenceEntry>> evidence(
    String child,
    String language, {
    String? before,
    String? task,
    bool independent = false,
    ReportPeriod? period,
    String? date,
    String? subject,
    PracticeOutcome? outcome,
  });
  Future<void> correctEvidence(
    EvidenceEntry entry,
    PracticeOutcome outcome,
    String reason, {
    double? earnedMarks,
  });
  Future<FocusPolicy> focusPolicy(String child);
  Future<FocusUsage> focusUsage(String child);
  Future<void> saveFocusPolicy(
    String child,
    int version,
    Map<LimitField, int> values,
    List<String> subjects, {
    bool homeworkSolutions = false,
  });
}

@Riverpod(keepAlive: true)
Future<ProgressRepository> progressRepository(Ref ref) async {
  final transport = await ref.watch(apiTransportProvider.future);
  return ApiProgressRepository(transport, ProgressApi(transport.dio));
}

class ApiProgressRepository implements ProgressRepository {
  ApiProgressRepository(this._transport, this._progress);

  final ApiTransport _transport;
  final ProgressApi _progress;

  @override
  Future<ProgressActivity> activity(
    String child,
    ReportPeriod period, {
    String? date,
  }) => _transport.read(() => _progress.activity(child, period.name, date));

  @override
  Future<List<PracticeQuestion>> dueQuestions(
    String child,
    String subject,
    String language,
  ) => _transport.read(() => _progress.dueQuestions(child, subject, language));

  @override
  Future<Uint8List> dueQuestionAudio(
    String child,
    String item,
    PracticeVoice voice,
  ) => _transport.read(
    () => _progress.dueQuestionAudio(child, item, voice.name),
  );

  @override
  Future<ReviewQueueStatus> reviewQueueStatus(String child) async {
    final map = await _transport.read(() => _progress.memory(child));
    return (dueCount: map.due, nextDueAt: map.nextDueAt);
  }

  @override
  Future<List<EvidenceEntry>> evidence(
    String child,
    String language, {
    String? before,
    String? task,
    bool independent = false,
    ReportPeriod? period,
    String? date,
    String? subject,
    PracticeOutcome? outcome,
  }) => _transport.read(
    () => _progress.evidence(
      child,
      language,
      before,
      evidencePageSize,
      task,
      independent,
      period?.name,
      date,
      subject,
      outcome?.name,
    ),
  );

  @override
  Future<void> correctEvidence(
    EvidenceEntry entry,
    PracticeOutcome outcome,
    String reason, {
    double? earnedMarks,
  }) {
    final body = CorrectEvidence(
      expectedRevision: entry.revision,
      outcome: outcome,
      reason: reason,
      earnedMarks: earnedMarks,
    );
    return _transport.write(
      'correct:${entry.id}',
      (key) => _progress.correct(entry.id, key, body),
      body: body,
    );
  }

  @override
  Future<FocusPolicy> focusPolicy(String child) =>
      _transport.read(() => _progress.policy(child));

  @override
  Future<FocusUsage> focusUsage(String child) =>
      _transport.read(() => _progress.usage(child));

  @override
  Future<void> saveFocusPolicy(
    String child,
    int version,
    Map<LimitField, int> values,
    List<String> subjects, {
    bool homeworkSolutions = false,
  }) {
    final body = UpdatePolicy(
      expectedVersion: version,
      limits: StudyLimitsDto.values(
        values,
        subjects,
        homeworkSolutions: homeworkSolutions,
      ),
    );
    return _transport.write(
      'policy:$child',
      (key) => _progress.updatePolicy(child, key, body),
      body: body,
    );
  }
}
