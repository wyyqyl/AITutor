import 'package:ai_tutor/core/service_providers.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/features/materials/data/models/material_contract.dart';
import 'package:ai_tutor/features/tutor/data/models/tutor_contract.dart';
import 'package:ai_tutor/features/tutor/data/services/tutor_api.dart';

import '../models/tutor_dto.dart';

part 'tutor_repository.g.dart';

const tutorConversationPageSize = 20;

abstract interface class TutorRepository {
  Future<HomeworkState> startHomework(
    String child,
    String subject,
    String goal,
  );
  Future<TutorLesson?> activeTutorLesson(String child);
  Future<TutorLesson> startCharacterLookup(String child);
  Future<TutorLesson> startTutorLesson(
    String child, {
    required String mode,
    required String subject,
    required String language,
    String? topic,
    String? session,
    String? capture,
    String? question,
  });
  Future<TutorLesson> tutorLesson(String child, String session);
  Future<TutorLesson> tutorTurn(
    String child,
    TutorLesson lesson,
    String command,
    String? value,
  );
  Future<TutorLesson> recoverTutorTurn(String child, String session);
  Future<List<TutorHistoryEntry>> tutorHistory(String child);
  Future<List<TutorConversationSummary>> conversations(
    String child, {
    TutorConversationSummary? before,
  });
  Future<TutorConversation> conversation(String child, String session);
  Future<TutorVoiceWindow> reserveVoice(String child, String session);
  Future<HomeworkState> homeworkCommand(
    String child,
    HomeworkState session,
    String action,
  );
}

@Riverpod(keepAlive: true)
Future<TutorRepository> tutorRepository(Ref ref) async {
  final transport = await ref.watch(apiTransportProvider.future);
  return ApiTutorRepository(transport, TutorApi(transport.dio));
}

class ApiTutorRepository implements TutorRepository {
  ApiTutorRepository(this._transport, this._tutor);

  final ApiTransport _transport;
  final TutorApi _tutor;

  @override
  Future<HomeworkState> startHomework(
    String child,
    String subject,
    String goal,
  ) {
    final body = OpenHomework(subject: subject, goal: goal);
    return _transport.write(
      'capture-session:$child',
      (key) => _tutor.openCaptureSession(child, key, body),
      body: body,
    );
  }

  @override
  Future<TutorLesson?> activeTutorLesson(String child) =>
      _transport.read(() => _tutor.active(child));

  @override
  Future<TutorLesson> startCharacterLookup(String child) {
    const body = StartLesson(
      mode: 'homework',
      subject: 'chinese',
      language: 'zh-HK',
      characterLookup: true,
      startWithHelp: false,
    );
    return _transport.write(
      'lesson:$child',
      (key) => _tutor.start(child, key, body),
      body: body,
    );
  }

  @override
  Future<TutorLesson> startTutorLesson(
    String child, {
    required String mode,
    required String subject,
    required String language,
    String? topic,
    String? session,
    String? capture,
    String? question,
  }) {
    final body = StartLesson(
      mode: mode,
      subject: subject,
      language: language,
      topic: topic,
      sessionId: session,
      captureId: capture,
      question: question,
      startWithHelp: mode == 'homework',
    );
    return _transport.write(
      'lesson:$child',
      (key) => _tutor.start(child, key, body),
      body: body,
    );
  }

  @override
  Future<TutorLesson> tutorLesson(String child, String session) =>
      _transport.read(() => _tutor.getLesson(child, session));

  @override
  Future<TutorLesson> tutorTurn(
    String child,
    TutorLesson lesson,
    String command,
    String? value,
  ) {
    final id = lesson.focus.id!;
    final body = SubmitTurn(
      expectedVersion: lesson.version!,
      command: command,
      text: value,
    );
    return _transport.write(
      'turn:$child:$id',
      (key) => _tutor.turn(child, id, key, body),
      body: body,
    );
  }

  @override
  Future<TutorLesson> recoverTutorTurn(String child, String session) =>
      _transport.read(() => _tutor.recover(child, session));

  @override
  Future<List<TutorHistoryEntry>> tutorHistory(String child) =>
      _transport.read(() => _tutor.history(child));

  @override
  Future<List<TutorConversationSummary>> conversations(
    String child, {
    TutorConversationSummary? before,
  }) => _transport.read(
    () => _tutor.conversations(
      child,
      before?.updatedAt.toUtc().toIso8601String(),
      before?.id,
    ),
  );

  @override
  Future<TutorConversation> conversation(String child, String session) =>
      _transport.read(() => _tutor.conversation(child, session));

  @override
  Future<TutorVoiceWindow> reserveVoice(String child, String session) =>
      _transport.write(
        'voice:$child:$session',
        (key) => _tutor.voiceWindow(child, session, key),
      );

  @override
  Future<HomeworkState> homeworkCommand(
    String child,
    HomeworkState session,
    String action,
  ) {
    final id = session.id!;
    final body = FocusCommand(
      expectedVersion: session.version!,
      action: action,
    );
    return _transport.write(
      'focus:$child:$id',
      (key) => _tutor.command(child, id, key, body),
      body: body,
    );
  }
}
