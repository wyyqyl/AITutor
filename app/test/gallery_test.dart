import 'package:ai_tutor/features/progress/data/models/progress_contract.dart';
import 'package:ai_tutor/core/ui/stat_card.dart';

import 'dart:async';
import 'dart:convert';

import 'package:ai_tutor/core/ai_tutor_app.dart';
import 'package:ai_tutor/core/navigation/workspace_screen.dart';
import 'package:ai_tutor/core/navigation/app_router.dart';
import 'package:ai_tutor/core/display_preferences.dart';
import 'package:ai_tutor/core/platform/local_speech.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart'
    show ActionSpinner, LoadingSkeleton, MetadataBadge, Panel;
import 'package:ai_tutor/features/auth/data/repositories/identity_repository.dart';
import 'package:ai_tutor/features/auth/data/models/identity.dart';
import 'package:ai_tutor/features/auth/data/models/identity_dto.dart';
import 'package:ai_tutor/features/settings/data/models/family.dart';
import 'package:ai_tutor/features/settings/data/models/family_access_dto.dart';
import 'package:ai_tutor/features/settings/data/repositories/family_access_repository.dart';
import 'package:ai_tutor/features/settings/data/repositories/family_repository.dart';
import 'package:ai_tutor/features/tutor/data/repositories/tutor_repository.dart';
import 'package:ai_tutor/features/characters/presentation/view_models/character_lookup_view_model.dart';
import 'package:ai_tutor/features/tutor/presentation/view_models/tutor_chat_view_model.dart';
import 'package:ai_tutor/features/tasks/data/repositories/stroke_repository.dart';
import 'package:ai_tutor/features/materials/data/repositories/material_repository.dart';
import 'package:ai_tutor/features/progress/data/repositories/progress_repository.dart';
import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/navigation/paths.dart';
import 'package:ai_tutor/core/ui/question_navigator.dart';
import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_audio.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_question_view.dart';
import 'package:ai_tutor/features/learning/data/models/learning_dto.dart';
import 'package:ai_tutor/features/learning/data/repositories/learning_repository.dart';
import 'package:ai_tutor/features/materials/data/services/material_file_picker.dart';
import 'package:ai_tutor/features/materials/data/models/material_contract.dart';
import 'package:ai_tutor/features/practice_sets/data/models/practice_set_models.dart';
import 'package:ai_tutor/features/settings/data/models/privacy_dto.dart';
import 'package:ai_tutor/features/settings/data/repositories/privacy_repository.dart';
import 'package:ai_tutor/features/settings/presentation/view_models/family_view_models.dart';
import 'package:ai_tutor/features/settings/presentation/views/child_privacy.dart';
import 'package:ai_tutor/features/tasks/data/models/task_models.dart';
import 'package:ai_tutor/features/tasks/data/repositories/exercise_creation_preferences.dart';
import 'package:ai_tutor/features/tasks/data/repositories/task_repository.dart';
import 'package:ai_tutor/features/tasks/presentation/view_models/task_view_models.dart';
import 'package:ai_tutor/features/tasks/presentation/views/dictation_paper_page.dart';
import 'package:ai_tutor/features/tasks/presentation/views/task_editor.dart';
import 'package:ai_tutor/features/tasks/presentation/views/task_filters.dart';
import 'package:ai_tutor/l10n/generated/app_localizations.dart';
import 'package:ai_tutor/features/tutor/data/models/tutor_contract.dart';
import 'package:ai_tutor/core/navigation/workspace_shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as raster;
import 'package:material_ui/material_ui.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _Repository
    implements
        IdentityRepository,
        FamilyRepository,
        TutorRepository,
        ProgressRepository {
  final popup = Completer<IdentityActor?>();
  bool cancelled = false;
  bool canApprove = false;
  bool isFamilyOwner = true;
  String? receivedInvitation;
  bool canUnlock = false;
  String? chosenChild;
  String? approvedRequest;
  final profiles = <Child>[];
  String? registeredEmail;
  String? registrationFailure;
  final verification = Completer<bool>();
  int resendCount = 0;
  bool discarded = false;
  EmailVerification get pendingVerification => (
    email: 'parent@example.test',
    resend: () {
      resendCount++;
      return verification.future;
    },
    discard: () => discarded = true,
  );

  @override
  Future<IdentityActor> signInParent(
    String email,
    String password, {
    String? invitation,
  }) async {
    if (password == 'wrong') throw const IdentityFailure('FIREBASE_AUTH');
    throw VerificationRequired(
      'EMAIL_VERIFICATION_REQUIRED',
      pendingVerification,
    );
  }

  @override
  String? passwordLinkEmail;
  @override
  Future<void> addPassword(String password) async {
    expect(password, 'synthetic-password');
    passwordLinkEmail = null;
  }

  @override
  Future<EmailVerification?> registerParent(
    String email,
    String password,
  ) async {
    if (registrationFailure case final code?) throw IdentityFailure(code);
    registeredEmail = email;
    return pendingVerification;
  }

  @override
  Future<Child> createChild(String alias, int grade, String avatar) async {
    final child = Child(
      id: 'created',
      alias: alias,
      grade: grade,
      avatar: avatar,
    );
    profiles.add(child);
    return child;
  }

  final childDevices = <PairedDevice>[];
  String? revokedDevice;
  final registrations = <ParentAccessDto>[];

  int reviewCount = 0;
  ReportPeriod? lastPeriod;
  String? reportChild;
  String? reportDate;
  String? evidenceDate;
  String? evidenceGroup;
  final skills = <SkillActivity>[];
  @override
  Future<ProgressActivity> activity(
    String child,
    ReportPeriod period, {
    String? date,
  }) async {
    lastPeriod = period;
    reportChild = child;
    reportDate = date;
    return ProgressActivity(
      dueCount: reviewCount,
      dueBySubject: {if (reviewCount > 0) 'math': reviewCount},
      dailyAnswers: {
        '2026-11-27': answers.isEmpty ? 0 : 2,
        '2026-11-28': answers.isEmpty ? 0 : 1,
      },
      dailyAccuracy: {
        if (answers.isNotEmpty)
          '2026-11-27': const DailyAccuracy(independent: 1, correct: 1),
      },
      subjects: [
        if (answers.isNotEmpty)
          SubjectActivity(
            subject: 'math',
            answers: period == ReportPeriod.today ? 1 : 3,
            independent: 1,
            correct: 1,
          ),
      ],
      skills: skills,
      usage: await focusUsage(child),
    );
  }

  @override
  Future<List<PracticeQuestion>> dueQuestions(
    String child,
    String subject,
    String language,
  ) async => [
    const PracticeQuestion(
      id: 'due',
      prompt: 'Review 7 + 5',
      format: AnswerFormat.choice,
      choices: [
        AnswerChoice(id: 'a', label: 'Twelve'),
        AnswerChoice(id: 'b', label: 'Eleven'),
      ],
    ),
  ];

  final answers = <EvidenceEntry>[];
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
  }) async {
    evidenceDate = date;
    evidenceGroup = task;
    return before != null
        ? []
        : [
            for (final answer in answers)
              if ((subject == null || subject == answer.subject) &&
                  (outcome == null || outcome == answer.outcome))
                answer,
          ];
  }

  @override
  Future<FocusUsage> focusUsage(String child) async => const FocusUsage(
    seconds: 120,
    turns: 3,
    redirects: 0,
    gameSeconds: 0,
    reasons: [],
  );
  @override
  GoogleSignIn signInParentWithGoogle({String? invitation}) {
    receivedInvitation = invitation;
    return (
      result: popup.future,
      cancel: () {
        cancelled = true;
        popup.complete(null);
      },
    );
  }

  @override
  Future<List<Child>> workspaceChildren() async => profiles;
  @override
  Future<List<Child>> children({String? after, int limit = 50}) async =>
      profiles;
  @override
  Future<Child> child(String id) async => profiles.firstWhere(
    (child) => child.id == id,
    orElse: () => Child(id: id, alias: 'Child', grade: 5),
  );
  @override
  Future<Child> editChild(Child value) async {
    final index = profiles.indexWhere((child) => child.id == value.id);
    return profiles[index] = value.copyWith(
      profileVersion: value.profileVersion + 1,
    );
  }

  @override
  Future<List<PairedDevice>> devices(String id) async => List.of(childDevices);

  @override
  Future<Pairing> issuePairing(String id) async => (
    code: '01234567',
    expiry: DateTime.now().add(const Duration(seconds: 10)),
  );

  @override
  Future<void> revokeDevice(String id) async {
    revokedDevice = id;
    childDevices.removeWhere((device) => device.id == id);
  }

  @override
  Future<FocusPolicy> focusPolicy(String child) async => const FocusPolicy(
    version: 1,
    limits: StudyLimitsDto(
      dailyAiMinutes: 30,
      sessionTurns: 20,
      redirectLimit: 3,
      youngerBlockMinutes: 8,
      olderBlockMinutes: 12,
      voiceMinutes: 10,
      exploreMinutes: 10,
      gameMinutes: 10,
      exploreSubjects: ['math'],
    ),
  );
  @override
  Future<ReviewQueueStatus> reviewQueueStatus(String child) async =>
      (dueCount: reviewCount, nextDueAt: null);
  @override
  Future<TutorLesson?> activeTutorLesson(String child) async {
    if (exam) throw const IdentityFailure('EXAM_TUTOR_UNAVAILABLE');
    return chats.values.lastOrNull?.lesson;
  }

  bool exam = false;
  String? openedSubject, lessonSubject;
  Completer<void>? heartbeat;
  int permits = 0;
  bool voiceAllowed = true;
  bool lookupFinished = false;

  @override
  Future<HomeworkState> startHomework(
    String child,
    String subject,
    String goal,
  ) async {
    openedSubject = subject;
    return HomeworkState(
      id: 'sheet',
      reason: 'ACTIVE',
      version: 1,
      leaseUntil: DateTime.now()
          .add(const Duration(minutes: 2))
          .toIso8601String(),
    );
  }

  @override
  Future<TutorLesson> startCharacterLookup(String child) =>
      tutorLesson(child, 'lookup');

  @override
  Future<TutorLesson> tutorLesson(String child, String session) async {
    if (exam) throw const IdentityFailure('EXAM_TUTOR_UNAVAILABLE');
    if (chats[session] case final chat?) return chat.lesson;
    return TutorLesson(
      status: 'ready',
      focus: HomeworkState(
        id: session,
        version: 1,
        reason: 'ACTIVE',
        leaseUntil: DateTime.now()
            .add(const Duration(seconds: 30))
            .toIso8601String(),
      ),
    );
  }

  @override
  Future<TutorVoiceWindow> reserveVoice(String child, String session) async {
    expect(session, 'lookup');
    permits++;
    if (!voiceAllowed) throw const IdentityFailure('VOICE_LIMIT');
    return TutorVoiceWindow(
      seconds: 5,
      expiresAt: DateTime.now().add(const Duration(seconds: 5)),
    );
  }

  final chats = <String, TutorConversation>{};
  int chatStarts = 0;
  bool failFirstChat = false;

  @override
  Future<List<TutorConversationSummary>> conversations(
    String child, {
    TutorConversationSummary? before,
  }) async => [for (final chat in chats.values.toList().reversed) chat.summary];

  @override
  Future<TutorConversation> conversation(String child, String session) async =>
      chats[session]!;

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
  }) async {
    chatStarts++;
    lessonSubject = subject;
    if (failFirstChat && chatStarts == 1) {
      throw const IdentityFailure('IDENTITY_UNAVAILABLE');
    }
    const id = 'fraction-chat';
    final lesson = TutorLesson(
      focus: HomeworkState(
        id: id,
        reason: 'ACTIVE',
        leaseUntil: DateTime.now()
            .add(
              heartbeat == null
                  ? const Duration(minutes: 5)
                  : const Duration(seconds: 11),
            )
            .toIso8601String(),
      ),
      mode: mode,
      subject: subject,
      status: 'ready',
      stage: 'bridge',
      version: 2,
      controls: const ['ask', 'answer', 'next'],
    );
    chats[id] = TutorConversation(
      summary: TutorConversationSummary(
        id: id,
        subject: subject,
        topic: 'fractions',
        updatedAt: DateTime.now().toUtc(),
      ),
      lesson: lesson,
      question: question,
      turns: const [
        TutorConversationTurn(
          version: 2,
          feedback: LessonFeedback(
            action: 'hint',
            aiGuided: true,
            text: '## First step\n- **Start with a common denominator.**',
          ),
        ),
      ],
    );
    return lesson;
  }

  @override
  Future<HomeworkState> homeworkCommand(
    String child,
    HomeworkState focus,
    String action,
  ) async {
    if (action == 'heartbeat') {
      await heartbeat?.future;
      return focus;
    }
    if (focus.id == 'lookup' && action == 'finish') {
      lookupFinished = true;
      return focus.copyWith(reason: 'FINISHED', leaseUntil: null);
    }
    final paused = focus.copyWith(reason: 'PAUSED', leaseUntil: null);
    final chat = chats[focus.id]!;
    chats[focus.id!] = chat.copyWith(
      lesson: chat.lesson.copyWith(focus: paused),
    );
    return paused;
  }

  @override
  Future<WorkspaceOptionsDto> workspaceOptions() async => WorkspaceOptionsDto(
    canApprove: canApprove,
    pinConfigured: canUnlock,
    canUnlock: canUnlock,
    isFamilyOwner: isFamilyOwner,
  );

  @override
  Future<String> childWorkspaceToken(String id) async {
    chosenChild = id;
    return 'test-device-token';
  }

  @override
  Future<IdentityActor> activateChildWorkspace(String token, String id) async =>
      (isParent: false, childId: id);

  @override
  Future<IdentityActor> unlockParentWorkspace(String pin) async {
    if (pin != '582741') throw const IdentityFailure('INCORRECT_PIN');
    return (isParent: true, childId: null);
  }

  @override
  void forgetWorkspaceUnlock() {}

  @override
  Future<List<ParentAccessDto>> parentAccessRequests() async =>
      List.of(registrations);

  @override
  Future<void> approveParentAccess(String id) async {
    approvedRequest = id;
    registrations.removeWhere((record) => record.id == id);
  }

  @override
  Future<void> signOut() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Session extends IdentitySession {
  _Session() : this._(_Repository());

  _Session._(this.repository) : super(() async => repository);
  @override
  final _Repository repository;
  @override
  bool get connected => true;
}

class _Worksheet implements MaterialRepository {
  final confirmations = <String>[];
  final sheet = const SchoolMaterial(
    id: 'worksheet',
    name: 'Worksheet.pdf',
    state: 'review',
    version: 1,
    revision: 1,
  );
  @override
  Future<SchoolMaterial> submitCapture(
    String child,
    String session,
    String kind,
    Uint8List bytes, {
    String mime = 'image/png',
    String? name,
  }) async => sheet;
  @override
  Future<SchoolReview> readCapture(
    String child,
    String session,
    String id,
  ) async => SchoolReview(
    material: sheet,
    pages: const [
      SchoolPage(
        number: 1,
        text: '晴天',
        method: 'manual',
        kind: 'question',
        region: [0, 0, 1, 1],
      ),
    ],
  );
  @override
  Future<SchoolMaterial> confirmCapture(
    String child,
    String session,
    SchoolReview review,
    String value, {
    int? page,
  }) async {
    confirmations.add(value);
    return sheet.copyWith(version: 2, revision: 2, confirmed: 2);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CharacterFixture implements StrokeRepository {
  _CharacterFixture(this.sunny);
  final StrokeOrder sunny;
  @override
  Future<StrokeOrder?> read(String character) async => sunny;
  @override
  Future<List<CharacterMatch>> find(String query, String language) async {
    expect(query, '晴天');
    final reading = language == 'yue' ? 'cing4' : 'qíng';
    return [
      (character: '晴', reading: reading, example: '晴天'),
      (character: '情', reading: reading, example: '心情'),
    ];
  }
}

class _LookupSpeech implements LocalSpeech {
  String? heardLocale;
  @override
  Future<bool> available(String locale) async => true;
  @override
  Future<String> listen(String locale, int millis) async {
    expect(millis, inInclusiveRange(1, 5000));
    heardLocale = locale;
    return '晴天';
  }

  @override
  void cancel() {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TutorFiles extends MaterialFilePicker {
  @override
  Future<List<MaterialFile>> chooseTutorSources(
    int count,
    int bytes, {
    required bool photos,
  }) async => photos
      ? [
          (
            name: 'Homework.png',
            mime: 'image/png',
            bytes: raster.encodePng(raster.Image(width: 4, height: 4)),
          ),
        ]
      : [
          (
            name: 'Worksheet.pdf',
            mime: 'application/pdf',
            bytes: Uint8List.fromList([1, 2, 3]),
          ),
        ];
}

class _Privacy implements PrivacyRepository {
  _Privacy({this.automaticCleanup = false});
  final bool automaticCleanup;
  String? deletion;

  @override
  Future<RetentionPreferences> preferences(String child) async =>
      RetentionPreferences(
        captureDays: 30,
        transcriptDays: 90,
        version: 0,
        automaticCleanup: automaticCleanup,
      );

  @override
  Future<DeletionReceipt> deleteChild(String child, String confirmation) async {
    deletion = confirmation;
    return const DeletionReceipt(
      state: 'queued',
      deletedAt: '2026-11-27T00:00:00Z',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FamilyAccess implements FamilyAccessRepository {
  CreateFamilyInviteDto? request;
  String? cancelled;
  final link = Uri.parse('https://example.test/#/identity?invite=synthetic');

  @override
  Future<FamilyAccessDto> overview() async => FamilyAccessDto(
    parents: const [],
    invitations: [
      if (request case final created? when cancelled == null)
        FamilyInviteDto(
          id: 'invite',
          email: created.email,
          children: created.children,
          expiresAt: DateTime.utc(2026, 12, 8),
        ),
    ],
  );

  @override
  Future<Uri> invite(CreateFamilyInviteDto body) async {
    request = body;
    return link;
  }

  @override
  Future<void> cancel(String id) async => cancelled = id;

  @override
  Future<void> update(String id, UpdateFamilyGrantsDto body) async {}

  @override
  Future<void> revoke(String id) async {}
}

class _Tasks implements TaskRepository, LearningRepository {
  final previews = <PassagePreview>[];
  @override
  Future<Uint8List> previewPassageAudio(PassagePreview body) async {
    previews.add(body);
    return Uint8List(44);
  }

  String? savedDraft;
  bool failDraft = false;
  @override
  Future<void> saveAnswerDraft(
    String child,
    String exercise,
    String answer,
  ) async {
    if (failDraft) throw const IdentityFailure("OFFLINE");
    savedDraft = answer;
  }

  List<PracticeExercise> reviewCards = [];
  List<ReviewAnswer>? submittedReviews;
  Future<void>? reviewDelay;
  @override
  Future<List<PracticeExercise>> openReviews(
    String child,
    String language,
  ) async => reviewCards;
  @override
  Future<List<PracticeResult>> submitReviews(
    String child,
    List<ReviewAnswer> answers,
  ) async {
    submittedReviews = answers;
    await reviewDelay;
    return [
      const PracticeResult(
        outcome: PracticeOutcome.correct,
        responseMode: 'typed',
        attemptKind: 'independent',
      ),
      const PracticeResult(
        outcome: PracticeOutcome.incorrect,
        responseMode: 'typed',
        attemptKind: 'independent',
      ),
    ];
  }

  HouseholdTask? current;
  AssignedTask? assignment;
  TaskAssignment? lastAssignment;
  bool submitted = false;
  Future<List<AssignedTask>>? assignmentResponse;
  Future<HouseholdTask> Function(TaskDraft)? draftResponse;
  Future<List<String>> Function(DictationReferenceRequest)? readWordsResponse;
  ExerciseDraftJob? generation;
  ExerciseDraftRetry? lastRetry;

  @override
  Future<List<HouseholdTask>> tasks() async => [
    if (current case final task?)
      if (assignment case final active? when active.taskId == task.id)
        task.copyWith(assignedChildIds: [active.childId])
      else
        task,
  ];

  @override
  Future<List<String>> readWords(DictationReferenceRequest request) =>
      readWordsResponse!(request);

  @override
  Future<List<AssignedTask>> childTasks(String child) async {
    if (assignmentResponse case final response?) return response;
    return assignment?.childId == child ? [?assignment] : [];
  }

  List<String> words = ['rain', 'wind'];
  DictationSetup? passageSetup;
  final setupRequests = <bool>[];

  @override
  Future<DictationSetup> dictationSetup(
    String child,
    String assignment, {
    bool includeWords = true,
  }) async {
    setupRequests.add(includeWords);
    final setup =
        passageSetup ?? DictationSetup(words: words, total: words.length);
    return includeWords ? setup : setup.copyWith(words: []);
  }

  @override
  Future<DictationTurn> start(
    String child,
    String id,
    StartDictation body,
  ) async => DictationTurn(
    id: 'dictation-run',
    mode: body.mode,
    voice: 'en',
    position: 0,
    total: 2,
    repetitions: body.repetitions,
    pauseSeconds: 6,
    word: body.mode == 'learn' ? 'rain' : null,
    finished: false,
  );

  @override
  Future<DictationTurn> selectWord(
    String child,
    String assignment,
    String run,
    int position,
  ) async {
    final turn = await start(
      child,
      assignment,
      const StartDictation(mode: 'learn'),
    );
    return turn.copyWith(position: position, word: ['rain', 'wind'][position]);
  }

  @override
  Future<ExerciseDraftJobs> draftJobs() async =>
      ExerciseDraftJobs(jobs: [?generation]);

  @override
  Future<ExerciseDraftJob> queueDraft(TaskDraft request) async {
    final draft = await _draft(request);
    current = draft;
    return generation = ExerciseDraftJob(
      id: 'generation',
      taskId: draft.id,
      subject: draft.subject,
      state: 'complete',
      version: 1,
      requested: draft.questions.length,
      saved: draft.questions.length,
      canRetry: false,
      notify: false,
    );
  }

  @override
  Future<ExerciseDraftJob> retryDraft(
    String job,
    ExerciseDraftRetry value,
  ) async {
    expect(job, generation?.id);
    lastRetry = value;
    return generation = generation!.copyWith(
      state: 'queued',
      version: value.version + 1,
      canRetry: false,
    );
  }

  Future<HouseholdTask> _draft(TaskDraft request) async {
    if (draftResponse case final generate?) {
      return generate(request);
    }
    expect(request.prompt, 'Practise adding two-digit prices in a market.');
    expect(request.subject, 'math');
    expect(request.grade, 4);
    expect(request.counts, {'numeric_answer': 10});
    return HouseholdTask(
      id: 'library-set',
      title: 'Sample addition',
      kind: 'practice',
      subject: 'math',
      language: request.language,
      version: 1,
      reviewed: false,
      questions: const [
        PracticeQuestionDraft(
          format: 'numeric_answer',
          primarySkill: 'Add two-digit numbers',
          calculation: PracticeCalculation(
            operation: 'add',
            operands: [38, 47],
          ),
        ),
      ],
    );
  }

  @override
  Future<HouseholdTask> save(HouseholdTask task) async =>
      current = task.copyWith(reviewed: true, version: 2);

  @override
  Future<List<AssignedTask>> assign(String task, TaskAssignment body) async {
    expect(task, 'library-set');
    expect(body.version, 2);
    expect(body.children, ['child']);
    lastAssignment = body;
    final saved = AssignedTask(
      id: 'assignment',
      taskId: task,
      taskVersion: body.version,
      childId: body.children.single,
      kind: 'practice',
      subject: 'math',
      title: current!.title,
      practiceId: 'private-set',
      dueOn: body.dueOn,
    );
    assignment = saved;
    return [saved];
  }

  @override
  Future<AssignedTask> editAssignment(
    AssignedTask current,
    AssignmentEdit edit,
  ) async {
    expect((current.taskId, current.id), ('library-set', 'assignment'));
    return assignment = assignment!.copyWith(
      childId: edit.childId,
      dueOn: edit.dueOn,
    );
  }

  @override
  Future<void> unassign(String task, String id) async {
    expect((task, id), ('library-set', 'assignment'));
    assignment = null;
  }

  @override
  Future<PracticeExercise> openAssigned(
    String child,
    AssignedSet assignment, {
    int? position,
  }) async {
    expect(
      (child, assignment.id, assignment.version),
      ('child', 'private-set', 1),
    );
    return PracticeExercise(
      question: submitted
          ? null
          : const PracticeQuestion(
              id: 'addition',
              prompt: '38 + 47 = ?',
              format: AnswerFormat.number,
              hasHint: false,
            ),
      id: submitted ? null : 'exercise',
      assisted: false,
      completed: submitted ? 1 : 0,
      total: 1,
      dictationRound: null,
      exam: null,
    );
  }

  @override
  Future<PracticeResult> submitPractice(
    String child,
    String exercise,
    String answer, {
    PracticeResponseMode mode = PracticeResponseMode.typed,
  }) async {
    expect((child, exercise, answer), ('child', 'exercise', '86'));
    submitted = true;
    return const PracticeResult(
      outcome: PracticeOutcome.incorrect,
      responseMode: 'typed',
      attemptKind: 'independent',
    );
  }

  @override
  Future<List<String>> practiceSolution(
    String child,
    String exercise,
    String language,
  ) async {
    expect(submitted, isTrue);
    return ['85'];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SourcePicker extends MaterialFilePicker {
  @override
  Future<List<MaterialFile>> chooseExerciseSources(
    int count,
    int bytes,
  ) async => [
    (
      name: 'Synthetic worksheet.txt',
      mime: 'text/plain',
      bytes: Uint8List.fromList('Length and width'.codeUnits),
    ),
    (
      name: 'Remove this.txt',
      mime: 'text/plain',
      bytes: Uint8List.fromList('A separate reference'.codeUnits),
    ),
  ];
}

class _DictationPhotoPicker extends MaterialFilePicker {
  _DictationPhotoPicker() {
    final image = raster.Image(width: 160, height: 100);
    raster.fill(image, color: raster.ColorRgb8(250, 250, 250));
    raster.fillRect(
      image,
      x1: 0,
      y1: 0,
      x2: 25,
      y2: 99,
      color: raster.ColorRgb8(245, 0, 0),
    );
    photo = (
      name: 'Page.png',
      mime: 'image/png',
      bytes: raster.encodePng(image),
    );
  }

  late final MaterialFile photo;

  @override
  Future<List<MaterialFile>> choosePhotos(int count, int bytes) async => [
    photo,
  ];

  @override
  Future<MaterialFile?> captureExerciseSource({required int limit}) async =>
      photo;
}

Future<ProviderContainer> _pumpApp(
  WidgetTester tester,
  _Session session, {
  double width = 390,
  double textScale = 1,
  bool settle = true,
  _Privacy? privacy,
  _Tasks? tasks,
  _FamilyAccess? access,
  MaterialFilePicker? sourcePicker,
  MaterialRepository? worksheet,
  LocalSpeech? speech,
  StrokeRepository? strokes,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 944);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(session.dispose);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (worksheet != null)
          materialRepositoryProvider.overrideWith((_) async => worksheet),
        if (speech != null) lookupSpeechProvider.overrideWithValue(speech),
        if (strokes != null)
          strokeRepositoryProvider.overrideWithValue(strokes),
        if (sourcePicker != null)
          materialFilePickerProvider.overrideWithValue(sourcePicker),
        identitySessionProvider.overrideWithValue(session),
        taskRepositoryProvider.overrideWith((_) async => tasks ?? _Tasks()),
        if (access != null)
          familyAccessRepositoryProvider.overrideWith((_) async => access),
        familyRepositoryProvider.overrideWith((_) async => session.repository),
        tutorRepositoryProvider.overrideWith((_) async => session.repository),
        progressRepositoryProvider.overrideWith(
          (_) async => session.repository,
        ),
        privacyRepositoryProvider.overrideWith(
          (_) async => privacy ?? _Privacy(),
        ),
        if (tasks != null)
          learningRepositoryProvider.overrideWith((_) async => tasks),
      ],
      child: const AiTutorApp(),
    ),
  );
  if (settle) await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(AiTutorApp)),
    listen: false,
  );
}

class _EnglishTasks extends _Tasks {
  @override
  Future<List<ScannedRow>> readPaper(DictationReferenceRequest value) async {
    expect(value.words, isEmpty);
    expect(value.paperRows, 2);
    expect(value.attachments.single.mime, 'image/jpeg');
    return const [
      ScannedRow(number: 2, status: 'crossed_out', response: 'bote'),
    ];
  }

  int retries = 0;

  @override
  Future<HouseholdTask> retryAudio(HouseholdTask task) async {
    retries++;
    return current = task.copyWith(
      audioIssues: [],
      audioReady: task.audioTotal,
    );
  }

  bool offline = false;
  bool failPaper = false;

  @override
  Future<ExercisePrompt> exercisePrompt(TaskDraft draft) async {
    expect(draft.sentencePractice, isTrue);
    final payload = draft.toJson();
    expect(payload['sentence_practice'], true);
    expect(payload['counts'], {'short_answer': greaterThan(0)});
    expect(payload.containsKey('attachments'), isFalse);
    expect(payload.containsKey('notification'), isFalse);
    return const ExercisePrompt(text: 'Return a JSON object for review.');
  }

  @override
  Future<HouseholdTask> importExercise(DraftImport body) async {
    if (body.response != '{"title":"Past tense"}') {
      throw const IdentityFailure('PRACTICE_INVALID_QUESTIONS');
    }
    return const HouseholdTask(
      title: 'Past tense',
      kind: 'practice',
      subject: 'english',
      englishPack: 'custom',
      sentences: [
        SentenceQuestion(
          prompt: 'Ask when Ben ran.',
          answer: 'When did Ben run?',
        ),
        SentenceQuestion(
          prompt: 'Make this negative. We ran.',
          answer: 'We did not run.',
        ),
      ],
    );
  }

  final calls = <EnglishAction>[];
  EnglishPaper? paper;
  EnglishCorrection? correction;
  EnglishTurn turn = const EnglishTurn(
    promptId: 'opaque',
    revision: 1,
    position: 1,
    total: 2,
    stage: 'ready',
    modality: 'spelling',
    context: 'word',
    prompt: '',
    audio: true,
  );
  @override
  Future<EnglishTurn> english(
    String child,
    String assignment,
    EnglishAction body,
  ) async {
    calls.add(body);
    if (offline) throw const IdentityFailure('IDENTITY_UNAVAILABLE');
    if (body.action == 'open') return turn;
    if (body.action == 'previous') {
      return turn.copyWith(
        promptId: 'old',
        position: body.reviewPosition!,
        stage: 'feedback',
        status: 'miss',
        original: 'bote',
        target: 'boat',
      );
    }
    final writing = turn.modality == 'sentence';
    final letters = turn.context == 'letters';
    return turn = turn.copyWith(
      revision: turn.revision + 1,
      stage: switch (body.action) {
        'pause' => turn.stage,
        'submit' when writing => 'cops',
        'revise' => 'revised',
        'next' => 'done',
        _ => 'feedback',
      },
      original: turn.original ?? body.response,
      checked: body.action == 'check' ? body.response : null,
      revised: body.action == 'revise' ? body.response : null,
      status: switch (body.action) {
        'unknown' => 'unknown',
        'submit' when writing => null,
        'submit' when letters && body.response == 'ai' => 'correct',
        'submit' => 'miss',
        _ => 'correct',
      },
      gapResults: turn.gaps == 2 ? ['miss', 'correct'] : [],
      target: turn.gaps == 2
          ? 'painted\nboat'
          : writing
          ? (body.action == 'check' ? 'We go home.' : null)
          : letters
          ? 'painted'
          : 'game',
      hint: !writing && body.action == 'submit'
          ? 'Look for a_e in this word.'
          : null,
      highlight: writing ? [] : [3],
    );
  }

  @override
  Future<void> englishPaper(String child, EnglishPaper body) async {
    if (failPaper) throw const IdentityFailure('IDENTITY_UNAVAILABLE');
    paper = body;
  }

  @override
  Future<void> englishCorrect(
    String child,
    String prompt,
    EnglishCorrection body,
  ) async {
    correction = body;
  }

  @override
  Future<HouseholdTask> save(HouseholdTask task) =>
      super.save(task.copyWith(id: 'library-set'));
  @override
  Future<List<EnglishRecord>> englishHistory(String child) async => [
    const EnglishRecord(
      promptId: 'sentence',
      revision: 1,
      day: '2026-12-20',
      target: 'Where did they go?',
      targetId: 'question',
      modality: 'sentence',
      context: 'write',
      source: 'app',
      original: 'Private response',
      status: 'miss',
      independent: true,
      held: false,
      delayed: false,
      support: [],
      plays: 0,
      checks: [],
      judgement: {'status': 'miss'},
      word: EnglishCounts(
        state: 'learning',
        attempts: 1,
        correct: 0,
        practice: 0,
        days: 1,
        items: 1,
        delayed: 0,
      ),
    ),
    EnglishRecord(
      promptId: 'word',
      revision: 2,
      day: '2026-12-19',
      target: 'game',
      targetId: 'w',
      skill: 'spell.a_e',
      modality: 'spelling',
      context: 'word',
      source: 'app',
      original: 'gam',
      revised: 'game',
      status: 'miss',
      independent: true,
      held: false,
      delayed: false,
      support: ['revision'],
      plays: 1,
      checks: [],
      judgement: {'status': 'miss'},
      revisionGrade: {'status': 'correct'},
      word: const EnglishCounts(
        state: 'learning',
        attempts: 1,
        correct: 0,
        practice: 0,
        days: 1,
        items: 1,
        delayed: 0,
      ),
      suggestion: 'gate',
    ),
    const EnglishRecord(
      promptId: 'paper',
      revision: 4,
      day: '2026-12-18',
      target: 'lamp',
      targetId: 'l',
      skill: 'spell.mp',
      modality: 'spelling',
      context: 'word',
      source: 'paper',
      status: 'pending',
      independent: false,
      held: false,
      delayed: false,
      support: ['parent'],
      plays: 0,
      checks: [],
      judgement: {'status': 'pending'},
      word: EnglishCounts(
        state: 'unknown',
        attempts: 0,
        correct: 0,
        practice: 1,
        days: 0,
        items: 0,
        delayed: 0,
      ),
    ),
    const EnglishRecord(
      promptId: 'passage',
      revision: 5,
      day: '2026-12-20',
      target: 'A game.',
      targetId: 'passage',
      modality: 'spelling',
      context: 'sentence',
      source: 'app',
      original: 'A game.',
      status: 'correct',
      independent: true,
      held: false,
      delayed: false,
      support: [],
      plays: 1,
      checks: [],
      judgement: {
        'words': [
          {
            'word': 'game',
            'target_id': 'w',
            'status': 'correct',
            'independent': true,
            'counts': {
              'state': 'check_again',
              'correct': 1,
              'attempts': 2,
              'practice': 0,
            },
          },
        ],
      },
      word: EnglishCounts(
        state: 'learning',
        attempts: 1,
        correct: 1,
        practice: 0,
        days: 1,
        items: 1,
        delayed: 0,
      ),
    ),
  ];
}

void main() {
  testWidgets(
    'Today shows every matching assignment without expanding groups',
    (tester) async {
      final session = _Session()..signedIn((isParent: false, childId: 'child'));
      final tasks = _Tasks()
        ..assignmentResponse = Future.value([
          for (var i = 0; i < 6; i++)
            AssignedTask(
              id: 'a$i',
              taskId: 't$i',
              taskVersion: 1,
              childId: 'child',
              kind: 'dictation',
              subject: 'english',
              title: 'List $i',
              dueOn: familyToday(),
              completedAt: i == 5 ? DateTime.utc(2026) : null,
            ),
        ]);
      await _pumpApp(tester, session, tasks: tasks, width: 320);
      for (var i = 0; i < 6; i++) {
        expect(find.text('List $i'), findsOneWidget);
      }
    },
  );

  testWidgets('A single retry covers failed voices across dictation entries', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: true, childId: null));
    session.repository.profiles.add(
      const Child(id: 'child', alias: 'Sam', grade: 4),
    );
    final tasks = _EnglishTasks()
      ..current = const HouseholdTask(
        id: 'list',
        title: 'School words',
        kind: 'dictation',
        subject: 'english',
        patterns: true,
        words: ['garden', 'quasar'],
        version: 1,
        audioTotal: 4,
        audioReady: 2,
        audioIssues: [
          AudioIssue(position: 0, voice: 'en'),
          AudioIssue(position: 1, voice: 'uk'),
        ],
      );
    final scope = await _pumpApp(tester, session, tasks: tasks, width: 320);
    scope.read(appRouterProvider).go('/library');
    await tester.pumpAndSettle();
    await tester.tap(find.text('School words'));
    await tester.pumpAndSettle();
    final retry = find.text('Retry all audio');
    expect(retry, findsOneWidget);
    expect(find.byIcon(Icons.volume_off_outlined), findsNWidgets(2));
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(tasks.retries, 1);
    expect(retry, findsNothing);
  });

  testWidgets(
    'Sentence history starts a fresh AI brief without the child response',
    (tester) async {
      final session = _Session()..signedIn((isParent: true, childId: null));
      session.repository.profiles.add(
        const Child(id: 'child', alias: 'Sam', grade: 4),
      );
      await _pumpApp(tester, session, tasks: _EnglishTasks());
      for (final label in [
        'English history',
        'Sentences',
        'Where did they go?',
        'Create similar exercises',
      ]) {
        final item = find.text(label).last;
        await tester.ensureVisible(item);
        await tester.pumpAndSettle();
        await tester.tap(item);
        await tester.pumpAndSettle();
      }
      expect(
        tester
            .widget<FilterChip>(
              find.widgetWithText(FilterChip, 'Sentence practice'),
            )
            .selected,
        isTrue,
      );
      expect(find.textContaining('Where did they go?'), findsOneWidget);
      expect(find.textContaining('Private response'), findsNothing);
    },
  );

  testWidgets(
    'Word review groups standalone words and keeps sentence context',
    (tester) async {
      final previous = SharedPreferencesAsyncPlatform.instance;
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      addTearDown(() => SharedPreferencesAsyncPlatform.instance = previous);
      final session = _Session()..signedIn((isParent: false, childId: 'child'));
      final tasks = _EnglishTasks()
        ..words = ['rain', 'The wind blows.', 'snow']
        ..assignment = const AssignedTask(
          id: 'english',
          taskId: 'list',
          taskVersion: 1,
          childId: 'child',
          kind: 'dictation',
          subject: 'english',
          title: 'Weather words',
        );
      await _pumpApp(tester, session, tasks: tasks, width: 320);
      await tester.tap(find.text('Weather words'));
      await tester.pumpAndSettle();
      final open = find.text('Pick words to review');
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      final cards = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(Panel),
      );
      expect(cards, findsNWidgets(2));
      Finder chip(Finder card, String word) => find.descendant(
        of: card,
        matching: find.widgetWithText(FilterChip, word),
      );
      final rain = chip(cards.first, 'rain');
      final snow = chip(cards.first, 'snow');
      final wind = chip(cards.last, 'wind');
      expect(
        find.descendant(of: cards.last, matching: find.text('The wind blows.')),
        findsOneWidget,
      );
      for (final word in [snow, rain, wind]) {
        await tester.ensureVisible(word);
        await tester.tap(word);
        await tester.pumpAndSettle();
      }
      expect(find.text('rain · wind · snow'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(find.text('rain · wind · snow'), findsOneWidget);
      expect(tester.widget<FilterChip>(snow).selected, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Scanned papers require review before saving a crossed-out answer',
    (tester) async {
      final session = _Session()..signedIn((isParent: true, childId: null));
      session.repository.profiles.add(
        const Child(id: 'child', alias: 'Sam', grade: 5),
      );
      final tasks = _EnglishTasks()
        ..assignment = const AssignedTask(
          id: 'paper',
          taskId: 'script',
          taskVersion: 1,
          childId: 'child',
          kind: 'dictation',
          subject: 'english',
          title: 'Our story',
          paperChunks: ['boat', 'boat'],
        );
      await _pumpApp(
        tester,
        session,
        tasks: tasks,
        sourcePicker: _DictationPhotoPicker(),
      );
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> waitFor(Finder finder) async {
        for (var i = 0; i < 60 && finder.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 40));
        }
        await tester.pump(const Duration(milliseconds: 400));
        expect(finder, findsOneWidget);
      }

      await tap(find.text('English history'));
      await tap(find.text('Add paper or reading results'));
      await tap(find.text('English passage · Our story'));
      await tester.tap(find.text('Scan answer sheet'));
      await waitFor(find.text('Use crop'));
      await tester.tap(find.text('Use crop'));
      await waitFor(find.textContaining('Row not detected'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Crossed out'), findsOneWidget);
      await tester.drag(
        find.textContaining('Row not detected'),
        const Offset(0, -520),
      );
      await tester.pumpAndSettle();
      await tap(find.text('Review matches'));
      final save = find.widgetWithText(FilledButton, 'Confirm and save');
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      expect(tasks.paper, isNull);
      await tap(find.textContaining('I checked the matches'));
      await tap(save);
      expect(tasks.paper!.rows.first.status, 'unattempted');
      expect(tasks.paper!.rows.last.response, 'bote');
    },
  );

  testWidgets('Passage paper marking keeps the assigned order', (tester) async {
    final session = _Session()..signedIn((isParent: true, childId: null));
    session.repository.profiles.add(
      const Child(id: 'child', alias: 'Sam', grade: 5),
    );
    final tasks = _EnglishTasks()
      ..assignment = const AssignedTask(
        id: 'paper',
        taskId: 'script',
        taskVersion: 1,
        childId: 'child',
        kind: 'dictation',
        subject: 'english',
        title: 'Our story',
        paperChunks: ['A boat.'],
      );
    await _pumpApp(tester, session, tasks: tasks);
    Future<void> tap(String label) async {
      final finder = find.text(label);
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap('English history');
    await tap('Add paper or reading results');
    await tap('English passage · Our story');
    expect(
      tester.widget<TextField>(find.byType(TextField).first).readOnly,
      isTrue,
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'A bot.');
    final mark = find.byKey(const ValueKey('school-mark'));
    await tester.enterText(mark, '101');
    await tester.pumpAndSettle();
    expect(find.text('Enter a percentage from 0 to 100.'), findsOneWidget);
    await tester.enterText(mark, '87.5');
    await tap('Review matches');
    expect(tasks.paper, isNull);
    await tap('Confirm and save');
    expect(tasks.paper!.assignmentId, 'paper');
    expect(tasks.paper!.schoolPercent, 87.5);
    expect(tasks.paper!.rows.single.target, 'A boat.');
  });

  testWidgets('Passage stage opens from Today in typed practice', (
    tester,
  ) async {
    final previous = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = previous);
    final session = _Session()..signedIn((isParent: false, childId: 'child'));
    final tasks = _EnglishTasks()
      ..passageSetup = const DictationSetup(
        total: 2,
        words: ['Mia painted', 'a boat.'],
        passage: PassageScript(start: 'sentence', repetitions: 3, rate: 0.6),
        stages: ['checkup', 'letters', 'phrase', 'sentence', 'passage'],
      )
      ..assignment = const AssignedTask(
        id: 'english',
        taskId: 'script',
        taskVersion: 1,
        childId: 'child',
        kind: 'dictation',
        subject: 'english',
        title: 'Our story',
        voices: ['uk', 'en'],
      );
    tasks.turn = tasks.turn.copyWith(
      context: 'letters',
      position: 2,
      prompt: 'p__nted',
      readings: 3,
    );
    await _pumpApp(tester, session, tasks: tasks, width: 320);
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Our story'));
    expect(tasks.setupRequests, [false]);
    await tap(find.text('Selected · 2/2'));
    expect(tasks.setupRequests, [false, true]);
    expect(find.text('Mia painted'), findsOneWidget);
    await tap(find.text('Selected · 2/2'));
    await tap(find.widgetWithText(ChoiceChip, 'Practice'));
    await tap(find.text('Type my answers'));
    expect(find.text('Sentences'), findsOneWidget);
    for (final (stage, help) in [
      ('Quick check', 'up to 10 random words'),
      ('Phrases', 'shorter readings separately'),
      ('Sentences', 'each different sentence once'),
      ('English passage', 'including repeats'),
      ('Missing letters', 'missing letters or the whole word'),
    ]) {
      await tap(find.byType(DropdownButtonFormField<String>));
      await tap(find.text(stage).last);
      expect(find.textContaining(help), findsOneWidget);
      expect(
        find.text('Random order'),
        stage == 'Quick check' ? findsNothing : findsOneWidget,
      );
    }
    await tap(find.text('Random order'));
    await tap(find.widgetWithText(FilledButton, 'Start practice'));
    expect(tasks.calls.single.practiceStage, 'letters');
    expect(tasks.calls.single.randomOrder, isTrue);
    expect(tasks.calls.single.readings, 3);
    expect(find.text('p__nted'), findsOneWidget);
    final input = find.byType(TextField);
    expect(
      tester.widget<TextField>(input).textInputAction,
      TextInputAction.done,
    );
    await tester.enterText(input, 'ai');
    await tap(find.text('Previous question'));
    expect(tasks.calls.last.reviewPosition, 1);
    expect(find.text('bote'), findsOneWidget);
    await tap(find.text('Back to practice'));
    expect(tester.widget<TextField>(input).controller!.text, 'ai');
    await tester.showKeyboard(input);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tasks.calls.last.action, 'submit');
    expect(tasks.calls.last.response, 'ai');
    expect(find.text('Correct'), findsOneWidget);
    expect(find.text('Your answer'), findsOneWidget);
    expect(find.text('ai'), findsOneWidget);
    expect(find.text('Correct answer'), findsOneWidget);
    expect(find.text('painted', findRichText: true), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tap(find.widgetWithText(TextButton, 'Settings'));
    await tap(find.text('US English'));
    await tap(find.byTooltip('Increase Plays per word'));
    await tap(find.text('Save'));
    await tap(find.text('Pause'));
    if (find.text('Type my answers').evaluate().isEmpty) {
      await tap(find.text('Our story'));
    }
    expect(find.text('Missing letters'), findsOneWidget);
    expect(
      tester
          .widget<SwitchListTile>(
            find.widgetWithText(SwitchListTile, 'Random order'),
          )
          .value,
      isTrue,
    );
    expect(find.text('4'), findsOneWidget);
    expect(find.textContaining('US English'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Unknown accepts only a nonblank correction by button or Enter', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: false, childId: 'child'));
    final tasks = _EnglishTasks();
    final scope = await _pumpApp(tester, session, tasks: tasks);
    scope.read(appRouterProvider).push('/today/practice?english=a');
    await tester.pumpAndSettle();
    await tester.tap(find.text('I don’t know'));
    await tester.pumpAndSettle();
    expect(tasks.calls.last.action, 'unknown');
    expect(find.text('Correct answer'), findsOneWidget);
    final retry = find.widgetWithText(OutlinedButton, 'Try once more');
    expect(tester.widget<OutlinedButton>(retry).onPressed, isNull);
    final input = find.byType(TextField);
    await tester.enterText(input, '  ');
    await tester.pump();
    expect(tester.widget<OutlinedButton>(retry).onPressed, isNull);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tasks.calls, hasLength(2));
    await tester.enterText(input, 'game');
    await tester.pump();
    expect(tester.widget<OutlinedButton>(retry).onPressed, isNotNull);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tasks.calls.last.action, 'revise');
    expect(tasks.calls.last.response, 'game');
    expect(find.text('Correct'), findsOneWidget);
    expect(find.text('Correction'), findsOneWidget);
  });

  testWidgets('Typed practice keeps selections, voice and playback controls', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: false, childId: 'child'));
    final tasks = _EnglishTasks()
      ..words = ['rain', 'wind', 'fog', 'snow', 'sky', 'hail', 'ice']
      ..assignment = const AssignedTask(
        id: 'english',
        taskId: 'list',
        taskVersion: 1,
        childId: 'child',
        kind: 'dictation',
        subject: 'english',
        title: 'Weather words',
        voices: ['uk', 'en'],
      );
    await _pumpApp(tester, session, tasks: tasks, width: 320);
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Weather words'));
    final list = find.byTooltip('Word list');
    expect(find.widgetWithText(FilterChip, 'rain'), findsNothing);
    await tap(list);
    expect(find.widgetWithText(FilterChip, 'rain'), findsOneWidget);
    await tap(find.text('Clear selection'));
    await tap(find.widgetWithText(ChoiceChip, 'Practice'));
    await tap(find.text('Type my answers'));
    final start = find.widgetWithText(FilledButton, 'Start practice');
    expect(tester.widget<FilledButton>(start).onPressed, isNull);
    await tap(find.text('Select all'));
    await tap(find.widgetWithText(FilterChip, 'rain'));
    await tap(find.text('Round settings'));
    await tap(find.widgetWithText(ChoiceChip, 'US English'));
    await tap(find.text('Autoplay'));
    await tap(start);
    expect(tasks.calls.single.positions, [1, 2, 3, 4, 5, 6]);
    await tap(find.widgetWithText(TextButton, 'Settings'));
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'US English'))
          .selected,
      isTrue,
    );
    expect(
      tester
          .widget<Switch>(
            find.descendant(
              of: find.byType(Dialog),
              matching: find.byType(Switch),
            ),
          )
          .value,
      isFalse,
    );
    await tap(find.text('Cancel'));
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('M1 typing retries without a key leak and keeps the original', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: false, childId: 'child'));
    final tasks = _EnglishTasks()
      ..assignment = const AssignedTask(
        id: 'english',
        taskId: 'task',
        taskVersion: 1,
        childId: 'child',
        kind: 'dictation',
        subject: 'english',
        title: 'Weather words',
      );
    final scope = await _pumpApp(tester, session, tasks: tasks);
    expect(find.text('Type my answer'), findsNothing);
    expect(find.text('Set up dictation'), findsNothing);
    await tester.tap(find.text('Weather words'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Word list'), findsOneWidget);
    expect(find.text('Show word list'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Practice'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Type my answers'));
    await tester.pumpAndSettle();
    expect(find.text('Round settings'), findsOneWidget);
    expect(find.text('Autoplay'), findsOneWidget);
    expect(find.text('Plays per word'), findsOneWidget);
    final start = find.widgetWithText(FilledButton, 'Start practice');
    await tester.ensureVisible(start);
    await tester.pumpAndSettle();
    await tester.tap(start);
    await tester.pumpAndSettle();
    expect(find.text('Pause'), findsOneWidget);
    expect(tasks.calls.first.positions, [0, 1]);
    expect(find.text('Word 1 of 2'), findsOneWidget);
    expect(find.textContaining('game'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('game')), findsNothing);
    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).autocorrect, isFalse);
    expect(tester.widget<TextField>(field).enableSuggestions, isFalse);
    await tester.enterText(field, 'gam');
    tester.view.viewInsets = const FakeViewPadding(bottom: 310);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    tasks.offline = true;
    await tester.tap(find.text('Check answer'));
    await tester.pumpAndSettle();
    expect(find.text('gam'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.textContaining('game'), findsNothing);
    tasks.offline = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(tasks.calls.last, tasks.calls[1]);
    expect(find.text('Not quite'), findsOneWidget);
    expect(find.text('Your answer'), findsOneWidget);
    expect(find.text('gam'), findsOneWidget);
    expect(find.text('Correct answer'), findsOneWidget);
    expect(find.text('game', findRichText: true), findsOneWidget);
    await tester.enterText(field, 'game');
    await tester.pump();
    final revise = find.widgetWithText(OutlinedButton, 'Try once more');
    await tester.ensureVisible(revise);
    await tester.tap(revise);
    await tester.pumpAndSettle();
    expect(tasks.calls.last.action, 'revise');
    expect(find.textContaining('First answer · gam'), findsOneWidget);
    tester.view.resetViewInsets();
    for (final (width, dark, zh) in [
      (320.0, false, true),
      (768.0, true, false),
      (1440.0, true, true),
    ]) {
      tester.view.physicalSize = Size(width, 844);
      scope.read(displayPreferencesProvider.notifier)
        ..setDark(dark)
        ..setChinese(zh);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets('M2 cloze restores both fields and separates gap feedback', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: false, childId: 'child'));
    final tasks = _EnglishTasks();
    tasks.turn = tasks.turn.copyWith(
      context: 'cloze',
      prompt: 'Mia ___ a ___.',
      audio: false,
      gaps: 2,
      draft: 'painted a\nbo',
      readings: 2,
    );
    final scope = await _pumpApp(tester, session, tasks: tasks, width: 320);
    scope.read(appRouterProvider).push('/today/practice?english=a');
    await tester.pumpAndSettle();
    expect(find.text('painted a'), findsOneWidget);
    expect(find.text('bo'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'boat');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tasks.calls.last.response, 'painted a\nboat');
    expect(find.text('Missing word 1 · Not quite'), findsOneWidget);
    expect(find.text('Missing word 2 · Correct'), findsOneWidget);
    expect(find.text('Correct answer · painted'), findsOneWidget);
    for (final width in [320.0, 768.0, 1440.0]) {
      tester.view.physicalSize = Size(width, 844);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets('M2 history filters spelling and sentence records by word', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: true, childId: null));
    session.repository.profiles.add(
      const Child(id: 'child', alias: 'Sam', grade: 5),
    );
    await _pumpApp(tester, session, tasks: _EnglishTasks(), width: 320);
    for (final label in ['English history', 'A game.', 'game · Correct']) {
      final item = find.text(label);
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
    }
    expect(find.widgetWithText(InputChip, 'game'), findsOneWidget);
    expect(find.text('lamp'), findsNothing);
    expect(find.textContaining('First answer · gam'), findsOneWidget);
    expect(find.textContaining('First answer · A game.'), findsOneWidget);
  });
  testWidgets('M1 writing keeps feedback hidden through COPS and pauses', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: false, childId: 'child'));
    final tasks = _EnglishTasks()
      ..turn = const EnglishTurn(
        promptId: 'q',
        revision: 2,
        position: 3,
        total: 4,
        stage: 'ready',
        modality: 'sentence',
        context: 'write',
        prompt: 'Write a sentence about going home.',
      );
    final scope = await _pumpApp(tester, session, tasks: tasks);
    scope.read(appRouterProvider).push('/today/practice?english=a');
    await tester.pumpAndSettle();
    final input = find.byType(TextField);
    await tester.enterText(input, 'we go home');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check my writing'));
    await tester.pumpAndSettle();
    expect(find.text('Correct'), findsNothing);
    expect(find.text('We go home.'), findsNothing);
    await tester.tap(find.text('Capitals'));
    await tester.enterText(input, 'We go home.');
    await tester.tap(find.text('Check answer'));
    await tester.pumpAndSettle();
    expect(tasks.calls.last.checks, ['capitals']);
    expect(find.text('Correct'), findsOneWidget);
    await tester.tap(find.text('Pause'));
    await tester.pumpAndSettle();
    expect(tasks.calls.last.action, 'pause');
    expect(find.text('Today'), findsWidgets);
  });
  testWidgets(
    'M1 parent reviews internal AI questions, previews paper rows and corrects transcription',
    (tester) async {
      final session = _Session()..signedIn((isParent: true, childId: null));
      session.repository.profiles.add(
        const Child(id: 'child', alias: 'Sam', grade: 5),
      );
      final tasks = _EnglishTasks();
      final scope = await _pumpApp(tester, session, tasks: tasks);
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.text('English history'));
      await tap(find.widgetWithText(ChoiceChip, 'Sentences'));
      expect(find.text('Add paper or reading results'), findsNothing);
      await tap(find.widgetWithText(ChoiceChip, 'Spelling'));
      await tap(find.text('game'));
      expect(find.textContaining('First answer'), findsOneWidget);
      await tap(find.text('game'));
      await tap(find.text('lamp'));
      await tap(find.text('Correct record'));
      await tester.enterText(find.byType(TextField).first, 'lap');
      await tester.enterText(find.byType(TextField).last, 'Checked the page');
      await tap(find.widgetWithText(FilledButton, 'Save'));
      expect(tasks.correction?.revision, 4);
      await tap(find.text('Add paper or reading results'));
      await tester.enterText(find.byType(TextFormField).first, 'lamp');
      await tester.enterText(find.byType(TextFormField).last, 'lap');
      await tap(find.text('Review matches'));
      expect(tasks.paper, isNull);
      tasks.failPaper = true;
      await tap(find.text('Confirm and save'));
      expect(find.text('lap'), findsOneWidget);
      tasks.failPaper = false;
      await tap(find.text('Confirm and save'));
      expect(tasks.paper!.rows.single.response, 'lap');
      Navigator.of(tester.element(find.text('Add paper or reading results')))
          .pop();
      await tester.pumpAndSettle();
      scope.read(appRouterProvider).go('/library');
      await tester.pumpAndSettle();
      expect(find.text('Sentence practice'), findsNothing);
      await tap(find.byTooltip('Create exercises'));
      await tap(find.widgetWithText(ChoiceChip, 'English').first);
      await tap(find.widgetWithText(FilterChip, 'Sentence practice'));
      tasks.draftResponse = (draft) async {
        expect(draft.sentencePractice, isTrue);
        expect(draft.counts, {'short_answer': 10});
        expect(draft.subject, 'english');
        expect(draft.language, 'en');
        return const HouseholdTask(
          id: 'library-set',
          version: 1,
          reviewed: false,
          title: 'Where questions',
          kind: 'practice',
          subject: 'english',
          englishPack: 'custom',
          sentences: [
            SentenceQuestion(
              prompt: 'Ask where May went.',
              answer: 'Where did May go?',
            ),
          ],
        );
      };
      await tester.enterText(
        find.byKey(const ValueKey('exercise-prompt')),
        'Practise asking where.',
      );
      await tester.pumpAndSettle();
      await tap(find.text('Generate exercises'));
      expect(tasks.current!.reviewed, isFalse);
      await tap(find.text('Where questions'));
      expect(find.text('Add question'), findsNothing);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Question'),
        'Ask where Jo went.',
      );
      await tester.pump();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Correct answer'),
        'Where did Jo go?',
      );
      await tester.pumpAndSettle();
      await tap(find.byTooltip('Save'));
      expect(tasks.current!.sentences.single.answer, 'Where did Jo go?');
      await tap(find.text('Assign'));
      await tap(find.widgetWithText(FilterChip, 'Sam'));
      await tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.widgetWithText(FilledButton, 'Assign'),
        ),
      );
      expect(tasks.current?.englishPack, 'custom');
      expect(tasks.lastAssignment?.children, ['child']);
      expect(find.text('Assigned to Sam'), findsOneWidget);
      expect(find.text('Assign'), findsNothing);
    },
  );

  testWidgets('M1 custom questions survive navigation, saving and reopening', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: true, childId: null));
    final tasks = _EnglishTasks();
    final scope = await _pumpApp(tester, session, tasks: tasks);
    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    scope.read(appRouterProvider).go('/library');
    await tester.pumpAndSettle();
    await tap(find.byTooltip('Create exercises'));
    await tap(find.widgetWithText(ChoiceChip, 'English').first);
    await tap(find.widgetWithText(FilterChip, 'Sentence practice'));
    await tap(find.widgetWithText(ChoiceChip, 'Use another AI'));
    await tester.enterText(
      find.byKey(const ValueKey('exercise-prompt')),
      'Past tense questions.',
    );
    await tester.pumpAndSettle();
    await tap(find.text('Create prompt'));
    expect(find.text('Copy prompt'), findsOneWidget);
    final response = find.widgetWithText(
      TextField,
      'Paste the AI response (JSON)',
    );
    await tester.enterText(response, 'invalid');
    await tester.pumpAndSettle();
    await tap(find.text('Review import'));
    expect(find.text('invalid'), findsOneWidget);
    expect(tasks.current, isNull);
    await tester.enterText(response, '{"title":"Past tense"}');
    await tester.pumpAndSettle();
    await tap(find.text('Review import'));
    expect(find.text('When did Ben run?'), findsOneWidget);
    expect(tasks.current, isNull);
    expect(find.text('Add question'), findsNothing);
    for (final width in [320.0, 768.0, 1440.0]) {
      tester.view.physicalSize = Size(width, 880);
      await tester.pumpAndSettle();
      final number = find.descendant(
        of: find.byType(QuestionNavigator),
        matching: find.byType(TextField),
      );
      final remove = find.byTooltip('Remove question');
      expect(tester.getSize(number).height, QuestionNavigator.controlHeight);
      expect(
        tester.getCenter(remove).dy,
        closeTo(tester.getCenter(number).dy, 1),
      );
      expect(
        tester.getCenter(remove).dx,
        greaterThan(tester.getTopRight(number).dx),
      );
      expect(tester.takeException(), isNull);
    }
    await tap(find.byTooltip('Save'));
    final saved = HouseholdTask.fromJson(tasks.current!.toJson());
    expect(saved.sentences.last.answer, 'We did not run.');
    await tap(find.text('Past tense'));
    expect(find.text('When did Ben run?'), findsOneWidget);
    await tap(find.byTooltip('Remove question'));
    await tap(find.byTooltip('Save'));
    expect(tasks.current!.sentences.single.answer, 'We did not run.');
  });

  testWidgets(
    'Library only offers eligible recipients and hides empty assignment actions',
    (tester) async {
      final session = _Session()..signedIn((isParent: true, childId: null));
      final tasks = _Tasks()
        ..current = const HouseholdTask(
          id: 'library-set',
          version: 2,
          title: 'Maths',
          kind: 'practice',
          subject: 'math',
          minimumGrade: 2,
        );
      final scope = await _pumpApp(tester, session, tasks: tasks, width: 320);
      scope.read(appRouterProvider).go('/library');
      await tester.pumpAndSettle();
      expect(find.text('Unassigned'), findsOneWidget);
      expect(find.text('Assign'), findsNothing);
      session.repository.profiles.addAll(const [
        Child(id: 'child', alias: 'Sam', grade: 4),
        Child(id: 'sibling', alias: 'Pat', grade: 3),
        Child(id: 'inactive', alias: 'Lee', grade: 5, enabled: false),
        Child(id: 'younger', alias: 'Jo', grade: 1),
      ]);
      tasks.current = tasks.current!.copyWith(assignedChildIds: ['sibling']);
      scope.invalidate(familyChildrenProvider(session));
      scope.invalidate(householdTasksProvider(session));
      await tester.pumpAndSettle();
      expect(find.text('Assigned to Pat'), findsOneWidget);
      await tester.tap(find.text('Assign'));
      await tester.pumpAndSettle();
      final chips = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(FilterChip),
      );
      expect(chips, findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'Sam'), findsOneWidget);
      expect(
        tester.getCenter(find.text('Assign to')).dy,
        closeTo(tester.getCenter(chips).dy, 1),
      );
      tasks.current = tasks.current!.copyWith(
        assignedChildIds: ['sibling', 'child'],
      );
      scope.invalidate(householdTasksProvider(session));
      await tester.pumpAndSettle();
      expect(find.text('No eligible children'), findsOneWidget);
      expect(find.text('Assign'), findsNothing);
      expect(find.text('Assigned to Pat, Sam'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Ready dictation offers assignment and access controls in one row',
    (tester) async {
      final session = _Session()..signedIn((isParent: true, childId: null));
      session.repository.profiles.add(
        const Child(id: 'child', alias: 'Sam', grade: 4),
      );
      final tasks = _EnglishTasks()
        ..current = const HouseholdTask(
          id: 'library-set',
          title: 'Recorded list',
          kind: 'dictation',
          subject: 'english',
          words: ['rain', 'wind'],
          audioTotal: 4,
          audioReady: 4,
          version: 1,
        );
      final scope = await _pumpApp(tester, session, tasks: tasks, width: 320);
      scope.read(appRouterProvider).go('/library');
      await tester.pumpAndSettle();
      expect(find.text('Read aloud myself'), findsNothing);
      expect(find.text('Assign'), findsOneWidget);
      await tester.tap(find.byTooltip('Disable'));
      await tester.pumpAndSettle();
      expect(tasks.current!.enabled, isFalse);
      expect(find.text('Assign'), findsNothing);
      await tester.tap(find.byTooltip('Enable'));
      await tester.pumpAndSettle();
      expect(tasks.current!.enabled, isTrue);
      await tester.tap(find.byTooltip('Delete task'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Recorded list'), findsOneWidget);
    },
  );

  testWidgets('M1 parent can use an existing list before speech is ready', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: true, childId: null));
    session.repository.profiles.add(
      const Child(id: 'child', alias: 'Sam', grade: 5),
    );
    final tasks = _EnglishTasks()
      ..current = const HouseholdTask(
        id: 'words',
        title: 'Weather words',
        kind: 'dictation',
        subject: 'english',
        words: ['rain', 'wind'],
        audioTotal: 4,
        version: 1,
      );
    final container = await _pumpApp(tester, session, tasks: tasks);
    container.read(appRouterProvider).go('/library');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Read aloud myself'));
    await tester.pumpAndSettle();
    expect(find.text('rain · wind'), findsOneWidget);
    expect(tasks.current?.englishPack, 'spelling');
    await tester.tap(find.widgetWithText(FilterChip, 'Sam'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.widgetWithText(FilledButton, 'Assign'),
      ),
    );
    await tester.pumpAndSettle();
    expect(tasks.lastAssignment?.children, ['child']);
  });

  final composer = find.byKey(const ValueKey('tutor-chat-composer'));
  final send = find.widgetWithIcon(IconButton, Icons.arrow_upward);
  testWidgets(
    'Tutor heartbeat keeps typing focus and exam denial hides saved hints',
    (tester) async {
      final session = _Session()..signedIn((isParent: false, childId: 'child'));
      final repo = session.repository..heartbeat = Completer<void>();
      final scope = await _pumpApp(tester, session, width: 1440);
      final router = scope.read(appRouterProvider)
        ..go(WorkspaceScreen.tutor.path);
      await tester.pumpAndSettle();
      await tester.enterText(composer, '2 + 3');
      await tester.pumpAndSettle();
      await tester.tap(send);
      await tester.pumpAndSettle();
      await tester.enterText(composer, 'I think');
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(
        scope.read(tutorChatViewModelProvider(session, 'child')).refreshing,
        isTrue,
      );
      expect(tester.widget<TextField>(composer).focusNode!.hasFocus, isTrue);
      repo.heartbeat!.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(composer).focusNode!.hasFocus, isTrue);
      expect(find.text('Add fractions'), findsWidgets);
      router.go(WorkspaceScreen.today.path);
      await tester.pumpAndSettle();
      repo.exam = true;
      router.go(WorkspaceScreen.tutor.path);
      await tester.pumpAndSettle();
      expect(find.textContaining('Tutor is available after'), findsOneWidget);
      expect(find.text('Add fractions'), findsNothing);
      expect(find.text('2 + 3'), findsNothing);
    },
  );

  testWidgets(
    'Tutor confirms the worksheet note once and keeps its chosen subject on retry',
    (tester) async {
      final session = _Session()..signedIn((isParent: false, childId: 'child'));
      final repo = session.repository..failFirstChat = true;
      final worksheet = _Worksheet();
      final scope = await _pumpApp(
        tester,
        session,
        sourcePicker: _TutorFiles(),
        worksheet: worksheet,
      );
      scope.read(appRouterProvider).go(WorkspaceScreen.tutor.path);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add an attachment'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Upload file'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Subject'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chinese').last);
      await tester.pumpAndSettle();
      await tester.tap(send);
      await tester.pumpAndSettle();
      await tester.enterText(composer, 'How do I write this?');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Worksheet.pdf'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ask about this question'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(worksheet.confirmations, ['How do I write this?\n晴天']);
      expect(repo.openedSubject, 'chinese');
      expect(repo.lessonSubject, 'chinese');
      expect(repo.chatStarts, 2);
    },
  );

  testWidgets('Characters preserves the active Chinese chat and its draft', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: false, childId: 'child'));
    final repo = session.repository;
    final scope = await _pumpApp(tester, session, width: 390);
    scope.read(appRouterProvider).go(WorkspaceScreen.tutor.path);
    await tester.pumpAndSettle();
    await tester.enterText(composer, '晴天');
    await tester.pumpAndSettle();
    await tester.tap(send);
    await tester.pumpAndSettle();
    await tester.enterText(composer, '再講一次');
    await tester.pumpAndSettle();
    expect(find.byTooltip('Find characters'), findsNothing);
    await tester.tap(find.text('Characters'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Find characters'), findsOneWidget);
    expect(composer, findsNothing);
    final provider = tutorChatViewModelProvider(session, 'child');
    expect(
      scope.read(characterLookupViewModelProvider(session, 'child')).value?.id,
      scope.read(provider).selected,
    );
    await tester.tap(find.text('Tutor').last);
    await tester.pumpAndSettle();
    expect(repo.lookupFinished, isFalse);
    expect(repo.chatStarts, 1);
    expect(tester.widget<TextField>(composer).controller!.text, '再講一次');
  });

  testWidgets(
    'Characters pauses other homework and releases its own session on exit',
    (tester) async {
      final session = _Session()..signedIn((isParent: false, childId: 'child'));
      final repo = session.repository;
      await repo.startTutorLesson(
        'child',
        mode: 'homework',
        subject: 'math',
        language: 'en',
        question: '2 + 3',
      );
      final scope = await _pumpApp(tester, session, width: 1440);
      await tester.tap(find.text('Characters'));
      await tester.pumpAndSettle();
      expect(repo.chats.values.single.lesson.focus.reason, 'PAUSED');
      expect(find.text('Speak'), findsOneWidget);
      scope.read(appRouterProvider).go(WorkspaceScreen.today.path);
      await tester.pumpAndSettle();
      expect(repo.lookupFinished, isTrue);
    },
  );

  testWidgets(
    'Characters honours exam restrictions and retries in the child workspace',
    (tester) async {
      final session = _Session()..signedIn((isParent: false, childId: 'child'));
      session.repository.exam = true;
      final scope = await _pumpApp(tester, session, width: 390);
      scope.read(appRouterProvider).go(WorkspaceScreen.characters.path);
      await tester.pumpAndSettle();
      expect(find.textContaining('Tutor is available after'), findsOneWidget);
      expect(find.text('Speak'), findsNothing);
      session.repository.exam = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      scope.read(displayPreferencesProvider.notifier).setChinese(true);
      await tester.pumpAndSettle();
      expect(find.text('查字'), findsWidgets);
      expect(find.byTooltip('找字'), findsOneWidget);
      expect(find.text('中文詞語、粵拼或漢語拼音'), findsOneWidget);
    },
  );

  testWidgets(
    'Characters opens directly, respects voice limits and supports recall across layouts',
    (tester) async {
      final session = _Session()..signedIn((isParent: false, childId: 'child'));
      final speech = _LookupSpeech();
      final sunny = await tester.runAsync(
        () => AssetStrokeRepository(rootBundle).read('晴'),
      );
      final scope = await _pumpApp(
        tester,
        session,
        strokes: _CharacterFixture(sunny!),
        speech: speech,
        width: 320,
      );
      await tester.tap(find.text('Characters'));
      await tester.pumpAndSettle();
      expect(composer, findsNothing);
      session.repository.voiceAllowed = false;
      await tester.tap(find.text('Speak'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Voice time is up'), findsOneWidget);
      expect(speech.heardLocale, isNull);
      session.repository.voiceAllowed = true;
      await tester.tap(find.text('Speak'));
      await tester.pumpAndSettle();
      expect(speech.heardLocale, 'zh-HK');
      expect(session.repository.permits, 2);
      expect(find.text('情'), findsOneWidget);
      await tester.tap(find.text('晴'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('stroke-demo')), findsOneWidget);
      for (final width in [320.0, 768.0, 1440.0]) {
        tester.view.physicalSize = Size(width, 850);
        await tester.pumpAndSettle();
        expect(find.text('cing4'), findsOneWidget);
        expect(find.text('qíng'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      await tester.tap(find.text('Write from memory'));
      await tester.pumpAndSettle();
      expect(find.text('晴天'), findsNothing);
      await tester.tap(find.text('Compare my writing'));
      await tester.pumpAndSettle();
      expect(find.text('晴天'), findsOneWidget);
      await tester.tap(find.text('Choose another character'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mandarin'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Speak'));
      await tester.pumpAndSettle();
      expect(speech.heardLocale, 'zh-CN');
      scope.read(appRouterProvider).go(WorkspaceScreen.today.path);
      await tester.pumpAndSettle();
      expect(session.repository.lookupFinished, isTrue);
      expect(session.repository.chatStarts, 0);
    },
  );

  testWidgets(
    'Tutor redesign preserves drafts and reopens chat across layouts',
    (tester) async {
      final session = _Session()..signedIn((isParent: false, childId: 'child'));
      session.repository.failFirstChat = true;
      final container = await _pumpApp(
        tester,
        session,
        width: 420,
        sourcePicker: _TutorFiles(),
      );
      final router = container.read(appRouterProvider);
      router.go(WorkspaceScreen.tutor.path);
      await tester.pumpAndSettle();
      final composer = find.byKey(const ValueKey('tutor-chat-composer'));
      final send = find.widgetWithIcon(IconButton, Icons.arrow_upward);
      expect(find.text('What do you need help with?'), findsOneWidget);
      expect(find.byTooltip('Choose subject'), findsNothing);
      expect(tester.widget<IconButton>(send).onPressed, isNull);
      await tester.tap(find.text('Explain this question'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(composer).controller!.text,
        'Explain this question',
      );
      expect(session.repository.chatStarts, 0);
      await tester.tap(find.byTooltip('Add an attachment'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Upload file'));
      await tester.pumpAndSettle();
      expect(find.text('Worksheet.pdf'), findsOneWidget);
      expect(session.repository.chatStarts, 0);
      await tester.tap(find.byTooltip('Remove attachment'));
      await tester.pumpAndSettle();
      expect(find.text('Worksheet.pdf'), findsNothing);
      await tester.tap(find.byTooltip('Add an attachment'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose photo'));
      await tester.pumpAndSettle();
      expect(find.text('Homework.png'), findsOneWidget);
      expect(find.text('Photo attached'), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp('Homework.png, Photo attached')),
        findsOneWidget,
      );
      expect(session.repository.chatStarts, 0);
      await tester.tap(find.byTooltip('Remove attachment'));
      await tester.pumpAndSettle();
      await tester.enterText(composer, 'How do I add 1/2 + 1/4?');
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(composer).controller!.text,
        'How do I add 1/2 + 1/4?',
      );
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('What do you need help with?'), findsNothing);
      expect(
        find.text(
          'First step\n• Start with a common denominator.',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(find.text('AI-guided step'), findsOneWidget);
      expect(find.byTooltip('Session actions'), findsNothing);
      expect(session.repository.chatStarts, 2);
      await tester.enterText(composer, 'Can you give me a hint?');
      await tester.tap(find.byTooltip('New chat'));
      await tester.pumpAndSettle();
      expect(find.text('What do you need help with?'), findsOneWidget);
      await tester.enterText(composer, 'A different question');
      await tester.tap(find.byTooltip('Show conversations'));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);
      await tester.tap(find.widgetWithText(ListTile, 'Add fractions'));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsNothing);
      expect(
        tester.widget<TextField>(composer).controller!.text,
        'Can you give me a hint?',
      );
      for (final (width, height, scale) in [
        (320.0, 700.0, 2.0),
        (1024.0, 768.0, 1.0),
        (1440.0, 900.0, 1.0),
      ]) {
        tester.view.physicalSize = Size(width, height);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('tutor-chat-composer')),
          findsOneWidget,
        );
        expect(
          tester.widget<TextField>(composer).controller!.text,
          'Can you give me a hint?',
        );
        expect(
          find.text('Conversations'),
          width >= 1024 ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
      await tester.tap(find.byTooltip('Hide conversations').first);
      await tester.pumpAndSettle();
      expect(find.text('Conversations'), findsNothing);
      await tester.tap(find.byTooltip('New chat'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(composer).controller!.text,
        'A different question',
      );
      session.signedIn((isParent: false, childId: 'sibling'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(composer).controller!.text, isEmpty);
    },
  );

  for (final width in [320.0, 850.0, 1280.0]) {
    testWidgets('owner can create and cancel a child-scoped invite at $width', (
      tester,
    ) async {
      String? copied;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final session = _Session()..signedIn((isParent: true, childId: null));
      session.repository.profiles.addAll(const [
        Child(id: 'first', alias: 'Synthetic first', grade: 3),
        Child(id: 'second', alias: 'Synthetic second', grade: 4),
      ]);
      final access = _FamilyAccess();
      final container = await _pumpApp(
        tester,
        session,
        width: width,
        access: access,
      );
      container.read(appRouterProvider).go(identitySettingsPath);
      await tester.pumpAndSettle();
      expect(find.text('Account approvals (admin)'), findsNothing);
      await tester.ensureVisible(find.text('Family invitations & access'));
      await tester.tap(find.text('Family invitations & access'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Invite parent'));
      await tester.pumpAndSettle();
      expect(find.text('Choose at least one child'), findsOneWidget);
      await tester.enterText(
        find.byType(TextFormField),
        'second-parent@example.test',
      );
      await tester.tap(
        find.widgetWithText(CheckboxListTile, 'Synthetic first'),
      );
      await tester.pump();
      await tester.tap(find.text('Create link'));
      await tester.pumpAndSettle();
      expect(access.request?.children, ['first']);
      expect(find.text(access.link.toString()), findsOneWidget);
      await tester.tap(find.text('Copy link'));
      await tester.pumpAndSettle();
      expect(copied, access.link.toString());
      expect(find.text('Link copied'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('second-parent@example.test'), findsOneWidget);
      expect(find.text('Pending invitations'), findsOneWidget);
      expect(find.text('Parents with access'), findsNothing);
      await tester.tap(find.byTooltip('Cancel invitation'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Cancel invitation'));
      await tester.pumpAndSettle();
      expect(access.cancelled, 'invite');
      expect(find.text('Pending invitations'), findsNothing);
      expect(find.text('No other parents have joined.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('invited signup shows only the next verification step', (
    tester,
  ) async {
    final session = _Session();
    final container = await _pumpApp(tester, session, width: 320);
    container
        .read(appRouterProvider)
        .go('$identitySignInPath?invite=synthetic');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).first,
      'invited@example.test',
    );
    await tester.enterText(find.byType(TextField).last, 'synthetic-password');
    await tester.tap(find.widgetWithText(FilledButton, 'Create an account'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('return here to sign in and join'),
      findsOneWidget,
    );
    expect(find.textContaining('Use the invited email'), findsNothing);
    expect(find.textContaining('request for approval'), findsNothing);
  });

  testWidgets(
    'invite landing sends token with Google and opens the parent workspace',
    (tester) async {
      final session = _Session();
      session.repository.isFamilyOwner = false;
      final container = await _pumpApp(tester, session);
      final router = container.read(appRouterProvider);
      router.go('$identitySignInPath?invite=synthetic');
      await tester.pumpAndSettle();
      expect(find.text('Join a family'), findsOneWidget);
      expect(find.byType(SegmentedButton), findsNothing);
      await tester.tap(find.text('Continue with Google'));
      await tester.pump();
      expect(session.repository.receivedInvitation, 'synthetic');
      session.repository.popup.complete((isParent: true, childId: null));
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.path,
        WorkspaceScreen.overview.path,
      );
      expect(find.text('Add child'), findsNothing);
      expect(find.textContaining('Ask the family owner'), findsOneWidget);
      router.go(identitySettingsPath);
      await tester.pumpAndSettle();
      expect(find.text('Family invitations & access'), findsNothing);
      expect(find.widgetWithText(TextButton, 'Add child'), findsNothing);
    },
  );

  testWidgets(
    'displayed text can be copied from screens and dialogs',
    (tester) async {
      String? copied;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map<Object?, Object?>)['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      Future<String?> copyAllAt(Finder text) async {
        copied = null;
        await tester.tap(text);
        await tester.pumpAndSettle();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        return copied;
      }

      final session = _Session();
      final container = await _pumpApp(tester, session);
      final isDesktop = defaultTargetPlatform == TargetPlatform.windows;
      if (isDesktop) {
        const password = 'synthetic-hidden-password';
        final field = find.byWidgetPredicate(
          (widget) => widget is TextField && widget.obscureText,
        );
        await tester.enterText(field, password);
        final signInText = await copyAllAt(find.text('Welcome back'));
        expect(signInText, contains('Welcome back'));
        expect(signInText, isNot(contains(password)));
      }

      session.signedIn((isParent: true, childId: null));
      final router = container.read(appRouterProvider);
      router.go(WorkspaceScreen.tasks.path);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Create exercises'));
      await tester.pumpAndSettle();
      final title = find.text('Create exercises');
      if (isDesktop) {
        final editorText = await copyAllAt(title);
        expect(editorText, contains('Create exercises'));
      } else {
        await tester.longPressAt(tester.getTopLeft(title) + const Offset(6, 8));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Copy'));
        await tester.pumpAndSettle();
        expect(copied, 'Create');
      }
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.android,
    }),
  );

  testWidgets('Library authors and assigns a practice with a due date', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: true, childId: null));
    session.repository.profiles.addAll(const [
      Child(id: 'child', alias: 'Sample Child', grade: 5),
      Child(id: 'sibling', alias: 'Sample Sibling', grade: 3),
    ]);
    final tasks = _Tasks();
    final container = await _pumpApp(tester, session, tasks: tasks);
    final router = container.read(appRouterProvider);

    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    router.go(WorkspaceScreen.tasks.path);
    await tester.pumpAndSettle();
    expect(find.text('Worksheets'), findsNothing);
    expect(find.text('Assignments'), findsOneWidget);
    await tap(find.byTooltip('Create exercises'));
    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(BackButton), findsOneWidget);
    await tap(find.widgetWithText(ActionChip, 'More types'));
    await tap(find.widgetWithText(FilterChip, 'Numerical answer'));
    await tap(find.widgetWithText(FilterChip, 'Single choice'));
    await tester.enterText(
      find.byKey(const ValueKey('exercise-prompt')),
      'Practise adding two-digit prices in a market.',
    );
    await tester.pumpAndSettle();
    await tap(find.widgetWithText(FilledButton, 'Generate exercises'));
    await tap(find.text('Sample addition'));
    await tester.enterText(
      find.byType(TextFormField).first,
      'Reviewed addition',
    );
    final skill = find.widgetWithText(TextFormField, 'Primary skill');
    await tester.ensureVisible(skill);
    expect(find.text('Add two-digit numbers'), findsOneWidget);
    await tester.enterText(skill, 'Add two-digit prices');
    await tap(find.byTooltip('Save'));
    expect(
      tasks.current?.questions.single.primarySkill,
      'Add two-digit prices',
    );
    expect(find.text('Reviewed addition'), findsOneWidget);
    expect(find.text('Plan'), findsNothing);
    expect(find.text('Parent workspace'), findsNothing);
    final activity = find.widgetWithText(ListTile, 'Reviewed addition');
    final assign = find.widgetWithText(FilledButton, 'Assign');
    final disable = find.byTooltip('Disable');
    final delete = find.byTooltip('Delete task');
    for (final width in [320.0, 768.0, 1440.0]) {
      tester.view.physicalSize = Size(width, 1000);
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(assign).dy,
        closeTo(tester.getCenter(disable).dy, 1),
      );
      expect(
        tester.getCenter(disable).dy,
        closeTo(tester.getCenter(delete).dy, 1),
      );
      expect(
        tester.getCenter(assign).dx,
        lessThan(tester.getCenter(disable).dx),
      );
      if (width == 320) {
        expect(
          tester.getTopLeft(assign).dy,
          greaterThanOrEqualTo(tester.getBottomLeft(activity).dy),
        );
      } else {
        expect(
          tester.getCenter(assign).dy,
          closeTo(tester.getCenter(activity).dy, 1),
        );
      }
      final panel = find.ancestor(of: activity, matching: find.byType(Panel));
      await tester.tapAt(
        Offset(tester.getTopRight(panel).dx - 6, tester.getCenter(delete).dy),
      );
      await tester.pumpAndSettle();
      expect(find.text('Edit exercise'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    await tap(assign);
    expect(
      tester
          .widget<FilledButton>(
            find.descendant(
              of: find.byType(Dialog),
              matching: find.widgetWithText(FilledButton, 'Assign'),
            ),
          )
          .onPressed,
      isNull,
    );
    await tap(find.widgetWithText(FilterChip, 'Sample Child'));
    for (final (width, dark) in [
      (320.0, true),
      (768.0, false),
      (1440.0, true),
    ]) {
      tester.view.physicalSize = Size(width, 1000);
      container.read(displayPreferencesProvider.notifier).setDark(dark);
      await tester.pumpAndSettle();
      expect(find.text('Due date'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tap(find.text('Set date'));
    expect(find.byType(CalendarDatePicker), findsOneWidget);
    expect(find.byType(Dialog), findsWidgets);
    final material = MaterialLocalizations.of(
      tester.element(find.byType(CalendarDatePicker)),
    );
    await tap(find.byTooltip(material.inputDateModeButtonLabel));
    await tester.enterText(find.byType(InputDatePickerFormField), '12/05/2026');
    await tap(find.text('OK'));
    await tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.widgetWithText(FilledButton, 'Assign'),
      ),
    );
    expect(tasks.assignment!.childId, 'child');
    expect(tasks.lastAssignment!.dueOn, '2026-12-05');
    int selectedTab() =>
        DefaultTabController.of(tester.element(find.byType(TabBar))).index;
    expect(find.text('All assignments'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Assigned to Sample Child'), findsOneWidget);
    await tap(assign);
    expect(find.widgetWithText(FilterChip, 'Sample Child'), findsNothing);
    expect(find.widgetWithText(FilterChip, 'Sample Sibling'), findsOneWidget);
    await tap(find.byTooltip('Close'));
    await tap(find.text('Assignments'));
    expect(selectedTab(), 1);
    await tap(find.text('Activities'));
    expect(selectedTab(), 0);
    expect(find.text('Sample Child'), findsNothing);
    await tap(find.text('Assignments'));
    expect(selectedTab(), 1);
    expect(find.text('Sample Child'), findsOneWidget);
    expect(find.text('Reviewed addition'), findsOneWidget);
    expect(find.byTooltip('Remove assignment'), findsOneWidget);
    await tap(find.byTooltip('Remove assignment'));
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(
      find.text('Remove “Reviewed addition” from this child’s task list?'),
      findsOneWidget,
    );
    await tap(find.text('Cancel'));
    expect(tasks.assignment!.childId, 'child');
    // The published version can still move to P3 after the template becomes harder.
    tasks.current = tasks.current!.copyWith(version: 3, minimumGrade: 4);
    container.invalidate(householdTasksProvider(session));
    await tester.pumpAndSettle();
    await tap(find.widgetWithText(TextButton, 'Edit assignment'));
    await tap(find.widgetWithText(FilterChip, 'Sample Sibling'));
    await tap(find.widgetWithText(FilledButton, 'Save'));
    expect(tasks.assignment!.childId, 'sibling');
    expect(find.text('Reviewed addition'), findsNothing);
    await tap(find.text('Activities'));
    expect(find.text('Assigned to Sample Sibling'), findsOneWidget);
    await tap(find.text('Assignments'));
    await tap(find.text('Sample Child'));
    await tap(find.widgetWithText(ListTile, 'Sample Sibling'));
    expect(find.text('Reviewed addition'), findsOneWidget);
    await tap(find.text('Pending'));
    expect(find.text('Reviewed addition'), findsOneWidget);
    await tap(find.widgetWithText(TextButton, 'Edit assignment'));
    await tap(find.widgetWithText(FilterChip, 'Sample Child'));
    await tap(find.widgetWithText(FilledButton, 'Save'));
    expect(tasks.assignment!.childId, 'child');

    tasks.assignment = tasks.assignment!.copyWith(examMinutes: 20, dueOn: null);
    session.signedIn((isParent: false, childId: 'child'));
    router.go(WorkspaceScreen.today.path);
    await tester.pumpAndSettle();
    final pending = find.widgetWithText(ChoiceChip, 'Pending');
    final today = find.widgetWithText(ChoiceChip, 'Today');
    expect(tester.widget<ChoiceChip>(pending).selected, isTrue);
    await tap(today);
    expect(tester.widget<ChoiceChip>(today).selected, isTrue);
    expect(
      find.ancestor(of: pending, matching: find.byType(Panel)),
      findsNothing,
    );
    expect(find.widgetWithText(ChoiceChip, 'All'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Today'), findsOneWidget);
    await tap(pending);
    final assignedExercise = find.text('Reviewed addition');
    await tap(assignedExercise);
    expect(find.widgetWithText(AlertDialog, 'Timed paper'), findsOneWidget);
    await tap(find.text('Cancel'));
    expect(find.text('38 + 47 = ?'), findsNothing);
    await tap(assignedExercise);
    await tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Open timed paper'),
      ),
    );
    expect(find.text('38 + 47 = ?'), findsOneWidget);
    expect(find.text('Show answer'), findsNothing);
    await tester.enterText(find.byType(TextField), '86');
    await tester.pumpAndSettle();
    await tap(find.text('Submit'));
    expect(tasks.submitted, isTrue);
    await tap(find.text('Show answer'));
    expect(find.text('85'), findsOneWidget);
    await tap(find.text('Finish'));
    await tap(find.text('Done'));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Only the child avatar and name open a sibling picker without a PIN',
    (tester) async {
      final session = _Session()..signedIn((isParent: false, childId: 'child'));
      session.repository.profiles.addAll(const [
        Child(id: 'child', alias: 'Sample Child', grade: 5),
        Child(id: 'sibling', alias: 'Sample Sibling', grade: 3),
      ]);
      await _pumpApp(tester, session, width: 320, textScale: 2);
      final date = find.byKey(const ValueKey('child-today-date'));
      expect(
        tester.widget<Text>(date).style!.fontSize,
        greaterThanOrEqualTo(16),
      );
      await tester.tap(date);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      final region = find.byKey(const ValueKey('child-switch-region'));
      await tester.tap(
        find.descendant(of: region, matching: find.text('Sample Child')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Unlock parent workspace'), findsNothing);
      final dialog = find.byType(Dialog);
      expect(
        find.descendant(of: dialog, matching: find.text('Sample Child')),
        findsNothing,
      );
      expect(find.byTooltip('Close'), findsOneWidget);
      expect(find.text('Cancel'), findsNothing);
      await tester.tapAt(const Offset(12, 120));
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      await tester.tap(
        find.descendant(of: region, matching: find.text('Sample Child')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: dialog, matching: find.text('Sample Sibling')),
      );
      await tester.pumpAndSettle();
      expect(session.actor, (isParent: false, childId: 'sibling'));
      expect(find.text('Sample Sibling'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Progress changes period and shows assigned answer groups inline',
    (tester) async {
      final session = _Session()..signedIn((isParent: true, childId: null));
      session.repository.profiles.addAll(const [
        Child(id: 'child', alias: 'Sample Child', grade: 5),
        Child(id: 'sibling', alias: 'Sample Sibling', grade: 3),
      ]);
      session.repository.reviewCount = 1;
      session.repository.answers.add(
        EvidenceEntry(
          id: 'attempt',
          taskId: 'set',
          taskTitle: 'Market maths',
          taskAnswers: 1,
          taskCorrect: 1,
          itemVersionId: 'item',
          question: '26 + 38 = ?',
          answerFormat: AnswerFormat.choice,
          choices: [
            AnswerChoice(id: 'a', label: 'Sixty-four'),
            AnswerChoice(id: 'b', label: 'Sixty-five'),
          ],
          response: 'a',
          originalOutcome: PracticeOutcome.correct,
          answer: '64',
          mode: 'typed',
          subject: 'math',
          source: 'Synthetic test',
          itemVersion: 1,
          revision: 0,
          outcome: PracticeOutcome.correct,
          kind: 'independent',
          fresh: true,
          submittedAt: DateTime.utc(2026, 11, 30),
        ),
      );
      final container = await _pumpApp(tester, session, width: 320);
      final router = container.read(appRouterProvider);
      router.go(WorkspaceScreen.overview.path);
      await tester.pumpAndSettle();
      final calendar = find.byKey(const ValueKey('progress-date-switch'));
      final filters = find.byKey(const ValueKey('progress-period-filters'));
      final headerDate = find.byKey(const ValueKey('child-today-date'));
      final today = find.widgetWithText(ChoiceChip, 'Today');
      final thisWeek = find.widgetWithText(ChoiceChip, 'This Week');
      final month = find.widgetWithText(ChoiceChip, 'This Month');
      final answersChart = find.byKey(const ValueKey('progress-answers-chart'));
      final accuracyChart = find.byKey(
        const ValueKey('progress-accuracy-chart'),
      );
      Finder step(String tooltip) => find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == tooltip,
      );
      final previous = step('Previous period');
      final next = step('Next period');
      expect(tester.widget<ChoiceChip>(today).selected, isTrue);
      expect(
        tester
            .widget<StatCard>(find.widgetWithText(StatCard, 'Answers'))
            .selected,
        isTrue,
      );
      expect(find.text('Market maths'), findsOneWidget);
      await tester.tap(find.text('Review questions'));
      await tester.pumpAndSettle();
      expect(find.text('Review 7 + 5'), findsOneWidget);
      expect(find.text('Sample Child'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(StatCard, 'Pending'));
      await tester.pumpAndSettle();
      expect(find.text('No assignments here.'), findsOneWidget);
      expect(find.text('Market maths'), findsNothing);
      await tester.tap(find.widgetWithText(StatCard, 'Answers'));
      await tester.pumpAndSettle();
      expect(answersChart, findsNothing);
      for (final width in [320.0, 768.0, 1440.0]) {
        tester.view.physicalSize = Size(width, 1000);
        await tester.pumpAndSettle();
        final cards = find.byType(StatCard);
        expect(
          tester.getTopLeft(cards.at(0)).dy,
          tester.getTopLeft(cards.at(1)).dy,
        );
        expect(tester.getSize(cards.first).height, lessThanOrEqualTo(100));
        expect(cards, findsNWidgets(5));
        expect(tester.getSize(filters), tester.getSize(calendar));
        expect(tester.getSize(previous).height, greaterThanOrEqualTo(48));
        expect(
          tester.getTopRight(headerDate).dx,
          closeTo(tester.getTopRight(calendar).dx, 1),
        );
        final contentWidth = tester.getSize(find.byType(StatCards)).width;
        if (width < 600) {
          expect(tester.getSize(calendar).width, closeTo(contentWidth, 1));
          expect(
            tester.getTopLeft(calendar).dy,
            greaterThan(tester.getCenter(month).dy),
          );
        } else {
          expect(
            tester.getSize(calendar).width,
            closeTo((contentWidth - 12) / 2, 1),
          );
          expect(
            tester.getCenter(calendar).dy,
            closeTo(tester.getCenter(today).dy, 2),
          );
          expect(
            tester.getTopLeft(calendar).dx,
            greaterThan(tester.getTopRight(today).dx),
          );
        }
        expect(find.text('Skills'), findsNothing);
        expect(tester.takeException(), isNull);
      }
      expect(find.text('Market maths'), findsOneWidget);
      expect(
        tester.getSize(find.widgetWithText(ListTile, 'Market maths')).width,
        lessThanOrEqualTo(760),
      );
      expect(tester.widget<IconButton>(next).onPressed, isNull);
      final now = DateTime.now().toUtc().add(const Duration(hours: 8));
      String dateKey(DateTime day) => day.toIso8601String().substring(0, 10);
      await tester.tap(previous);
      await tester.pumpAndSettle();
      expect(
        session.repository.reportDate,
        dateKey(now.subtract(const Duration(days: 1))),
      );
      expect(find.text('Review'), findsNothing);
      expect(find.text('Pending'), findsNothing);
      await tester.tap(today);
      await tester.pumpAndSettle();
      expect(session.repository.reportDate, isNull);
      expect(tester.widget<IconButton>(next).onPressed, isNull);
      await tester.tap(find.text('Sample Child'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Sample Sibling'));
      await tester.pumpAndSettle();
      expect(session.repository.reportChild, 'sibling');
      await tester.tap(find.text('Review'));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.widgetWithText(ListTile, 'Math')).height,
        greaterThanOrEqualTo(56),
      );
      await tester.tap(find.text('Math'));
      await tester.pumpAndSettle();
      for (final width in [320.0, 768.0, 1440.0]) {
        tester.view.physicalSize = Size(width, 1000);
        await tester.pumpAndSettle();
        expect(find.text('Review 7 + 5'), findsOneWidget);
        expect(find.text('Twelve'), findsOneWidget);
        expect(find.text('Eleven'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      router.pop();
      await tester.pumpAndSettle();
      await tester.tap(month);
      await tester.pumpAndSettle();
      await tester.tap(previous);
      await tester.pumpAndSettle();
      expect(session.repository.lastPeriod, ReportPeriod.month);
      expect(
        session.repository.reportDate,
        dateKey(DateTime.utc(now.year, now.month - 1)),
      );
      expect(answersChart, findsOneWidget);
      expect(find.text('Daily answers'), findsNothing);
      await tester.tap(find.text('Accuracy'));
      await tester.pumpAndSettle();
      expect(accuracyChart, findsOneWidget);
      expect(find.text('Daily accuracy'), findsNothing);
      await tester.tap(month);
      await tester.pumpAndSettle();
      expect(session.repository.reportDate, isNull);
      await tester.tap(thisWeek);
      await tester.pumpAndSettle();
      expect(session.repository.lastPeriod, ReportPeriod.week);
      expect(session.repository.reportDate, isNull);
      await tester.tap(previous);
      await tester.pumpAndSettle();
      expect(session.repository.reportDate, isNotNull);
      await tester.tap(thisWeek);
      await tester.pumpAndSettle();
      expect(session.repository.reportDate, isNull);
      await tester.tap(previous);
      await tester.pumpAndSettle();
      final week = dateKey(
        DateTime.utc(now.year, now.month, now.day - now.weekday - 6),
      );
      expect(session.repository.reportDate, week);
      expect(find.text('Review'), findsNothing);
      expect(find.text('3'), findsOneWidget);
      expect(accuracyChart, findsOneWidget);
      expect(find.byTooltip('Nov 27 · 100% · 1 / 1'), findsOneWidget);
      expect(find.byTooltip('Nov 28 · No independent answers'), findsOneWidget);
      final independent = find.widgetWithText(MetadataBadge, 'Independent');
      final ratio = find.widgetWithText(MetadataBadge, '1 / 1');
      expect(independent, findsOneWidget);
      expect(ratio, findsNWidgets(2));
      expect(
        tester.getTopRight(ratio.first).dx,
        closeTo(tester.getTopRight(accuracyChart).dx, 1),
      );
      expect(
        tester.getTopRight(independent).dx,
        lessThan(tester.getTopLeft(ratio.first).dx),
      );
      expect(
        tester.getSize(find.widgetWithText(ListTile, 'Math')).height,
        greaterThanOrEqualTo(56),
      );
      await tester.tap(find.text('Math'));
      await tester.pumpAndSettle();
      expect(session.repository.evidenceDate, week);
      expect(find.widgetWithText(MetadataBadge, '1'), findsOneWidget);
      expect(
        tester.widget<Icon>(find.byIcon(Icons.check_circle_outline)).size,
        26,
      );
      for (final width in [320.0, 768.0, 1440.0]) {
        tester.view.physicalSize = Size(width, 1000);
        await tester.pumpAndSettle();
        expect(find.text('26 + 38 = ?'), findsOneWidget);
        expect(find.text('All · 1'), findsOneWidget);
        expect(find.text('Sixty-four'), findsOneWidget);
        expect(find.text('Sixty-five'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      final date = MaterialLocalizations.of(
        tester.element(find.text('26 + 38 = ?')),
      ).formatShortDate(DateTime.utc(2026, 11, 30).toLocal());
      expect(find.textContaining('$date ·'), findsOneWidget);
      expect(find.text('Correct · 1'), findsOneWidget);
      expect(find.textContaining('Wrong ·'), findsNothing);
      await tester.tap(find.text('Correct · 1'));
      await tester.pumpAndSettle();
      expect(find.text('26 + 38 = ?'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Answers'));
      await tester.pumpAndSettle();
      expect(answersChart, findsOneWidget);
      await tester.tap(find.text('Market maths'));
      await tester.pumpAndSettle();
      expect(session.repository.evidenceDate, week);
      expect(find.widgetWithText(MetadataBadge, '1'), findsOneWidget);
      expect(find.text('26 + 38 = ?'), findsOneWidget);
      session.signedIn((isParent: false, childId: 'child'));
      await tester.pumpAndSettle();
      expect(find.text('26 + 38 = ?'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Progress opens the answers for a primary skill', (tester) async {
    final session = _Session()..signedIn((isParent: true, childId: null));
    session.repository.profiles.add(
      const Child(id: 'child', alias: 'Sample Child', grade: 4),
    );
    session.repository.skills.add(
      const SkillActivity(
        skillId: 'addition-id',
        subject: 'math',
        label: 'Add two-digit numbers',
        independent: 3,
        correct: 2,
      ),
    );
    final container = await _pumpApp(tester, session, width: 390);
    container.read(appRouterProvider).go(WorkspaceScreen.overview.path);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Accuracy'));
    await tester.pumpAndSettle();
    final tile = find.widgetWithText(ListTile, 'Add two-digit numbers');
    for (final width in [390.0, 768.0, 1440.0]) {
      tester.view.physicalSize = Size(width, 1000);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: tile, matching: find.text('2 / 3')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(session.repository.evidenceGroup, 'skill:addition-id');
    expect(find.text('Add two-digit numbers'), findsOneWidget);
    await tester.tap(find.text('Create similar exercises'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Create new examples that practise this skill: Add two-digit numbers.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Child Progress charts handle periods with no answers', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: false, childId: 'child'));
    final container = await _pumpApp(tester, session, width: 320, textScale: 2);
    container.read(appRouterProvider).go(WorkspaceScreen.progress.path);
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const ValueKey('progress-period-filters'))),
      tester.getSize(find.byKey(const ValueKey('progress-date-switch'))),
    );
    await tester.tap(find.widgetWithText(ChoiceChip, 'This Week'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('progress-answers-chart')),
      findsOneWidget,
    );
    expect(find.text('Saved answers will appear here.'), findsNothing);
    await tester.tap(find.text('Accuracy'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'This Month'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('progress-accuracy-chart')),
      findsOneWidget,
    );
    expect(find.text('0 / 0'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Settings language choices align with the right content edge', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: true, childId: null));
    final container = await _pumpApp(tester, session);
    container.read(appRouterProvider).go(identitySettingsPath);
    await tester.pumpAndSettle();
    expect(find.text('EN'), findsOneWidget);
    expect(find.text('中文'), findsOneWidget);
    final theme = find.byKey(const ValueKey('theme-setting'));
    final chips = find.descendant(of: theme, matching: find.byType(ChoiceChip));
    expect(chips, findsNWidgets(2));
    await tester.tap(chips.last);
    await tester.pumpAndSettle();
    expect(container.read(displayPreferencesProvider).dark, isTrue);
    for (final (width, scale) in [
      (320.0, 1.0),
      (320.0, 2.0),
      (390.0, 1.0),
      (768.0, 1.0),
      (1440.0, 1.0),
    ]) {
      tester.view.physicalSize = Size(width, 1000);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      await tester.pumpAndSettle();
      final setting = find.byKey(const ValueKey('language-setting'));
      final chinese = find
          .descendant(of: setting, matching: find.byType(ChoiceChip))
          .last;
      if (scale == 1) {
        expect(
          tester.getCenter(chinese).dy,
          closeTo(tester.getCenter(find.text('Language')).dy, 1),
        );
      }
      expect(
        tester.getTopRight(chinese).dx,
        closeTo(tester.getTopRight(setting).dx - 16, 1),
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Reviews submits all due cards together and reveals results', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: false, childId: 'child'));
    session.repository.reviewCount = 2;
    final tasks = _Tasks()
      ..reviewCards = const [
        PracticeExercise(
          id: 'review-1',
          question: PracticeQuestion(
            id: 'item-1',
            prompt: 'Recall question 1',
            subject: 'math',
            format: AnswerFormat.number,
          ),
        ),
        PracticeExercise(
          id: 'review-2',
          question: PracticeQuestion(
            id: 'item-2',
            prompt: 'Recall question 2',
            subject: 'english',
            format: AnswerFormat.classification,
            choices: [
              AnswerChoice(id: 'morning', label: 'Morning'),
              AnswerChoice(id: 'hallway', label: 'Hallway'),
              AnswerChoice(id: 'time', label: 'Time', group: 'target'),
              AnswerChoice(id: 'place', label: 'Place', group: 'target'),
            ],
          ),
        ),
      ];
    final container = await _pumpApp(tester, session, tasks: tasks);
    await tester.tap(find.text('Reviews · 2'));
    await tester.pumpAndSettle();
    expect(find.text('Recall question 1'), findsOneWidget);
    expect(find.text('Recall question 2'), findsOneWidget);
    expect(find.byType(PracticeQuestionView), findsNWidgets(2));
    expect(find.bySemanticsLabel('Question 1'), findsOneWidget);
    expect(find.bySemanticsLabel('Question 2'), findsOneWidget);
    expect(find.text('Choose a category.'), findsNothing);
    final submit = find.widgetWithText(FloatingActionButton, 'Submit');
    expect(tester.widget<FloatingActionButton>(submit).onPressed, isNull);
    expect(
      find.ancestor(of: submit, matching: find.byType(SingleChildScrollView)),
      findsNothing,
    );
    expect(tester.getBottomRight(submit).dx, closeTo(390 - 16, 1));
    expect(tester.getBottomRight(submit).dy, greaterThan(800));
    await tester.enterText(find.byType(TextField), '12');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.tap(find.text('Tasks'));
    await tester.pumpAndSettle();
    expect(submit, findsNothing);
    await tester.tap(find.text('Reviews · 2'));
    await tester.pumpAndSettle();
    expect(find.text('12'), findsOneWidget);
    Finder category(String item, String target) => find.descendant(
      of: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.label == item,
      ),
      matching: find.widgetWithText(OutlinedButton, target),
    );
    final morning = category('Morning', 'Time');
    final hallway = category('Hallway', 'Place');
    await tester.ensureVisible(morning);
    await tester.tap(morning);
    await tester.pumpAndSettle();
    expect(tester.widget<FloatingActionButton>(submit).onPressed, isNull);
    await tester.ensureVisible(hallway);
    await tester.tap(hallway);
    await tester.pumpAndSettle();
    expect(tester.widget<FloatingActionButton>(submit).onPressed, isNotNull);
    final reviewing = Completer<void>();
    tasks.reviewDelay = reviewing.future;
    await tester.tap(submit);
    await tester.pump();
    await tester.pump();
    expect(
      find.descendant(of: submit, matching: find.byType(ActionSpinner)),
      findsOneWidget,
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('Recall question 1'), findsOneWidget);
    reviewing.complete();
    await tester.pumpAndSettle();
    expect(tasks.submittedReviews!.map((entry) => entry.response).toList(), [
      '12',
      'time,place',
    ]);
    expect(find.text('Correct'), findsOneWidget);
    expect(submit, findsNothing);
    container.read(appRouterProvider).push(WorkspaceScreen.progress.path);
    await tester.pumpAndSettle();
    expect(find.text('Review'), findsNothing);
    expect(find.text('Answers'), findsOneWidget);
    expect(find.text('Recall question 1'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Today shows one skeleton on first load and keeps tasks on refresh',
    (tester) async {
      final session = _Session()..signedIn((isParent: false, childId: 'child'));
      final assignments = Completer<List<AssignedTask>>();
      final tasks = _Tasks()..assignmentResponse = assignments.future;
      final container = await _pumpApp(
        tester,
        session,
        tasks: tasks,
        settle: false,
      );
      await tester.pump();
      final skeleton = find.byType(LoadingSkeleton);
      for (final (width, dark) in [
        (320.0, true),
        (768.0, false),
        (1440.0, true),
      ]) {
        tester.view.physicalSize = Size(width, 944);
        container.read(displayPreferencesProvider.notifier).setDark(dark);
        await tester.pumpAndSettle();
        expect(skeleton, findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(find.text('Tasks'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      assignments.complete(const [
        AssignedTask(
          id: 'assignment',
          taskId: 'practice',
          taskVersion: 1,
          childId: 'child',
          kind: 'practice',
          subject: 'math',
          title: 'Synthetic arithmetic activity',
        ),
      ]);
      await tester.pumpAndSettle();
      expect(skeleton, findsNothing);
      await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
      await tester.pumpAndSettle();
      final activity = find.text('Synthetic arithmetic activity');
      expect(activity, findsOneWidget);

      final refresh = Completer<List<AssignedTask>>();
      tasks.assignmentResponse = refresh.future;
      container.invalidate(childTasksProvider(session, 'child'));
      await tester.pumpAndSettle();
      expect(activity, findsOneWidget);
      expect(skeleton, findsNothing);
      refresh.complete([]);
      await tester.pumpAndSettle();
      expect(activity, findsNothing);
      expect(skeleton, findsNothing);
    },
  );

  testWidgets(
    'Passage editor preserves paragraphs, repeated chunks and settings',
    (tester) async {
      final session = _Session()..signedIn((isParent: true, childId: null));
      final tasks = _Tasks();
      final scope = await _pumpApp(tester, session, tasks: tasks, width: 320);
      scope.read(appRouterProvider).go(WorkspaceScreen.exercise.path);
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.widgetWithText(ChoiceChip, 'Dictation'));
      await tap(find.widgetWithText(ChoiceChip, 'English passage'));
      const source =
          "Mia painted a boat. Mia painted a boat.\n\nShe didn't stop.";
      await tester.enterText(
        find.byKey(const ValueKey('dictation-prompt')),
        source,
      );
      await tester.pumpAndSettle();
      await tap(find.text('Review passage'));
      await tap(find.byKey(const ValueKey('checkup')));
      expect(find.text('Phrases'), findsNothing);
      await tap(find.text('Sentences').last);
      await tap(find.text('Short phrases'));
      await tap(find.byKey(const ValueKey('sentence')));
      await tap(find.text('Phrases').last);
      await tap(find.widgetWithText(OutlinedButton, 'Sentences'));
      expect(find.byKey(const ValueKey('sentence')), findsOneWidget);
      await tap(find.byKey(const ValueKey('sentence')));
      expect(find.text('Phrases'), findsNothing);
      await tap(find.text('Sentences').last);
      await tap(find.text('Short phrases'));
      final preview = find.textContaining('Preview exercise ·');
      await tap(preview);
      expect(find.text('1. Mia painted'), findsOneWidget);
      expect(find.byType(PracticeAudio), findsWidgets);
      final audio = tester.widget<PracticeAudio>(
        find.byType(PracticeAudio).first,
      );
      await audio.load(PracticeVoice.uk);
      await audio.load(PracticeVoice.uk);
      await audio.load(PracticeVoice.en);
      expect(tasks.previews, [
        const PassagePreview(
          word: 'Mia painted',
          voice: 'uk',
          punctuation: true,
        ),
        const PassagePreview(
          word: 'Mia painted',
          voice: 'en',
          punctuation: true,
        ),
      ]);
      expect(tasks.current, isNull);
      await tap(find.text('Blank answer sheet'));
      expect(find.text('1. Mia painted'), findsNothing);
      expect(find.text('1.'), findsOneWidget);
      await tap(preview);
      await tap(find.textContaining('Select words or phrases ·'));
      await tap(find.widgetWithText(FilterChip, 'Articles · a'));
      expect(
        tester
            .widget<FilterChip>(find.widgetWithText(FilterChip, 'a'))
            .selected,
        isTrue,
      );
      await tap(find.widgetWithText(FilterChip, 'Articles · a'));
      await tap(find.widgetWithText(FilterChip, 'Contractions'));
      expect(
        tester
            .widget<FilterChip>(find.widgetWithText(FilterChip, "didn't"))
            .selected,
        isFalse,
      );
      await tap(find.widgetWithText(FilterChip, "didn't"));
      await tap(find.text('Read punctuation'));
      for (final width in [320.0, 768.0, 1440.0]) {
        tester.view.physicalSize = Size(width, 944);
        for (final chinese in [true, false]) {
          scope.read(displayPreferencesProvider.notifier)
            ..setChinese(chinese)
            ..setDark(chinese);
          await tester.pumpAndSettle();
          expect(
            find.text(chinese ? '朗讀分段' : 'Reading chunks'),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
      }
      await tap(find.byTooltip('Save'));
      final draft = tasks.current!;
      expect(draft.script!.text, source);
      expect(draft.script!.start, 'sentence');
      expect(draft.script!.targets, ["painted", "boat", "didn't", "stop"]);
      expect(draft.script!.punctuation, isFalse);
      expect(draft.words.take(4), [
        'Mia painted',
        'a boat.',
        'Mia painted',
        'a boat.',
      ]);
      expect(HouseholdTask.fromJson(draft.toJson()).script, draft.script);
    },
  );

  testWidgets('English dictation counts characters and keeps the full sentence', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: true, childId: null));
    final tasks = _Tasks();
    final container = await _pumpApp(tester, session, tasks: tasks, width: 320);
    container.read(appRouterProvider).go(WorkspaceScreen.exercise.path);
    await tester.pumpAndSettle();

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.widgetWithText(ChoiceChip, 'Dictation'));
    final language = find.text('Language');
    final input = find.byKey(const ValueKey('dictation-prompt'));
    await tester.enterText(input, 'Hello\n你好');
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Use either Chinese or English'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Review word list'),
          )
          .onPressed,
      isNull,
    );
    await tester.enterText(input, 'Hello');
    await tester.pumpAndSettle();
    final english = find.text('English');
    expect(
      tester.getCenter(language).dy,
      closeTo(tester.getCenter(english).dy, 1),
    );
    final overLimit = "${List.filled(32, 'word').join(' ')}!!";
    await tester.enterText(input, '  $overLimit  ');
    await tester.pumpAndSettle();
    expect(
      find.text('Entry 1 has 161 characters. The limit is 160.'),
      findsOneWidget,
    );

    const sentence =
        'Take an umbrella with you when you walk to the café, because it might rain.';
    await tester.enterText(input, '  $sentence  ');
    await tester.pumpAndSettle();
    await tap(find.widgetWithText(FilledButton, 'Review word list'));
    await tap(find.byTooltip('Save'));
    expect(tasks.current!.subject, 'english');
    expect(tasks.current!.words, [sentence]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Today skeleton resolves to a retryable error', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: false, childId: 'child'));
    final pending = Completer<List<AssignedTask>>();
    final tasks = _Tasks()..assignmentResponse = pending.future;
    await _pumpApp(tester, session, tasks: tasks, settle: false);
    await tester.pump();
    expect(find.byType(LoadingSkeleton), findsOneWidget);

    pending.completeError(const IdentityFailure('NOT_FOUND'));
    await tester.pumpAndSettle();
    expect(find.byType(LoadingSkeleton), findsNothing);
    final retry = find.widgetWithText(OutlinedButton, 'Try again');
    expect(retry, findsOneWidget);
    tasks.assignmentResponse = Future.value([]);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(retry, findsNothing);
    expect(find.byType(LoadingSkeleton), findsNothing);
  });

  testWidgets('Exact school words use the same creator without an AI request', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: true, childId: null));
    final tasks = _Tasks();
    final container = await _pumpApp(tester, session, tasks: tasks);
    container.read(appRouterProvider).go(WorkspaceScreen.exercise.path);
    await tester.pumpAndSettle();

    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.widgetWithText(ChoiceChip, 'Dictation'));
    expect(find.text('Question types'), findsNothing);
    final words = find.byKey(const ValueKey('dictation-prompt'));
    await tester.ensureVisible(words);
    await tester.enterText(words, '下雨時，我帶雨傘。\n晴朗');
    await tester.pumpAndSettle();
    await tap(find.widgetWithText(FilledButton, 'Review word list'));
    expect(find.text('Edit generation settings'), findsNothing);
    expect(
      tester
          .widget<EditableText>(
            find.descendant(
              of: find.byKey(const ValueKey('exercise-title')),
              matching: find.byType(EditableText),
            ),
          )
          .focusNode
          .hasFocus,
      isFalse,
    );
    await tap(find.byTooltip('Save'));

    expect(tasks.current?.kind, 'dictation');
    expect(tasks.current?.words, ['下雨時，我帶雨傘。', '晴朗']);
    expect(tasks.current?.patterns, isFalse);
    expect(tasks.current?.voice, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Dictation sends selected references and reviews the words before saving',
    (tester) async {
      final session = _Session()..signedIn((isParent: true, childId: null));
      final tasks = _Tasks()
        ..readWordsResponse = (body) async {
          expect(body.words, ['cloud', 'rain']);
          expect(body.referencesAreNonPersonal, isTrue);
          expect(body.attachments.first.data, 'TGVuZ3RoIGFuZCB3aWR0aA==');
          return ['cloud', 'rain', 'garden'];
        };
      final scope = await _pumpApp(
        tester,
        session,
        tasks: tasks,
        sourcePicker: _SourcePicker(),
      );
      scope.read(appRouterProvider).go(WorkspaceScreen.exercise.path);
      await tester.pumpAndSettle();

      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(find.widgetWithText(ChoiceChip, 'Dictation'));
      await tester.enterText(
        find.byKey(const ValueKey('dictation-prompt')),
        'cloud\nrain',
      );
      await tap(find.byTooltip('Attach files'));
      await tap(find.widgetWithText(FilledButton, 'Review word list'));
      expect(find.byType(Dialog), findsNothing);
      for (final word in ['cloud', 'rain', 'garden']) {
        expect(find.text(word), findsOneWidget);
      }
      expect(tasks.current, isNull);
      final adaptive = find.widgetWithText(
        SwitchListTile,
        'Adaptive spelling practice',
      );
      expect(tester.widget<SwitchListTile>(adaptive).value, isTrue);
      await tap(adaptive);
      expect(tester.widget<SwitchListTile>(adaptive).value, isFalse);
      await tap(find.byTooltip('Save'));
      expect(tasks.current?.kind, 'dictation');
      expect(tasks.current?.patterns, isFalse);
      expect(tasks.current?.words, ['cloud', 'rain', 'garden']);
    },
  );

  testWidgets(
    'Sentence practice moves to English question types and restores',
    (tester) async {
      final previous = SharedPreferencesAsyncPlatform.instance;
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      addTearDown(() => SharedPreferencesAsyncPlatform.instance = previous);
      final session = _Session()..signedIn((isParent: true, childId: null));
      final scope = await _pumpApp(tester, session, width: 320);
      final router = scope.read(appRouterProvider);
      final settings = scope.read(exerciseCreationPreferencesProvider);
      await settings.write({
        'mode': 'sentences',
        'subject': 'math',
        'types': ['numeric_answer'],
        'count': 5,
      });
      router.go(WorkspaceScreen.exercise.path);
      await tester.pumpAndSettle();
      Finder choice(String label) => find.widgetWithText(ChoiceChip, label);
      Finder type(String label) => find.widgetWithText(FilterChip, label);
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      final sentence = type('Sentence practice');
      expect(choice('Sentence practice'), findsNothing);
      expect(tester.widget<ChoiceChip>(choice('Practice')).selected, isTrue);
      expect(
        tester.widget<ChoiceChip>(choice('English').first).selected,
        isTrue,
      );
      expect(tester.widget<FilterChip>(sentence).selected, isTrue);
      await tap(choice('10'));
      final saved = await settings.read();
      expect(saved['mode'], 'practice');
      expect(saved['types'], ['sentence_practice']);
      router.go(WorkspaceScreen.tasks.path);
      await tester.pumpAndSettle();
      router.go(WorkspaceScreen.exercise.path);
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(sentence).selected, isTrue);
      await tap(type('Short answer'));
      expect(tester.widget<FilterChip>(sentence).selected, isFalse);
      await tap(sentence);
      expect(tester.widget<FilterChip>(type('Short answer')).selected, isFalse);
      await tap(find.text('Select all standard types'));
      expect(tester.widget<FilterChip>(sentence).selected, isFalse);
      expect(tester.widget<FilterChip>(type('Single choice')).selected, isTrue);
      await tap(sentence);
      await tap(choice('Exam paper'));
      expect(sentence, findsNothing);
      expect(tester.widget<FilterChip>(type('Single choice')).selected, isTrue);
      await tap(choice('Practice'));
      await tap(sentence);
      await tap(choice('Science'));
      expect(sentence, findsNothing);
      expect(tester.widget<FilterChip>(type('Single choice')).selected, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Exercise creation restores settings across page visits', (
    tester,
  ) async {
    final previous = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = previous);
    final session = _Session()..signedIn((isParent: true, childId: null));
    final scope = await _pumpApp(tester, session, width: 900);
    final router = scope.read(appRouterProvider);
    final prompt = find.byKey(const ValueKey('exercise-prompt'));
    Finder chip(String value) => find.widgetWithText(ChoiceChip, value);
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    router.go(WorkspaceScreen.exercise.path);
    await tester.pumpAndSettle();
    for (final value in ['Exam paper', 'Science', 'P5', '20', 'Hard']) {
      await tap(chip(value));
    }
    await tap(find.text('Advanced settings'));
    await tap(find.widgetWithText(SwitchListTile, 'Shuffle answer options'));
    await tester.ensureVisible(prompt);
    await tester.enterText(prompt, 'A temporary brief');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    router.go(WorkspaceScreen.tasks.path);
    await tester.pumpAndSettle();
    router.go(WorkspaceScreen.exercise.path);
    await tester.pumpAndSettle();

    for (final value in ['Exam paper', 'Science', 'P5', '20', 'Hard']) {
      expect(tester.widget<ChoiceChip>(chip(value).first).selected, isTrue);
    }
    expect(
      tester
          .widget<SwitchListTile>(
            find.widgetWithText(SwitchListTile, 'Shuffle answer options'),
          )
          .value,
      isTrue,
    );
    expect(tester.widget<TextField>(prompt).controller!.text, isEmpty);
  });

  testWidgets(
    'Dictation scans the confirmed crop and skips a cancelled photo',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final session = _Session()..signedIn((isParent: true, childId: null));
      final picker = _DictationPhotoPicker();
      final scans = <DictationReferenceRequest>[];
      final tasks = _Tasks()
        ..readWordsResponse = (body) async {
          scans.add(body);
          if (body.words.isNotEmpty) {
            throw const IdentityFailure('DICTATION_MIXED_LANGUAGE');
          }
          return ['cloud'];
        };
      final scope = await _pumpApp(
        tester,
        session,
        tasks: tasks,
        sourcePicker: picker,
      );
      scope.read(appRouterProvider).go(WorkspaceScreen.exercise.path);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Dictation'));
      await tester.pumpAndSettle();

      Future<void> waitFor(Finder finder) async {
        for (var i = 0; i < 30 && finder.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 40));
        }
        expect(finder, findsOneWidget);
        await tester.pump(const Duration(milliseconds: 350));
      }

      final use = find.text('Use crop');
      await tester.tap(find.byTooltip('Take photo'));
      await waitFor(use);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(scans, isEmpty);
      expect(find.text('Page.jpg'), findsNothing);

      await tester.tap(find.byTooltip('Upload image'));
      await waitFor(use);
      final topLeft = find.byKey(const ValueKey('dictation-crop-corner-0'));
      final bottomLeft = find.byKey(const ValueKey('dictation-crop-corner-3'));
      expect(topLeft.hitTestable(), findsOneWidget);
      final originalCorner = tester.getCenter(topLeft);
      await tester.timedDrag(
        topLeft,
        const Offset(90, 24),
        const Duration(milliseconds: 300),
      );
      await tester.pump();
      expect(tester.getCenter(topLeft).dx, greaterThan(originalCorner.dx));
      await tester.timedDrag(
        bottomLeft,
        const Offset(78, -10),
        const Duration(milliseconds: 300),
      );
      await tester.pump();
      await tester.tap(use);
      await waitFor(find.text('Page.jpg'));
      expect(scans, isEmpty);
      expect(
        find.textContaining('AI receives the original files'),
        findsNothing,
      );
      final review = find.widgetWithText(FilledButton, 'Review word list');
      final input = find.byKey(const ValueKey('dictation-prompt'));
      await tester.ensureVisible(input);
      await tester.enterText(input, '中文');
      await tester.pumpAndSettle();
      await tester.ensureVisible(review);
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(scans, hasLength(1));
      expect(scans.single.words, ['中文']);
      final mismatch = find.textContaining('Use either Chinese or English');
      expect(mismatch, findsOneWidget);
      await tester.ensureVisible(input);
      await tester.enterText(input, '');
      await tester.pumpAndSettle();
      expect(mismatch, findsNothing);
      await tester.ensureVisible(review);
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(scans, hasLength(2));
      expect(scans.last.words, isEmpty);
      final attachment = scans.last.attachments.single;
      expect(attachment.data, scans.first.attachments.single.data);
      expect(attachment.mime, 'image/jpeg');
      final cropped = raster.decodeJpg(base64Decode(attachment.data))!;
      expect(cropped.width, lessThan(160));
      expect(cropped.getPixel(0, cropped.height ~/ 2).g, greaterThan(220));
      expect(find.text('cloud'), findsOneWidget);
      expect(find.text('English'), findsOneWidget);
    },
  );

  testWidgets(
    'Library resumes background generation and retries a partial draft',
    (tester) async {
      final session = _Session()..signedIn((isParent: true, childId: null));
      const job = ExerciseDraftJob(
        id: 'background-job',
        subject: 'math',
        state: 'queued',
        version: 1,
        requested: 3,
        saved: 0,
        canRetry: false,
        notify: false,
      );
      final tasks = _Tasks()..generation = job;
      final scope = await _pumpApp(
        tester,
        session,
        tasks: tasks,
        width: 320,
        textScale: 2,
        settle: false,
      );
      final router = scope.read(appRouterProvider);
      router.go(WorkspaceScreen.tasks.path);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Queued for generation'), findsOneWidget);
      router.go('/identity/settings');
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      tasks.current = const HouseholdTask(
        id: 'partial-library-task',
        kind: 'practice',
        subject: 'math',
        title: 'Ribbon lengths',
        reviewed: false,
        version: 1,
      );
      tasks.generation = job.copyWith(
        taskId: tasks.current!.id,
        state: 'partial',
        saved: 1,
        canRetry: true,
      );
      router.go(WorkspaceScreen.tasks.path);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Ribbon lengths'), findsOneWidget);
      expect(find.textContaining('1 of 3 questions ready'), findsOneWidget);
      final retry = find.byTooltip('Retry missing questions');
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tasks.lastRetry?.version, 1);
      expect(find.textContaining('Queued for generation'), findsOneWidget);
      expect(find.byTooltip('Retry missing questions'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final width in [320.0, 720.0, 1024.0]) {
    testWidgets(
      'Exam question types follow the subject at ${width.toInt()}px',
      (tester) async {
        final session = _Session()..signedIn((isParent: true, childId: null));
        final scope = await _pumpApp(
          tester,
          session,
          width: width,
          textScale: width == 320 ? 2 : 1,
        );
        scope.read(appRouterProvider).go(WorkspaceScreen.exercise.path);
        await tester.pumpAndSettle();

        Future<void> tap(Finder target) async {
          await tester.ensureVisible(target);
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        await tap(find.widgetWithText(ChoiceChip, 'Exam paper'));
        final numeric = find.widgetWithText(FilterChip, 'Numerical answer');
        final diagram = find.widgetWithText(FilterChip, 'Label a diagram');
        final handwriting = find.widgetWithText(FilterChip, 'Handwriting');
        expect(numeric, findsOneWidget);
        expect(diagram, findsNothing);
        await tap(numeric);
        await tap(find.widgetWithText(ChoiceChip, 'Chinese'));
        expect(handwriting, findsOneWidget);
        expect(tester.widget<FilterChip>(numeric).selected, isTrue);
        await tap(numeric);
        expect(numeric, findsNothing);
        await tap(find.widgetWithText(ActionChip, 'More types'));
        expect(numeric, findsOneWidget);
        expect(diagram, findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey('exercise-prompt')),
          'Practise sharing items into equal groups.',
        );
        final selectAll = find.widgetWithText(CheckboxListTile, 'Select all');
        await tap(selectAll);
        expect(tester.widget<CheckboxListTile>(selectAll).value, isTrue);
        expect(
          tester
              .widgetList<FilterChip>(find.byType(FilterChip))
              .every((chip) => chip.selected),
          isTrue,
        );
        expect(find.widgetWithText(FilterChip, 'Dictation'), findsNothing);
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Generate exercises'),
              )
              .onPressed,
          isNotNull,
        );
        await tap(selectAll);
        expect(tester.widget<CheckboxListTile>(selectAll).value, isFalse);
        expect(
          tester
              .widgetList<FilterChip>(find.byType(FilterChip))
              .every((chip) => !chip.selected),
          isTrue,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Generate exercises'),
              )
              .onPressed,
          isNull,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'attachments preview and remove independently and generation sends selected files',
    (tester) async {
      final session = _Session()..signedIn((isParent: true, childId: null));
      final tasks = _Tasks()
        ..draftResponse = (body) async {
          expect(body.prompt, 'Add two digit numbers with carrying');
          expect(body.counts, {'single_choice': 7});
          expect(body.referencesAreNonPersonal, isTrue);
          expect(body.attachments, [
            const DraftAttachment(
              mime: 'text/plain',
              data: 'TGVuZ3RoIGFuZCB3aWR0aA==',
            ),
          ]);
          return const HouseholdTask(
            id: 'from-file',
            title: 'Adding numbers',
            kind: 'practice',
            subject: 'math',
          );
        };
      final scope = await _pumpApp(
        tester,
        session,
        tasks: tasks,
        sourcePicker: _SourcePicker(),
      );
      scope.read(appRouterProvider).go(WorkspaceScreen.exercise.path);
      await tester.pumpAndSettle();

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.byTooltip('Attach files'));
      await tap(find.widgetWithText(InputChip, 'Synthetic worksheet.txt'));
      expect(find.text('Length and width'), findsOneWidget);
      await tap(find.text('Close'));
      await tap(find.byTooltip('Remove Remove this.txt'));
      expect(find.text('Remove this.txt'), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('exercise-prompt')),
        'Add two digit numbers with carrying',
      );
      await tap(find.widgetWithText(ChoiceChip, 'Custom'));
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Custom'), findsNothing);
      final count = find.byKey(const ValueKey('exercise-custom-count'));
      expect(tester.widget<TextField>(count).focusNode!.hasFocus, isTrue);
      await tester.enterText(count, '51');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Generate exercises'),
            )
            .onPressed,
        isNull,
      );
      await tester.enterText(count, '7');
      await tester.pumpAndSettle();
      await tap(find.widgetWithText(FilledButton, 'Generate exercises'));
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Adding numbers'), findsOneWidget);
    },
  );

  testWidgets(
    'exercise review navigates existing rows and protects unsaved changes',
    (tester) async {
      final session = _Session()..signedIn((isParent: true, childId: null));
      session.repository.profiles.add(
        const Child(id: 'child', alias: 'Sample Child', grade: 5),
      );
      final tasks = _Tasks()
        ..current = const HouseholdTask(
          id: 'edit-me',
          title: 'Word review',
          kind: 'practice',
          subject: 'english',
          questions: [
            PracticeQuestionDraft(
              format: 'multiple_choice',
              prompt: 'Pick the nouns.',
              choices: ['Apple', 'Run', 'House'],
              correctChoices: [0, 2],
            ),
            PracticeQuestionDraft(
              format: 'short_answer',
              prompt: 'How many syllables are in piano?',
              answer: 'three',
            ),
          ],
        );
      final scope = await _pumpApp(tester, session, tasks: tasks, width: 1440);
      final router = scope.read(appRouterProvider);
      router.go(WorkspaceScreen.tasks.path);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Word review'));
      await tester.pumpAndSettle();
      final title = find.descendant(
        of: find.byKey(const ValueKey('exercise-title')),
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(title).focusNode.hasFocus, isFalse);
      expect(
        tester.widget<EditableText>(title).controller.selection.isCollapsed,
        isTrue,
      );
      final subject = find.widgetWithText(Badge, 'English');
      final previous = find.byTooltip('Previous question');
      final question = find.text('Question');
      final type = find.widgetWithText(Badge, 'Multiple choice');
      final jumpField = find.descendant(
        of: find.byType(QuestionNavigator),
        matching: find.byType(TextField),
      );
      for (final width in [390.0, 768.0, 1440.0]) {
        tester.view.physicalSize = Size(width, 944);
        await tester.pumpAndSettle();
        expect(
          tester.getTopRight(subject).dx,
          lessThan(tester.getTopLeft(previous).dx),
        );
        expect(
          tester.getCenter(subject).dy,
          closeTo(tester.getCenter(previous).dy, 1),
        );
        expect(
          tester.getSize(subject).height,
          tester.getSize(jumpField).height,
        );
        expect(
          tester.getTopRight(question).dx,
          lessThan(tester.getTopLeft(type).dx),
        );
        expect(
          tester.getCenter(question).dy,
          closeTo(tester.getCenter(type).dy, 1),
        );
        expect(
          find.descendant(
            of: find.byType(TaskEditor),
            matching: find.byType(Divider),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
      expect(find.byType(Checkbox), findsNWidgets(3));
      final boxes = tester.widgetList<Checkbox>(find.byType(Checkbox));
      expect(boxes.map((box) => box.value), [true, false, true]);
      final promptField = find.widgetWithText(TextFormField, 'Pick the nouns.');
      await tester.enterText(promptField, 'Pick all the nouns.');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Preview exercise'));
      await tester.pumpAndSettle();
      final preview = find.byType(Dialog);
      Finder within(Finder match) =>
          find.descendant(of: preview, matching: match);
      for (final width in [390.0, 768.0, 1440.0]) {
        tester.view.physicalSize = Size(width, 944);
        await tester.pumpAndSettle();
        expect(within(find.text('Pick all the nouns.')), findsOneWidget);
        expect(
          within(find.widgetWithText(OutlinedButton, 'Apple')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
      await tester.tap(within(find.text('Run')));
      await tester.pumpAndSettle();
      expect(within(find.text('Correct answer')), findsNothing);
      await tester.tap(within(find.text('Next')));
      await tester.pumpAndSettle();
      expect(
        within(find.text('How many syllables are in piano?')),
        findsOneWidget,
      );
      await tester.tap(within(find.text('Done')));
      await tester.pumpAndSettle();
      expect(tasks.current?.questions.first.prompt, 'Pick the nouns.');
      expect(find.text('Pick all the nouns.'), findsOneWidget);
      expect(tester.widget<EditableText>(title).focusNode.hasFocus, isFalse);
      final number = find.descendant(
        of: find.byType(QuestionNavigator),
        matching: find.byType(TextField),
      );
      await tester.enterText(number, '2');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();
      expect(find.text('How many syllables are in piano?'), findsOneWidget);
      expect(find.text('Add question'), findsNothing);
      router.go(WorkspaceScreen.overview.path);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Unsaved changes'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('How many syllables are in piano?'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard changes'));
      await tester.pumpAndSettle();
      expect(find.byType(QuestionNavigator), findsNothing);
      tasks.assignment = const AssignedTask(
        id: 'pending-edit',
        taskId: 'edit-me',
        taskVersion: 1,
        childId: 'child',
        kind: 'practice',
        subject: 'english',
        title: 'Word review',
      );
      router.go(WorkspaceScreen.overview.path);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(StatCard, 'Pending'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Word review'));
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(title).focusNode.hasFocus, isFalse);
      expect(
        tester.widget<EditableText>(title).controller.selection.isCollapsed,
        isTrue,
      );
    },
  );

  testWidgets(
    'ordering chips change the key and keep the original items in place',
    (tester) async {
      final session = _Session()..signedIn((isParent: true, childId: null));
      final tasks = _Tasks()
        ..current = const HouseholdTask(
          id: 'order-draft',
          title: 'Kitchen steps',
          kind: 'practice',
          subject: 'english',
          questions: [
            PracticeQuestionDraft(
              format: 'ordering',
              prompt: 'Put the kitchen steps in order.',
              choices: ['Mix', 'Pour', 'Bake'],
              correctChoices: [1, 0, 2],
            ),
          ],
        );
      final scope = await _pumpApp(tester, session, tasks: tasks);
      scope
          .read(appRouterProvider)
          .go('${WorkspaceScreen.exercise.path}?id=order-draft');
      await tester.pumpAndSettle();
      final first = find.widgetWithText(ActionChip, '1. Pour');
      final last = find.widgetWithText(ActionChip, '3. Bake');
      final second = find.widgetWithText(ActionChip, '2. Mix');
      expect(
        tester.getTopLeft(second).dy,
        greaterThan(tester.getTopLeft(first).dy),
      );
      for (final width in [768.0, 1440.0]) {
        tester.view.physicalSize = Size(width, 944);
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(second).dy, tester.getTopLeft(first).dy);
        expect(tester.takeException(), isNull);
      }
      tester.view.physicalSize = const Size(390, 944);
      await tester.pumpAndSettle();
      await tester.ensureVisible(last);
      final drag = await tester.startGesture(tester.getCenter(last));
      await tester.pump(const Duration(milliseconds: 600));
      await drag.moveTo(tester.getCenter(first));
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ActionChip, '1. Bake'), findsOneWidget);
      final save = find.byTooltip('Save');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      final item = tasks.current!.questions.single;
      expect(item.choices, ['Mix', 'Pour', 'Bake']);
      expect(item.correctChoices, [2, 1, 0]);
    },
  );

  testWidgets(
    'matching, classification and word banks adapt and preserve edited keys',
    (tester) async {
      final session = _Session()..signedIn((isParent: true, childId: null));
      final tasks = _Tasks()
        ..current = const HouseholdTask(
          id: 'radio-draft',
          title: 'Animal words',
          kind: 'practice',
          subject: 'english',
          questions: [
            PracticeQuestionDraft(
              format: 'matching',
              prompt: 'Match each animal with its movement.',
              choices: ['Fish', 'Horse'],
              targets: ['Swim', 'Gallop'],
              correctChoices: [0, 1],
            ),
            PracticeQuestionDraft(
              format: 'word_bank',
              prompt: 'A ____ is a large bird.',
              choices: ['hawk', 'frog'],
              correctChoices: [1],
            ),
            PracticeQuestionDraft(
              format: 'word_bank',
              prompt: 'A frog can ____. A bird can ____.',
              choices: ['jump', 'fly'],
              correctChoices: [0, 0],
            ),
            PracticeQuestionDraft(
              format: 'classification',
              prompt: 'Sort each word by its role in a sentence.',
              choices: ['Stone', 'Jump', 'Run'],
              targets: ['Noun', 'Verb'],
              correctChoices: [0, 1, 1],
            ),
            PracticeQuestionDraft(
              format: 'fill_blank',
              prompt: 'An object falls because of ____.',
              answer: 'gravity',
              variants: ['the force of gravity'],
            ),
          ],
        );
      final scope = await _pumpApp(
        tester,
        session,
        tasks: tasks,
        width: 320,
        textScale: 2,
      );
      scope
          .read(appRouterProvider)
          .go('${WorkspaceScreen.exercise.path}?id=radio-draft');
      await tester.pumpAndSettle();

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      final item = find.widgetWithText(TextFormField, 'Fish');
      final match = find.widgetWithText(OutlinedButton, 'Swim');
      for (final (width, scale) in [(320.0, 2.0), (390.0, 1.0)]) {
        tester.view.physicalSize = Size(width, 944);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(match).dy,
          greaterThan(tester.getTopLeft(item).dy),
        );
        expect(find.text('Item'), findsNothing);
        expect(find.text('Matches'), findsNothing);
      }
      for (final width in [768.0, 1440.0]) {
        tester.view.physicalSize = Size(width, 944);
        tester.platformDispatcher.textScaleFactorTestValue = 1;
        await tester.pumpAndSettle();
        expect(find.text('Item'), findsOneWidget);
        expect(find.text('Matches'), findsOneWidget);
        expect(
          tester.getTopLeft(match).dx,
          greaterThan(tester.getTopRight(item).dx),
        );
        expect(
          tester.getCenter(match).dy,
          closeTo(tester.getCenter(item).dy, 2),
        );
        expect(tester.takeException(), isNull);
      }
      tester.view.physicalSize = const Size(320, 944);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await tester.pumpAndSettle();
      await tap(match);
      expect(find.byType(Dialog), findsOneWidget);
      await tester.tapAt(const Offset(4, 100));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);

      final next = find.byTooltip('Next question');
      await tap(next);
      await tap(find.byTooltip('Mark option 1 correct'));
      await tap(next);
      expect(find.text('Blank 2'), findsOneWidget);
      await tap(find.widgetWithText(OutlinedButton, 'jump').last);
      await tap(find.widgetWithText(ListTile, 'fly'));
      await tap(next);
      expect(find.text('Categories'), findsOneWidget);
      final category = find.widgetWithText(OutlinedButton, 'Noun');
      final source = find.widgetWithText(TextFormField, 'Stone');
      expect(
        tester.getTopLeft(category).dy,
        greaterThan(tester.getTopLeft(source).dy),
      );
      tester.view.physicalSize = const Size(1440, 944);
      tester.platformDispatcher.textScaleFactorTestValue = 1;
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(category).dx,
        greaterThan(tester.getTopRight(source).dx),
      );
      await tap(next);
      expect(find.text('Also accept'), findsOneWidget);
      expect(
        find.widgetWithText(TextFormField, 'the force of gravity'),
        findsOneWidget,
      );
      await tap(find.byTooltip('Save'));
      expect(tasks.current!.questions.map((q) => q.correctChoices).toList(), [
        [0, 1],
        [0],
        [0, 1],
        [0, 1, 1],
        [],
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('exercise chips send selected settings and preserve the prompt', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: true, childId: null));
    var calls = 0;
    final tasks = _Tasks()
      ..draftResponse = (request) async {
        expect(request.prompt, 'Practise grammar with everyday examples.');
        expect(request.language, 'en');
        expect(request.subject, 'other');
        expect(request.difficulty, 'medium');
        expect(request.questionCount, 15);
        expect(request.guidance, isTrue);
        expect(request.counts, {
          'single_choice': 1,
          'matching': 1,
          'error_correction': 1,
        });
        if (++calls == 1) throw const IdentityFailure('PRACTICE_DRAFT_FAILED');
        return const HouseholdTask(
          id: 'library-set',
          title: 'Grammar example',
          kind: 'practice',
          subject: 'other',
          version: 1,
          reviewed: false,
          questions: [
            PracticeQuestionDraft(
              format: 'matching',
              prompt: 'Match the words to their categories.',
              choices: ['Cat', 'Run'],
              targets: ['Verb', 'Noun'],
              correctChoices: [1, 0],
            ),
          ],
        );
      };
    final container = await _pumpApp(tester, session, tasks: tasks);
    final preferences = container.read(displayPreferencesProvider.notifier);
    container.read(appRouterProvider).go(WorkspaceScreen.exercise.path);
    for (final width in [390.0, 768.0, 1440.0, 320.0]) {
      tester.view.physicalSize = Size(width, 944);
      preferences.setChinese(width == 320);
      tester.platformDispatcher.textScaleFactorTestValue = width == 320 ? 2 : 1;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.byWidgetPredicate((widget) => widget is DropdownButtonFormField),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('exercise-prompt')), findsOneWidget);
    }
    tester.view.physicalSize = const Size(390, 944);
    tester.platformDispatcher.textScaleFactorTestValue = 1;
    preferences.setChinese(false);
    await tester.pumpAndSettle();

    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    const prompt = ValueKey('exercise-prompt');
    await tester.enterText(
      find.byKey(prompt),
      'Practise grammar with everyday examples.',
    );
    await tap(find.widgetWithText(ChoiceChip, 'Other'));
    await tap(find.widgetWithText(ActionChip, 'More types'));
    await tap(find.widgetWithText(FilterChip, 'Matching'));
    await tap(find.widgetWithText(FilterChip, 'Error correction'));
    await tap(find.widgetWithText(ChoiceChip, '15'));
    await tap(find.widgetWithText(ChoiceChip, 'Medium'));
    await tap(find.text('Advanced settings'));
    await tap(find.widgetWithText(ChoiceChip, 'English').last);
    await tap(find.widgetWithText(ChoiceChip, 'Let AI decide'));
    await tap(
      find.widgetWithText(SwitchListTile, 'Include hints and explanations'),
    );
    await tap(find.widgetWithText(FilledButton, 'Generate exercises'));
    expect(calls, 1);
    expect(
      tester.widget<TextField>(find.byKey(prompt)).controller?.text,
      'Practise grammar with everyday examples.',
    );
    await tap(find.widgetWithText(FilledButton, 'Generate exercises'));
    expect(calls, 2);
    await tap(find.text('Grammar example'));
    expect(find.text('Cat'), findsOneWidget);
    expect(find.text('Noun'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('child privacy requires typing the matching name', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: true, childId: null));
    final privacy = _Privacy(automaticCleanup: true);
    addTearDown(session.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          privacyRepositoryProvider.overrideWith((_) async => privacy),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ChildPrivacy(
              session: session,
              child: 'child',
              alias: 'Sample Child',
              onDeleted: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Retention settings'), findsOneWidget);
    await tester.tap(find.text('Delete child profile'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    final confirm = find.widgetWithText(FilledButton, 'Delete child profile');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'Sample Child');
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(privacy.deletion, 'Sample Child');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'parent can resend verification after password sign-in without retyping',
    (tester) async {
      final session = _Session();
      final scope = await _pumpApp(tester, session, width: 320);
      final password = find.byType(TextField).last;
      final resend = find.widgetWithText(
        TextButton,
        'Resend verification email',
      );
      expect(resend, findsNothing);
      await tester.enterText(
        find.byType(TextField).first,
        ' parent@example.test ',
      );
      await tester.enterText(password, 'wrong');
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();
      expect(resend, findsNothing);
      await tester.enterText(password, 'synthetic-password');
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Verify your email'), findsOneWidget);
      expect(tester.widget<TextField>(password).controller!.text, isEmpty);
      expect(session.repository.resendCount, 0);
      await tester.ensureVisible(resend);
      await tester.tap(resend);
      await tester.pump();
      expect(tester.widget<TextButton>(resend).onPressed, isNull);
      expect(tester.widget<TextField>(password).controller!.text, isEmpty);
      session.repository.verification.complete(true);
      await tester.pumpAndSettle();
      expect(session.repository.resendCount, 1);
      expect(find.textContaining('inbox and spam folder'), findsOneWidget);
      expect(session.actor, isNull);
      for (final width in [320.0, 768.0, 1440.0]) {
        tester.view.physicalSize = Size(width, 944);
        scope.read(displayPreferencesProvider.notifier).setChinese(true);
        await tester.pumpAndSettle();
        expect(find.text('重發驗證電郵'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      scope.read(displayPreferencesProvider.notifier).setChinese(false);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Child'));
      await tester.pumpAndSettle();
      expect(resend, findsNothing);
      expect(session.repository.discarded, isTrue);
    },
  );
  testWidgets(
    'Google verification uses the chosen account and clears after verification',
    (tester) async {
      final session = _Session();
      await _pumpApp(tester, session);
      final resend = find.text('Resend verification email');
      await tester.tap(find.text('Continue with Google'));
      await tester.pump();
      session.repository.popup.completeError(
        VerificationRequired(
          'EMAIL_VERIFICATION_REQUIRED',
          session.repository.pendingVerification,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('parent@example.test'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        isEmpty,
      );
      await tester.tap(resend);
      session.repository.verification.complete(false);
      await tester.pumpAndSettle();
      expect(session.repository.resendCount, 1);
      expect(resend, findsNothing);
      expect(find.textContaining('already verified'), findsOneWidget);
      expect(session.repository.discarded, isTrue);
      expect(session.actor, isNull);
    },
  );
  testWidgets(
    'duplicate registration returns to Google sign-in and clears the password',
    (tester) async {
      final session = _Session();
      session.repository.registrationFailure = 'ACCOUNT_EXISTS';
      await _pumpApp(tester, session, width: 320);
      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).first,
        'parent@example.test',
      );
      await tester.enterText(find.byType(TextField).last, 'synthetic-password');
      await tester.tap(find.widgetWithText(FilledButton, 'Create an account'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Add password in Settings'), findsOneWidget);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField).last).controller!.text,
        isEmpty,
      );
      expect(session.actor, isNull);
    },
  );

  testWidgets(
    'registration starts separately and clears the password on return',
    (tester) async {
      final session = _Session();
      await _pumpApp(tester, session, width: 1440);
      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();
      expect(session.repository.registeredEmail, isNull);
      expect(find.text('Welcome back'), findsNothing);
      await tester.enterText(
        find.byType(TextField).first,
        'parent@example.test',
      );
      await tester.enterText(find.byType(TextField).last, 'example-password');
      await tester.tap(find.widgetWithText(FilledButton, 'Create an account'));
      await tester.pumpAndSettle();
      expect(session.repository.registeredEmail, 'parent@example.test');
      expect(find.text('Resend verification email'), findsOneWidget);
      await tester.enterText(
        find.byType(TextField).first,
        'different@example.test',
      );
      await tester.pumpAndSettle();
      expect(find.text('Resend verification email'), findsNothing);
      expect(session.repository.discarded, isTrue);
      expect(find.text('Welcome back'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField).last).controller!.text,
        isEmpty,
      );
      await tester.tap(find.text('Child'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Parent'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        isEmpty,
      );
      expect(session.actor, isNull);
    },
  );

  testWidgets('an owner can add the first child directly from Progress', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: true, childId: null));
    final container = await _pumpApp(tester, session);
    container.read(appRouterProvider).go(WorkspaceScreen.overview.path);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add child'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Jamie');
    await tester.tap(find.text('Save profile'));
    await tester.pumpAndSettle();
    expect(find.text('Jamie'), findsOneWidget);
    await tester.tap(find.text('Switch to child'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a child'), findsOneWidget);
    expect(session.actor?.isParent, isTrue);
  });

  testWidgets('Library lets parents clear an empty search in one tap', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: true, childId: null));
    final tasks = _Tasks()
      ..current = const HouseholdTask(
        id: 'book',
        title: 'Book club',
        subject: 'english',
        kind: 'dictation',
      );
    final container = await _pumpApp(tester, session, tasks: tasks);
    container.read(appRouterProvider).go(WorkspaceScreen.tasks.path);
    await tester.pumpAndSettle();
    final search = find.widgetWithText(TextField, 'Search activities');
    await tester.enterText(search, 'no match');
    await tester.pumpAndSettle();
    expect(find.text('Book club'), findsNothing);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('Book club'), findsOneWidget);
    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Question or word content'),
      'No match',
    );
    await tester.tap(find.text('Apply filters'));
    await tester.pumpAndSettle();
    expect(find.text('Book club'), findsNothing);
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect(find.text('Book club'), findsOneWidget);
  });

  testWidgets(
    'Today highlights unfinished work and keeps the filter across reviews',
    (tester) async {
      final session = _Session()..signedIn((isParent: false, childId: 'child'));
      session.repository.reviewCount = 1;
      final today = AssignedTask(
        id: 'a',
        taskId: 'exercise',
        taskVersion: 1,
        childId: 'child',
        kind: 'practice',
        practiceId: 'private-set',
        subject: 'science',
        title: 'The planets in our solar system',
        dueOn: familyToday(),
      );
      final tasks = _Tasks()
        ..assignmentResponse = Future.value([
          today.copyWith(
            id: 'b',
            title: 'Stars',
            completedAt: DateTime.utc(2026),
          ),
          today,
          today.copyWith(id: 'c', title: 'Moons', dueOn: null),
        ]);
      final scope = await _pumpApp(tester, session, width: 320, tasks: tasks);
      expect(find.text('1 of 2 completed'), findsOneWidget);
      expect(find.text('Moons'), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Open practice'), findsNothing);
      expect(find.text('Stars'), findsOneWidget);
      expect(find.text('Completed · 1'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text(today.title)).dy,
        lessThan(tester.getTopLeft(find.text('Stars')).dy),
      );
      await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
      await tester.pumpAndSettle();
      expect(find.text('Moons'), findsOneWidget);
      await tester.tap(find.text('Reviews · 1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tasks'));
      await tester.pumpAndSettle();
      expect(find.text('Moons'), findsOneWidget);
      for (final width in [320.0, 390.0, 600.0, 768.0, 1440.0]) {
        tester.view.physicalSize = Size(width, 944);
        tester.platformDispatcher.textScaleFactorTestValue = width == 320
            ? 2
            : 1;
        scope
            .read(displayPreferencesProvider.notifier)
            .setChinese(width == 768);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      tasks.assignmentResponse = Future.value([]);
      scope.invalidate(childTasksProvider(session, 'child'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open reviews'));
      await tester.pumpAndSettle();
      expect(find.text('No reviews are due.'), findsOneWidget);
    },
  );

  testWidgets('sign-in role tabs and display settings need no session', (
    tester,
  ) async {
    final session = _Session();
    await _pumpApp(tester, session, width: 320, textScale: 2);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Preview workspace'), findsNothing);
    await tester.tap(find.text('Child'));
    await tester.pumpAndSettle();
    expect(find.text('Ask a parent for an 8-digit code'), findsOneWidget);
    expect(find.text('Pairing code'), findsOneWidget);
    final code = find.byType(TextField);
    expect(tester.widget<TextField>(code).keyboardType, TextInputType.number);
    FilledButton connect() => tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Connect device'),
    );
    await tester.enterText(code, '012 34x56');
    await tester.pump();
    expect(connect().onPressed, isNull);
    await tester.enterText(code, '012345678');
    await tester.pump();
    expect(tester.widget<TextField>(code).controller!.text, '01234567');
    expect(connect().onPressed, isNotNull);
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Theme'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.light,
    );
    await tester.tap(find.byTooltip('Language'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).locale?.languageCode,
      'zh',
    );
    expect(session.actor, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Google waiting and cancellation stay in the outlined control', (
    tester,
  ) async {
    final session = _Session();
    await _pumpApp(tester, session);
    await tester.tap(find.text('Continue with Google'));
    await tester.pump();
    final cancel = find.widgetWithText(TextButton, 'Cancel');
    expect(cancel, findsOneWidget);
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(session.repository.cancelled, isTrue);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(session.actor, isNull);
  });

  testWidgets('Today opens assigned practice with adaptive Back', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: false, childId: 'child'));
    final tasks = _Tasks()
      ..assignment = const AssignedTask(
        id: 'practice-assignment',
        taskId: 'library-set',
        taskVersion: 1,
        childId: 'child',
        kind: 'practice',
        subject: 'math',
        title: 'Number practice',
        practiceId: 'private-set',
      );
    await _pumpApp(tester, session, tasks: tasks, width: 768);
    await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Number practice'));
    await tester.pumpAndSettle();
    expect(find.text('38 + 47 = ?'), findsOneWidget);

    for (final width in [768.0, 1440.0, 390.0]) {
      tester.view.physicalSize = Size(width, 944);
      await tester.pumpAndSettle();
      expect(find.byType(BackButton), findsOneWidget);
      expect(find.text('38 + 47 = ?'), findsOneWidget);
      if (width >= 768) expect(find.text('Today'), findsOneWidget);
      expect(
        tester
            .widget<Scaffold>(find.byType(Scaffold).first)
            .bottomNavigationBar,
        isNull,
      );
    }

    final input = find.widgetWithText(TextField, 'Your answer');
    tasks.failDraft = true;
    await tester.enterText(input, '85');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Answer saved'), findsNothing);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, '85');
    tasks.failDraft = false;
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(tasks.savedDraft, '85');
    expect(find.text('38 + 47 = ?'), findsNothing);
    expect(find.text('Number practice'), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    expect(find.byType(WorkspaceShell), findsOneWidget);
  });

  final editorWidths = ValueVariant<double>({360, 768, 1200});
  testWidgets(
    'The dictation editor opens a worksheet page with unsaved words',
    (tester) async {
      final identity = _Session()..signedIn((isParent: true, childId: null));
      final tasks = _Tasks()
        ..current = const HouseholdTask(
          id: 'weather',
          title: 'Weather words',
          version: 1,
          kind: 'dictation',
          subject: 'chinese',
          language: 'zh-HK',
          words: ['雨傘', '晴朗'],
          audioReady: 4,
          audioTotal: 4,
          audioClips: [
            AudioIssue(position: 0, voice: 'yue'),
            AudioIssue(position: 0, voice: 'cmn'),
            AudioIssue(position: 1, voice: 'yue'),
            AudioIssue(position: 1, voice: 'cmn'),
          ],
        );
      final scope = await _pumpApp(
        tester,
        identity,
        tasks: tasks,
        width: editorWidths.currentValue!,
      );
      final router = scope.read(appRouterProvider);
      router.go('${WorkspaceScreen.exercise.path}?id=weather');
      await tester.pumpAndSettle();
      Finder toolbar(String label) => find.descendant(
        of: find.byType(AppBar),
        matching: find.byTooltip(label),
      );
      expect(toolbar('Save'), findsOneWidget);
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isFalse,
      );
      expect(find.text('Audio ready'), findsNothing);
      expect(find.byType(Badge), findsNothing);
      expect(find.text('粵'), findsOneWidget);
      expect(find.text('普'), findsOneWidget);
      await tester.tap(find.text('晴朗'));
      await tester.pumpAndSettle();
      expect(find.byType(EditableText), findsNWidgets(2));
      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      expect(find.byType(EditableText), findsOneWidget);
      await tester.tap(find.text('晴朗'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).last, '晴天');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(Badge, 'Audio on save'), findsOneWidget);
      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      expect(find.byType(EditableText), findsNWidgets(2));
      await tester.tap(find.byTooltip('Done'));
      await tester.pumpAndSettle();
      final cantonese = tester.widgetList<IconButton>(
        find.byWidgetPredicate(
          (widget) =>
              widget is IconButton && widget.tooltip == 'Play Cantonese',
        ),
      );
      expect(
        cantonese.where((button) => button.onPressed != null),
        hasLength(1),
      );
      await tester.tap(find.widgetWithText(TextButton, 'Edit as text'));
      await tester.pumpAndSettle();
      final textEditor = find.byKey(const ValueKey('dictation-word-list-text'));
      expect(tester.widget<TextField>(textEditor).controller!.text, '雨傘\n晴天');
      await tester.enterText(textEditor, List.filled(51, '晴天').join('\n'));
      await tester.pumpAndSettle();
      expect(
        find.text('Keep the combined list to 50 words or phrases.'),
        findsOneWidget,
      );
      await tester.enterText(textEditor, ' 晴天\n\n雨傘\n微風。 ');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Edit as list'));
      await tester.pumpAndSettle();
      expect(textEditor, findsNothing);
      expect(find.text('微風。'), findsOneWidget);
      await tester.tap(toolbar('Create dictation paper'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final paper = tester.widget<DictationPaperPage>(
        find.byType(DictationPaperPage),
      );
      expect(paper.words, ['晴天', '雨傘', '微風。']);
      expect(toolbar('Export PDF'), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'A4'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, '田字格'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(toolbar('Save'), findsOneWidget);
      expect(find.text('晴天'), findsOneWidget);
    },
    variant: editorWidths,
  );

  testWidgets('Today opens assigned dictation with adaptive Back', (
    tester,
  ) async {
    final preferences = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = preferences);
    final session = _Session()..signedIn((isParent: false, childId: 'child'));
    final tasks = _Tasks()
      ..assignment = const AssignedTask(
        id: 'dictation',
        taskId: 'word-list',
        taskVersion: 1,
        childId: 'child',
        kind: 'dictation',
        subject: 'english',
        title: 'Weather words',
      );
    final container = await _pumpApp(tester, session, tasks: tasks);
    final router = container.read(appRouterProvider);
    router.go(WorkspaceScreen.today.path);
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Pending'))
          .selected,
      isTrue,
    );
    expect(find.text('Weather words'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Today'));
    await tester.pumpAndSettle();
    expect(find.text('Weather words'), findsNothing);
    await tester.tap(find.text('See pending tasks'));
    await tester.pumpAndSettle();
    expect(find.text('Weather words'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Weather words'));
    await tester.tap(find.text('Weather words'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'Learn'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Exam'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);
    expect(find.text('Today'), findsNothing);

    for (final width in [768.0, 1440.0, 1024.0]) {
      tester.view.physicalSize = Size(width, 944);
      await tester.pumpAndSettle();
      expect(find.text('Today'), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Start learning'));
    await tester.pumpAndSettle();
    final list = find.byKey(const ValueKey('dictation-learn-word-list'));
    final layout = find.byKey(const ValueKey('dictation-learn-layout'));
    final wordCard = find.widgetWithIcon(Panel, Icons.volume_up_outlined);
    final openWidth = tester.getSize(list).width;
    final tallHeight = tester.getSize(list).height;
    expect(tester.getSize(list), tester.getSize(wordCard));
    expect(tester.getSize(list).height, tester.getSize(layout).height);
    expect(find.text('Word list'), findsNothing);
    expect(find.widgetWithText(ListTile, 'rain'), findsOneWidget);
    tester.view.physicalSize = const Size(1024, 600);
    await tester.pumpAndSettle();
    expect(tester.getSize(list).height, lessThan(tallHeight));
    expect(tester.getSize(list), tester.getSize(wordCard));
    await tester.tap(find.byTooltip('Hide navigation'));
    await tester.pumpAndSettle();
    expect(find.text('Today'), findsNothing);
    expect(tester.getSize(list).width, greaterThan(openWidth));
    expect(tester.getSize(list), tester.getSize(wordCard));
    expect(tester.getSize(list).height, tester.getSize(layout).height);
    expect(find.widgetWithText(ListTile, 'rain'), findsOneWidget);
    final wind = find.widgetWithText(ListTile, 'wind');
    await tester.tap(wind);
    await tester.pumpAndSettle();
    expect(find.text('Word 2 of 2'), findsOneWidget);
    expect(tester.widget<ListTile>(wind).selected, isTrue);
    expect(find.byType(BackButton), findsOneWidget);
    await tester.tap(find.byTooltip('Show navigation'));
    await tester.pumpAndSettle();
    expect(find.text('Today'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Start learning'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Practice'));
    await tester.pumpAndSettle();
    final start = find.widgetWithText(FilledButton, 'Start practice');
    await tester.ensureVisible(start);
    await tester.pumpAndSettle();
    await tester.tap(start);
    await tester.pumpAndSettle();
    expect(find.text('Show answer'), findsOneWidget);
    await tester.tap(find.text('Pause'));
    await tester.pumpAndSettle();
    expect(find.text('Practice paused'), findsOneWidget);
    expect(find.text('rain'), findsNothing);
    await tester.tap(find.text('Resume'));
    await tester.pumpAndSettle();
    expect(find.text('Word 1 of 2'), findsOneWidget);
    router.go(WorkspaceScreen.today.path);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Start practice'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsNothing);
    expect(find.text('Weather words'), findsOneWidget);
  });

  testWidgets('children are visible directly in parent Settings', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: true, childId: null));
    session.repository.profiles.add(
      const Child(id: 'child', alias: 'Sample Child', grade: 5),
    );
    final container = await _pumpApp(tester, session);
    container.read(appRouterProvider).go(identitySettingsPath);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, 'Add child'), findsOneWidget);
    expect(find.text('Sample Child'), findsOneWidget);
    final child = find.widgetWithText(ListTile, 'Sample Child');
    final grade = find.descendant(of: child, matching: find.text('Grade 5'));
    expect(tester.getSize(child).height, lessThanOrEqualTo(56));
    expect(
      tester.getCenter(grade).dy,
      closeTo(tester.getCenter(find.text('Sample Child')).dy, 1),
    );
    expect(find.text('Import sample data'), findsNothing);
  });

  testWidgets(
    'child profile groups settings and supports pairing and access changes',
    (tester) async {
      final session = _Session()..signedIn((isParent: true, childId: null));
      session.repository
        ..profiles.add(
          const Child(id: 'child', alias: 'Sample Child', grade: 5),
        )
        ..childDevices.add((
          id: 'synthetic-device',
          shared: true,
          revoked: false,
          createdAt: DateTime.utc(2026, 11, 29),
        ));
      final container = await _pumpApp(tester, session);
      container.read(appRouterProvider).go(identitySettingsPath);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sample Child'));
      await tester.pumpAndSettle();
      expect(find.text('Child profile'), findsOneWidget);
      expect(find.text('Data and privacy'), findsOneWidget);
      expect(find.text('Retention settings'), findsNothing);
      final devices = find.text('Paired devices');
      final tutor = find.text('Tutor controls');
      final edit = find.byTooltip('Edit profile');
      final disable = find.byTooltip('Disable child');
      expect(find.text('Child access'), findsNothing);
      for (final (width, scale) in [
        (320.0, 2.0),
        (390.0, 1.0),
        (768.0, 1.0),
        (1440.0, 1.0),
      ]) {
        tester.view.physicalSize = Size(width, 1000);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        container
            .read(displayPreferencesProvider.notifier)
            .setDark(width >= 768);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester.getCenter(edit).dy,
          closeTo(tester.getCenter(disable).dy, 1),
        );
        expect(
          tester.getCenter(edit).dx,
          lessThan(tester.getCenter(disable).dx),
        );
        if (width == 1440) {
          expect(
            tester.getTopLeft(devices).dx,
            lessThan(tester.getTopLeft(tutor).dx),
          );
          expect(tester.getTopLeft(tutor).dy, lessThan(300));
        } else {
          expect(
            tester.getTopLeft(devices).dy,
            lessThan(tester.getTopLeft(tutor).dy),
          );
        }
      }
      await tester.tap(find.byTooltip('Edit profile'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Child’s name'),
        'Updated Child',
      );
      await tester.tap(find.byTooltip('Star'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save profile'));
      await tester.pumpAndSettle();
      expect(find.text('Updated Child'), findsOneWidget);
      expect(session.repository.profiles.single.avatar, 'star');

      final pair = find.widgetWithText(FilledButton, 'Pair device');
      await tester.tap(pair);
      await tester.pumpAndSettle();
      String? copied;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.tap(find.byTooltip('Copy code'));
      await tester.pumpAndSettle();
      expect(copied, '01234567');
      expect(find.byTooltip('Code copied'), findsOneWidget);
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
      expect(find.text('Code expired'), findsOneWidget);
      expect(find.byTooltip('Copy code'), findsNothing);

      await tester.tap(find.byTooltip('Revoke device'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Revoke device'));
      await tester.pumpAndSettle();
      expect(session.repository.revokedDevice, 'synthetic-device');
      expect(find.text('No paired devices yet.'), findsOneWidget);

      await tester.tap(disable);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(session.repository.profiles.single.enabled, isTrue);
      await tester.tap(disable);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Disable'));
      await tester.pumpAndSettle();
      expect(find.text('Disabled'), findsOneWidget);
      expect(tester.widget<FilledButton>(pair).onPressed, isNull);
      await tester.tap(find.byTooltip('Enable child'));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(pair).onPressed, isNotNull);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Updated Child'), findsOneWidget);
      expect(find.text('Child profile'), findsNothing);
    },
  );

  testWidgets('shared workspaces switch through the child choice and PIN', (
    tester,
  ) async {
    final savedPreferences = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(
      () => SharedPreferencesAsyncPlatform.instance = savedPreferences,
    );
    final session = _Session()..signedIn((isParent: true, childId: null));
    session.repository
      ..canUnlock = true
      ..profiles.addAll(const [
        Child(id: 'child', alias: 'Sample Child', grade: 5),
        Child(id: 'sibling', alias: 'Sample Sibling', grade: 3),
      ]);
    final container = await _pumpApp(tester, session);
    final preferences = container.read(displayPreferencesProvider.notifier);
    final router = container.read(appRouterProvider);
    router.go(WorkspaceScreen.overview.path);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sample Child'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Sample Sibling'));
    await tester.pumpAndSettle();
    expect(find.text('Sample Sibling'), findsOneWidget);
    Future<void> switchFromSettings(String label) async {
      router.go(identitySettingsPath);
      await tester.pumpAndSettle();
      final control = find.widgetWithText(ListTile, label).first;
      await tester.ensureVisible(control);
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    for (final (width, dark) in [
      (320.0, true),
      (768.0, false),
      (1440.0, true),
    ]) {
      tester.view.physicalSize = Size(width, 944);
      preferences.setDark(dark);
      await tester.pumpAndSettle();
      await switchFromSettings('Switch to child');
      await tester.pumpAndSettle();
      expect(find.text('Choose a child'), findsOneWidget);
      expect(find.text('Sample Child'), findsWidgets);
      expect(tester.takeException(), isNull);
      if (width != 1440) {
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
      }
    }
    final childChoice = find.descendant(
      of: find.byType(Dialog),
      matching: find.widgetWithText(ListTile, 'Sample Child'),
    );
    await tester.tap(childChoice);
    await tester.pumpAndSettle();
    expect(session.repository.chosenChild, 'child');
    expect(session.actor, (isParent: false, childId: 'child'));
    container.invalidate(parentChildSelectionProvider(session));

    tester.view.physicalSize = const Size(390, 944);
    await tester.pumpAndSettle();
    await switchFromSettings('Switch to parent');
    await tester.pumpAndSettle();
    expect(find.text('Unlock parent workspace'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '000000');
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
    await tester.pumpAndSettle();
    expect(find.text('Check your PIN and try again.'), findsOneWidget);
    expect(session.actor?.isParent, isFalse);
    await tester.enterText(find.byType(TextFormField), '582741');
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
    await tester.pumpAndSettle();
    expect(session.actor?.isParent, isTrue);
    expect(find.text('Unlock parent workspace'), findsNothing);
    expect(find.text('Sample Sibling'), findsOneWidget);
    expect(find.text('Sample Child'), findsNothing);
    router.go(WorkspaceScreen.libraryAssignments.path);
    await tester.pumpAndSettle();
    expect(find.text('Sample Sibling'), findsOneWidget);
    await expectLater(
      session.request(
        Future.value(null),
        (_) async => throw const IdentityFailure('WORKSPACE_LOCKED'),
      ),
      throwsA(isA<IdentityFailure>()),
    );
    await tester.pumpAndSettle();
    expect(session.actor, (isParent: false, childId: 'child'));
    await switchFromSettings('Switch to parent');
    await tester.enterText(find.byType(TextFormField), '582741');
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
    await tester.pumpAndSettle();
    expect(session.actor?.isParent, isTrue);
    expect(tester.takeException(), isNull);
    await switchFromSettings('Switch to child');
    await tester.pumpAndSettle();
    await tester.tap(childChoice);
    await tester.pumpAndSettle();
    await switchFromSettings('Switch child');
    await tester.pumpAndSettle();
    expect(find.text('Unlock parent workspace'), findsNothing);
    expect(childChoice, findsNothing);
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.widgetWithText(ListTile, 'Sample Sibling'),
      ),
    );
    await tester.pumpAndSettle();
    expect(session.actor, (isParent: false, childId: 'sibling'));
    await session.signOut();
    session.repository.profiles
      ..clear()
      ..add(const Child(id: 'other-child', alias: 'Another Child', grade: 3));
    session.signedIn((isParent: true, childId: null));
    router.go(WorkspaceScreen.overview.path);
    await tester.pumpAndSettle();
    expect(find.text('Another Child'), findsOneWidget);
    expect(find.text('Sample Sibling'), findsNothing);
  });

  testWidgets('Google parent adds a matching password from Settings', (
    tester,
  ) async {
    final session = _Session()..signedIn((isParent: true, childId: null));
    session.repository.passwordLinkEmail = 'parent@example.test';
    final scope = await _pumpApp(tester, session);
    scope.read(appRouterProvider).go(identitySettingsPath);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add password'));
    await tester.tap(find.text('Add password'));
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'Add password');
    await tester.enterText(find.byType(TextField).first, 'synthetic-password');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Passwords must match.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'synthetic-password');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Add password'), findsNothing);
    expect(
      find.textContaining('sign in with Google or your password'),
      findsOneWidget,
    );
  });

  for (final width in [320.0, 850.0, 1280.0]) {
    testWidgets('admin refreshes and invites a verified parent at $width', (
      tester,
    ) async {
      final session = _Session()..signedIn((isParent: true, childId: null));
      session.repository
        ..canApprove = true
        ..profiles.add(
          const Child(id: 'first', alias: 'Synthetic first', grade: 3),
        );
      final access = _FamilyAccess();
      final scope = await _pumpApp(
        tester,
        session,
        width: width,
        access: access,
      );
      scope.read(appRouterProvider).go(identitySettingsPath);
      await tester.pumpAndSettle();
      final approvals = find.text('Account approvals (admin)');
      await tester.ensureVisible(approvals);
      await tester.tap(approvals);
      await tester.pumpAndSettle();
      const email = 'synthetic-invited-parent@example.test';
      session.repository.registrations.add(
        ParentAccessDto(
          id: 'pending',
          email: email,
          requestedAt: DateTime.utc(2026, 12, 21),
        ),
      );
      await tester.tap(find.text('Refresh'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Invite to my family'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckboxListTile, 'Synthetic first'),
      );
      await tester.pump();
      await tester.tap(find.text('Create link'));
      await tester.pumpAndSettle();
      expect(access.request?.email, email);
      expect(access.request?.children, ['first']);
      expect(session.repository.approvedRequest, isNull);
      expect(find.text(access.link.toString()), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Invitation pending'), findsOneWidget);
      expect(find.text('Approve separate family'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'administrator can approve from Settings and a child can sign in as parent',
    (tester) async {
      final session = _Session()..signedIn((isParent: true, childId: null));
      session.repository
        ..canApprove = true
        ..registrations.add(
          ParentAccessDto(
            id: 'registration',
            email: 'synthetic-parent@example.test',
            requestedAt: DateTime.utc(2026, 11, 26),
          ),
        );
      final container = await _pumpApp(
        tester,
        session,
        access: _FamilyAccess(),
      );
      container.read(appRouterProvider).go(identitySettingsPath);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Account approvals (admin)'));
      await tester.tap(find.text('Account approvals (admin)'));
      await tester.pumpAndSettle();
      expect(find.text('synthetic-parent@example.test'), findsOneWidget);
      await tester.tap(find.text('Approve separate family'));
      await tester.pumpAndSettle();
      expect(session.repository.approvedRequest, 'registration');
      expect(
        find.text('No verified accounts are waiting for approval.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      session.signedIn((isParent: false, childId: 'child'));
      await tester.pumpAndSettle();
      expect(find.text('Account approvals (admin)'), findsNothing);
      container.read(appRouterProvider).go(identitySettingsPath);
      await tester.pumpAndSettle();
      final action = find.widgetWithText(ListTile, 'Switch to parent').first;
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(session.actor, isNull);
      expect(find.text('Continue with Google'), findsOneWidget);
    },
  );
}
