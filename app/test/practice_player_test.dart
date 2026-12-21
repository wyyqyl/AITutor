import 'dart:async';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/features/learning/data/repositories/learning_repository.dart';
import 'package:ai_tutor/features/progress/data/repositories/progress_repository.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/question_navigator.dart';
import 'package:ai_tutor/core/platform/device_audio.dart';
import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';
import 'package:ai_tutor/features/learning/data/models/learning_dto.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_layout.dart';
import 'package:ai_tutor/features/learning/presentation/views/exercise_interactions.dart';
import 'package:ai_tutor/features/practice_sets/data/models/practice_set_models.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_player.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/l10n/generated/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class _PracticeRepository implements LearningRepository, ProgressRepository {
  final sent = <String>[];
  final modes = <PracticeResponseMode>[];
  bool relevantHint = false;
  bool submitted = false;
  bool failFirst = false;
  bool dictationFinished = false;
  bool navigable = false;
  PracticeQuestion? assignedQuestion;
  PracticeResult? assignedResult;
  bool timed = true;
  bool examFinished = false;
  int examRound = 1;
  final examFlags = <int>[];
  final receipts = <String, PracticeResult>{};
  final drafts = <String, String>{};
  Completer<void>? checking;
  int? dictationRound;
  final reviewStatuses = <ReviewQueueStatus>[];

  @override
  Future<PracticeExercise> openAssigned(
    String child,
    AssignedSet assignment, {
    int? position,
  }) async {
    if (!timed) {
      final number =
          position ??
          [1, 2]
              .where((number) => !receipts.containsKey('assigned-$number'))
              .firstOrNull;
      final id = 'assigned-$number';
      return PracticeExercise(
        id: number == null ? null : id,
        position: number,
        completed: receipts.length,
        total: 2,
        submitted: receipts.containsKey(id),
        answer: receipts[id],
        draftResponse: drafts[id],
        question: number == null
            ? null
            : number == 2
            ? assignedQuestion
            : const PracticeQuestion(
                id: 'earlier-question',
                prompt: 'Earlier question.',
                format: AnswerFormat.text,
                hasHint: false,
              ),
      );
    }
    final done = sent.isNotEmpty;
    return PracticeExercise(
      id: examFinished ? null : 'timed',
      position: examFinished ? null : 1,
      completed: done ? 1 : 0,
      total: 1,
      submitted: done,
      draftResponse: drafts['timed'],
      assisted: false,
      dictationRound: null,
      exam: ExamProgress(
        deadline: DateTime.utc(2026, 11, 24),
        secondsLeft: examFinished ? 0 : 300,
        finished: examFinished,
        marks: examFinished ? (done ? 1 : 0) : null,
        round: examRound,
        flagged: examFlags.toList(),
        answered: [if (done) 1],
      ),
      question: examFinished
          ? null
          : assignedQuestion ??
                const PracticeQuestion(
                  id: 'timed-item',
                  prompt: 'Add 26 and 38.',
                  format: AnswerFormat.number,
                  hasHint: false,
                  hasSolution: false,
                ),
    );
  }

  @override
  Future<PracticeExercise> updateExam(
    String child,
    AssignedSet assignment,
    ExamAction action,
    int round, {
    int? position,
  }) async {
    expect(round, examRound);
    switch (action) {
      case ExamAction.submit:
        examFinished = true;
      case ExamAction.retake:
        examFinished = false;
        examRound++;
        sent.clear();
        examFlags.clear();
      case ExamAction.flag:
        examFlags.add(position!);
      case ExamAction.unflag:
        examFlags.remove(position);
      case ExamAction.paper:
        final paper = await openAssigned(child, assignment);
        return paper.copyWith(
          id: null,
          position: null,
          question: null,
          paperQuestions: [paper],
        );
    }
    return openAssigned(child, assignment, position: position);
  }

  @override
  Future<void> saveAnswerDraft(
    String child,
    String exercise,
    String answer,
  ) async {
    drafts[exercise] = answer;
  }

  @override
  Future<ReviewQueueStatus> reviewQueueStatus(String child) async {
    expect(child, 'synthetic');
    return reviewStatuses.removeAt(0);
  }

  @override
  Future<void> startDictationRound(String child, int round) async {
    dictationRound = round;
    dictationFinished = false;
  }

  @override
  Future<PracticeExercise> openPractice(
    String child,
    PracticeDeck deck,
    String language, {
    int? position,
  }) async {
    if (navigable) {
      final number = position ?? (submitted ? 1 : 2);
      final saved = number == 2 && submitted;
      return PracticeExercise(
        id: 'question-$number',
        total: 2,
        completed: submitted ? 1 : 0,
        position: number,
        submitted: saved,
        draftResponse: drafts['question-$number'],
        question: PracticeQuestion(
          id: 'item-$number',
          prompt: 'Prompt $number',
          format: AnswerFormat.text,
          hasHint: false,
          subject: 'english',
        ),
        answer: saved
            ? PracticeResult(
                outcome: PracticeOutcome.correct,
                responseMode: 'typed',
                attemptKind: 'independent',
                response: sent.last,
              )
            : null,
      );
    }
    return PracticeExercise(
      id: dictationFinished ? null : (submitted ? 'second' : 'first'),
      completed: dictationFinished ? 2 : (submitted ? 1 : 0),
      total: 2,
      assisted: false,
      dictationRound: dictationRound,
      exam: null,
      question: dictationFinished
          ? null
          : PracticeQuestion.fromJson(switch (deck) {
              PracticeDeck.dictation => {
                'id': 'dictation',
                'prompt': 'Listen and write.',
                'answer_format': 'dictation',
                'voices': ['cmn', 'yue'],
                'choices': [],
                'has_hint': false,
              },
              PracticeDeck.english => {
                'id': submitted ? 'meaning' : 'spelling',
                'prompt': submitted
                    ? 'What does bright mean?'
                    : 'Listen and spell the word.',
                'answer_format': 'text',
                'voices': submitted ? [] : ['en'],
                'choices': [],
                'has_hint': false,
              },
              _ => {
                'id': submitted ? 'choice' : 'fraction',
                'prompt': submitted
                    ? 'What is the value of 7 in 742?'
                    : 'Find 1/4 + 1/2.',
                'answer_format': submitted ? 'choice' : 'fraction',
                'choices': submitted
                    ? [
                        {'id': 'a', 'label': '700'},
                        {'id': 'b', 'label': '70'},
                      ]
                    : [],
              },
            }),
    );
  }

  @override
  Future<HintDto> practiceHint(
    String child,
    String exercise,
    String language,
    int level,
  ) async {
    relevantHint = true;
    return const HintDto(text: 'Find a common denominator.');
  }

  @override
  Future<PracticeResult> submitPractice(
    String child,
    String exercise,
    String answer, {
    PracticeResponseMode mode = PracticeResponseMode.typed,
  }) async {
    sent.add(answer);
    modes.add(mode);
    if (failFirst && sent.length == 1) {
      throw const IdentityFailure('IDENTITY_UNAVAILABLE');
    }
    if (checking case final gate?) await gate.future;
    submitted = true;
    if (!timed && exercise.startsWith('assigned-')) {
      final result =
          (exercise == 'assigned-2' ? assignedResult : null) ??
          const PracticeResult(
            outcome: PracticeOutcome.correct,
            responseMode: 'typed',
            attemptKind: 'independent',
          );
      return receipts[exercise] = result.copyWith(response: answer);
    }
    return PracticeResult.fromJson({
      'outcome': mode == PracticeResponseMode.typed && exercise != 'timed'
          ? 'correct'
          : 'unassessed',
      'response_mode': mode.apiValue,
      'attempt_kind': exercise == 'timed'
          ? 'exam'
          : relevantHint
          ? 'assisted'
          : 'independent',
    });
  }

  @override
  Future<List<String>> practiceSolution(
    String child,
    String exercise,
    String language,
  ) async {
    expect(submitted, isTrue);
    return ['1/4 + 2/4 = 3/4'];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PracticeSession extends IdentitySession {
  _PracticeSession()
    : super(() async => throw StateError('Already signed in for this test')) {
    signedIn((isParent: false, childId: 'synthetic'));
  }

  final practice = _PracticeRepository();
}

Future<_PracticeSession> _open(
  WidgetTester tester, {
  _PracticeSession? existing,
  bool failFirst = false,
  double textScale = 1,
  PracticeDeck deck = PracticeDeck.maths,
  bool dictationFinished = false,
  bool navigable = false,
  PracticeQuestion? assignedQuestion,
  PracticeResult? assignedResult,
  bool timed = true,
  Completer<void>? checking,
  double width = 320,
  Brightness brightness = Brightness.dark,
}) async {
  final session = (existing ?? _PracticeSession())
    ..practice.failFirst = failFirst
    ..practice.dictationFinished = dictationFinished
    ..practice.navigable = navigable
    ..practice.assignedQuestion = assignedQuestion
    ..practice.assignedResult = assignedResult
    ..practice.checking = checking
    ..practice.timed = timed;
  if (existing == null) addTearDown(session.dispose);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 960);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        learningRepositoryProvider.overrideWith((_) async => session.practice),
        progressRepositoryProvider.overrideWith((_) async => session.practice),
      ],
      child: MaterialApp(
        theme: tutorTheme(brightness),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: PracticePlayer(
            session: session,
            childId: 'synthetic',
            deck: deck,
            assignment: deck == PracticeDeck.assigned
                ? (id: 'paper', version: 1)
                : null,
            onFinish: () {},
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return session;
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.pumpAndSettle();
  final button = find.text(label);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('plots and submits a point using the keyboard controls', (
    tester,
  ) async {
    final session = await _open(
      tester,
      deck: PracticeDeck.assigned,
      assignedQuestion: const PracticeQuestion(
        id: 'plot',
        prompt: 'Plot a point.',
        format: AnswerFormat.graphPlotting,
        interaction: ExerciseInteraction(grid: [8, 8]),
      ),
    );
    await tester.enterText(find.widgetWithText(TextField, 'x'), '3');
    await tester.enterText(find.widgetWithText(TextField, 'y'), '6');
    await tester.ensureVisible(find.byTooltip('Add point'));
    await tester.tap(find.byTooltip('Add point'));
    await _tap(tester, 'Submit');
    expect(session.practice.sent, ['3,6']);
  });

  testWidgets('captures ink and an on-device transcript as exercise answers', (
    tester,
  ) async {
    var session = await _open(
      tester,
      deck: PracticeDeck.assigned,
      assignedQuestion: const PracticeQuestion(
        id: 'ink',
        prompt: 'Draw a line.',
        format: AnswerFormat.drawing,
      ),
    );
    final canvas = find.descendant(
      of: find.byType(InkAnswer),
      matching: find.byType(CustomPaint),
    );
    await tester.ensureVisible(canvas.first);
    final gesture = await tester.startGesture(tester.getCenter(canvas.first));
    await gesture.moveBy(const Offset(24, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(30, 10));
    await tester.pump();
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 400));
    expect(session.practice.drafts['timed'], matches(r'^[0-9a-v]+$'));
    await _tap(tester, 'Submit');
    expect(session.practice.sent.single, matches(r'^[0-9a-v]+$'));

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      deviceAudio,
      (call) async => switch (call.method) {
        'available' => true,
        'listen' => 'The boat is on the lake',
        _ => null,
      },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(deviceAudio, null));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    session = await _open(
      tester,
      deck: PracticeDeck.assigned,
      assignedQuestion: const PracticeQuestion(
        id: 'read',
        prompt: 'The boat is on the lake.',
        format: AnswerFormat.readAloud,
      ),
    );
    await _tap(tester, 'Speak');
    await _tap(tester, 'Submit');
    expect(session.practice.sent, ['The boat is on the lake']);
  });
  testWidgets('fill in the blanks saves and submits each typed answer', (
    tester,
  ) async {
    final session = await _open(
      tester,
      deck: PracticeDeck.assigned,
      assignedQuestion: const PracticeQuestion(
        id: 'blanks',
        prompt: 'Grass is ____, and the sky is ____.',
        format: AnswerFormat.fillBlanks,
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Blank 1'),
      'green',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Blank 2'),
      'blue',
    );
    await _tap(tester, 'Submit');
    expect(session.practice.sent, ['["green","blue"]']);
  });

  testWidgets('autosaved unsubmitted answers restore when the player reopens', (
    tester,
  ) async {
    final session = await _open(tester, navigable: true);
    final field = find.byType(TextField).last;
    await tester.enterText(field, 'My draft');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(session.practice.sent, isEmpty);
    expect(session.practice.drafts['question-2'], 'My draft');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await _open(tester, existing: session, navigable: true);
    expect(tester.widget<TextField>(field).controller?.text, 'My draft');
  });

  testWidgets(
    'desktop submit and next follow the question and feedback in the scrollable column',
    (tester) async {
      final checking = Completer<void>();
      final session = await _open(
        tester,
        deck: PracticeDeck.assigned,
        timed: false,
        checking: checking,
        width: 1440,
        assignedQuestion: const PracticeQuestion(
          id: 'single',
          prompt: 'Which word is a noun?',
          format: AnswerFormat.choice,
          subject: 'english',
          choices: [
            AnswerChoice(id: 'fast', label: 'Swiftly'),
            AnswerChoice(id: 'tree', label: 'Tree'),
          ],
        ),
        assignedResult: const PracticeResult(
          outcome: PracticeOutcome.incorrect,
          responseMode: 'typed',
          attemptKind: 'independent',
          feedback: ChoiceFeedback(
            correctResponse: 'tree',
            explanation: 'A tree is a thing.',
          ),
        ),
      );
      await tester.tap(find.byTooltip('Next question'));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byType(QuestionNavigator)).dy,
        lessThan(tester.getTopLeft(find.text('Which word is a noun?')).dy),
      );
      expect(find.text('0 of 2 complete'), findsOneWidget);
      final submit = find.widgetWithText(FilledButton, 'Submit');
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      expect(tester.getSize(submit).width, lessThan(200));
      expect(
        tester.getTopLeft(submit).dy,
        greaterThan(tester.getBottomLeft(find.text('Tree')).dy),
      );
      expect(
        find.ancestor(of: submit, matching: find.byType(SingleChildScrollView)),
        findsNothing,
      );
      await _tap(tester, 'Swiftly');
      await tester.tap(submit);
      await tester.pump();
      final pending = find.widgetWithText(FilledButton, 'Checking…');
      expect(tester.widget<FilledButton>(pending).onPressed, isNull);
      await tester.tap(pending);
      expect(session.practice.sent, ['fast']);
      checking.complete();
      await tester.pumpAndSettle();
      expect(find.text('1 of 2 complete'), findsOneWidget);
      expect(find.text('Not quite'), findsOneWidget);
      expect(find.text('A tree is a thing.'), findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, 'Your answer'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(OutlinedButton, 'Correct answer'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Swiftly'),
            )
            .onPressed,
        isNull,
      );
      final next = find.widgetWithText(FilledButton, 'Next');
      expect(
        tester.getTopLeft(next).dy,
        greaterThan(tester.getBottomLeft(find.text('A tree is a thing.')).dy),
      );
      expect(
        find.ancestor(of: next, matching: find.byType(SingleChildScrollView)),
        findsNothing,
      );

      await _tap(tester, 'Next');
      expect(find.text('Earlier question.'), findsOneWidget);
      await tester.tap(find.byTooltip('Next question'));
      await tester.pumpAndSettle();
      expect(find.text('A tree is a thing.'), findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, 'Your answer'),
        findsOneWidget,
      );
      await _tap(tester, 'Next');
      await tester.enterText(
        find.widgetWithText(TextField, 'Your answer'),
        'An answer',
      );
      await _tap(tester, 'Submit');
      await _tap(tester, 'Finish');
      expect(find.text('Practice finished'), findsOneWidget);
    },
  );

  testWidgets(
    'tablet classification keeps choices in their own row with separate feedback',
    (tester) async {
      final session = await _open(
        tester,
        deck: PracticeDeck.assigned,
        timed: false,
        width: 768,
        brightness: Brightness.light,
        assignedQuestion: const PracticeQuestion(
          id: 'classification',
          prompt: 'Classify the words.',
          format: AnswerFormat.classification,
          choices: [
            AnswerChoice(id: 'clock', label: 'Morning'),
            AnswerChoice(id: 'where', label: 'Hallway'),
            AnswerChoice(id: 'time', label: 'Time', group: 'target'),
            AnswerChoice(id: 'place', label: 'Place', group: 'target'),
          ],
        ),
        assignedResult: const PracticeResult(
          outcome: PracticeOutcome.incorrect,
          responseMode: 'typed',
          attemptKind: 'independent',
          feedback: ChoiceFeedback(correctResponse: 'time,place'),
        ),
      );
      await tester.tap(find.byTooltip('Next question'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a category.'), findsNothing);
      Finder option(String item, String category) => find.descendant(
        of: find.ancestor(of: find.text(item), matching: find.byType(Panel)),
        matching: find.widgetWithText(OutlinedButton, category),
      );
      final morning = option('Morning', 'Time');
      final hallway = option('Hallway', 'Time');
      await tester.tap(morning);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Submit'))
            .onPressed,
        isNull,
      );
      final style = tester
          .widget<OutlinedButton>(morning)
          .style!
          .backgroundColor!
          .resolve({});
      await tester.tap(hallway);
      await tester.pumpAndSettle();
      await _tap(tester, 'Submit');
      expect(session.practice.sent, ['time,time']);
      expect(find.text('1 of 2 correct'), findsOneWidget);
      expect(find.text('Correct answer: Place'), findsOneWidget);
      expect(
        tester.widget<OutlinedButton>(morning).style!.backgroundColor!.resolve({
          WidgetState.disabled,
        }),
        style,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'phone word bank fills in the sentence and retains selections on resize',
    (tester) async {
      final session = await _open(
        tester,
        deck: PracticeDeck.assigned,
        timed: false,
        width: 390,
        assignedQuestion: const PracticeQuestion(
          id: 'bank',
          prompt: 'A science class compares the colours of leaves over several days.\n\nWe ____ the leaves and ____ what changed.',
          format: AnswerFormat.wordBank,
          choices: [
            AnswerChoice(id: 'see', label: 'observe'),
            AnswerChoice(id: 'note', label: 'record'),
          ],
        ),
      );
      await tester.tap(find.byTooltip('Next question'));
      await tester.pumpAndSettle();
      final submit = find.widgetWithText(FilledButton, 'Submit');
      expect(tester.getSize(submit).width, 358);
      expect(
        find.ancestor(of: submit, matching: find.byType(SingleChildScrollView)),
        findsNothing,
      );
      final first = find.byKey(const ValueKey(('blank', 1)));
      final second = find.byKey(const ValueKey(('blank', 2)));
      final word = find.byKey(const ValueKey(('bank', 'see')));
      await tester.tap(word);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: first, matching: find.text('observe')),
        findsOneWidget,
      );
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await _tap(tester, 'Shared passage');
      expect(find.textContaining('A science class'), findsNothing);
      tester.view.physicalSize = const Size(1024, 800);
      await tester.pumpAndSettle();
      await _tap(tester, 'Shared passage');
      expect(find.textContaining('A science class'), findsOneWidget);
      expect(
        find.descendant(of: first, matching: find.text('observe')),
        findsOneWidget,
      );
      tester.view.physicalSize = const Size(320, 600);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await tester.pumpAndSettle();
      await tester.ensureVisible(word);
      await tester.tap(word);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: second, matching: find.text('observe')),
        findsOneWidget,
      );
      await _tap(tester, 'Submit');
      expect(session.practice.sent, ['see,see']);
      expect(word, findsNothing);
      expect(find.text('2 of 2 correct'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Timed paper saves silently and shows the verified score when finished',
    (tester) async {
      await _open(tester, deck: PracticeDeck.assigned, textScale: 1.3);
      expect(find.text('Timed paper'), findsOneWidget);
      expect(find.textContaining('Time left '), findsOneWidget);
      expect(find.text('Pause'), findsNothing);
      expect(find.text('Hint'), findsNothing);
      await _tap(tester, 'Submit exam');
      expect(find.text('Unanswered questions: 1'), findsOneWidget);
      await _tap(tester, 'Cancel');
      await tester.tap(find.byTooltip('Flag for review'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove flag'), findsOneWidget);
      await tester.tap(find.byTooltip('Whole paper'));
      await tester.pumpAndSettle();
      final paperAnswer = find.widgetWithText(TextField, 'Your answer');
      await tester.enterText(paperAnswer, '64');
      await tester.tap(find.byTooltip('One question at a time'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(paperAnswer).controller?.text, '64');
      await tester.enterText(find.byType(TextField).last, '64');
      await _tap(tester, 'Submit');
      expect(find.text('Answer saved'), findsOneWidget);
      expect(find.text('Correct'), findsNothing);
      expect(find.text('Show answer'), findsNothing);
      await _tap(tester, 'Submit exam');
      expect(find.textContaining('Unanswered questions:'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Submit exam'));
      await tester.pumpAndSettle();
      expect(find.text('Score 1 of 1'), findsOneWidget);
      expect(find.textContaining('Time left '), findsNothing);
      await _tap(tester, 'Retake exam');
      await tester.tap(find.widgetWithText(FilledButton, 'Retake exam'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Time left '), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Ordering saves a complete sequence of option IDs', (
    tester,
  ) async {
    final session = await _open(
      tester,
      deck: PracticeDeck.assigned,
      textScale: 2,
      assignedQuestion: const PracticeQuestion(
        id: 'ordered',
        prompt: 'Put the steps in order.',
        format: AnswerFormat.ordering,
        hasHint: false,
        hasSolution: false,
        choices: [
          AnswerChoice(id: '0', label: 'Prepare the paint'),
          AnswerChoice(id: '1', label: 'Find paper'),
          AnswerChoice(id: '2', label: 'Paint a picture'),
        ],
      ),
    );
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Submit'))
          .onPressed,
      isNotNull,
    );
    await _tap(tester, '2. Find paper');
    await _tap(tester, '1. Prepare the paint');
    await _tap(tester, 'Undo');
    expect(find.text('1. Prepare the paint'), findsOneWidget);
    await _tap(tester, '2. Find paper');
    await _tap(tester, '1. Prepare the paint');
    await _tap(tester, 'Submit');
    expect(session.practice.sent, ['1,0,2']);
    expect(find.text('1. Find paper'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Matching swaps paired answers on a narrow screen', (
    tester,
  ) async {
    final session = await _open(
      tester,
      deck: PracticeDeck.assigned,
      timed: false,
      textScale: 2,
      assignedQuestion: const PracticeQuestion(
        id: 'pairs',
        prompt: 'Match each animal with its movement.',
        format: AnswerFormat.matching,
        hasHint: false,
        hasSolution: false,
        choices: [
          AnswerChoice(id: '0', label: 'Horse'),
          AnswerChoice(id: '1', label: 'Fish'),
          AnswerChoice(id: 't0', label: 'Swim', group: 'target'),
          AnswerChoice(id: 't1', label: 'Gallop', group: 'target'),
        ],
      ),
    );
    tester.view.physicalSize = const Size(320, 900);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next question'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Submit'))
          .onPressed,
      isNull,
    );
    Future<void> pair(int item, String target) async {
      final row = find.byKey(ValueKey(('match', item)));
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
      final option = find.byKey(ValueKey(('bank', target)));
      await tester.ensureVisible(option);
      await tester.tap(option);
      await tester.pumpAndSettle();
    }

    await pair(0, 't0');
    expect(find.text('Choose for Fish'), findsOneWidget);
    await pair(1, 't1');
    await pair(0, 't1');
    await _tap(tester, 'Submit');
    expect(session.practice.sent, ['t1,t0']);
    expect(find.text('2 of 2 correct'), findsOneWidget);
    expect(find.byKey(const ValueKey(('bank', 't0'))), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('completed dictation offers another round', (tester) async {
    final session = await _open(
      tester,
      textScale: 2,
      deck: PracticeDeck.dictation,
      dictationFinished: true,
    );
    expect(find.text('Practice finished'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    await _tap(tester, 'Practise again');
    expect(session.practice.dictationRound, 1);
    expect(find.text('0 of 2 complete'), findsOneWidget);
    expect(find.text('Listen and write.'), findsOneWidget);
  });

  testWidgets('English audio stays with the prompt and offers skip', (
    tester,
  ) async {
    final session = await _open(tester, deck: PracticeDeck.english);
    final audioStatus = find.text(
      'Audio is unavailable. You can skip this question.',
    );
    expect(
      find.descendant(of: find.byType(PracticePrompt), matching: audioStatus),
      findsOneWidget,
    );
    expect(find.widgetWithText(TextButton, 'Skip question'), findsOneWidget);
    await _tap(tester, 'Skip question');
    expect(session.practice.modes, [PracticeResponseMode.audioSkip]);
    expect(find.text('Audio question skipped'), findsOneWidget);
    expect(find.text('Show answer'), findsNothing);
    await _tap(tester, 'Next');
    expect(find.text('What does bright mean?'), findsOneWidget);
    expect(find.text('Skip question'), findsNothing);
    expect(audioStatus, findsNothing);
  });

  testWidgets(
    'dictation keeps the typed draft and saves paper work for review',
    (tester) async {
      final session = await _open(tester, deck: PracticeDeck.dictation);
      expect(
        find.text('Audio is unavailable. You can skip this question.'),
        findsOneWidget,
      );
      expect(find.widgetWithText(TextButton, 'Skip question'), findsOneWidget);
      expect(find.text('Show answer'), findsNothing);
      expect(find.text('Type answer'), findsNothing);
      await tester.enterText(find.byType(TextField), 'Draft');
      await _tap(tester, 'Write on paper');
      expect(find.byType(TextField), findsNothing);
      await _tap(tester, 'Type answer');
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        'Draft',
      );
      await _tap(tester, 'Write on paper');
      expect(find.byType(TextField), findsNothing);
      await _tap(tester, 'Submit');
      expect(session.practice.modes, [PracticeResponseMode.paper]);
      expect(find.text('Needs review'), findsOneWidget);
      expect(find.text('Answer saved'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Show answer'), findsOneWidget);
    },
  );

  testWidgets(
    'question hints and maths steps stay available without global controls',
    (tester) async {
      final session = await _open(tester, textScale: 2);
      expect(find.text('Show steps'), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Submit'), findsOneWidget);
      expect(find.byTooltip('Help'), findsNothing);
      expect(find.text('Pause'), findsNothing);
      await tester.enterText(find.byType(TextField), '6/8');
      await _tap(tester, 'Hint');
      expect(find.text('Find a common denominator.'), findsOneWidget);
      await _tap(tester, 'Submit');
      expect(session.practice.sent, ['6/8']);
      expect(find.text('Correct'), findsOneWidget);
      expect(find.text('Hint used'), findsOneWidget);
      expect(find.text('1 of 2 complete'), findsOneWidget);
      await _tap(tester, 'Show steps');
      expect(find.text('1/4 + 2/4 = 3/4'), findsOneWidget);
      await _tap(tester, 'Next');
      expect(find.text('Find 1/4 + 1/2.'), findsNothing);
      expect(find.text('Single choice'), findsOneWidget);
      expect(find.text('Choose one'), findsNothing);
      await _tap(tester, '700');
      await _tap(tester, 'Submit');
      expect(session.practice.sent, ['6/8', 'a']);
      expect(find.text('Show answer'), findsNothing);
    },
  );

  testWidgets('an ambiguous save retries the same answer', (tester) async {
    final session = await _open(tester, failFirst: true);
    await tester.enterText(find.byType(TextField), '3/4');
    await _tap(tester, 'Submit');
    expect(session.practice.sent, ['3/4']);
    expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isTrue);
    expect(find.text('Next'), findsNothing);
    await _tap(tester, 'Submit');
    expect(session.practice.sent, ['3/4', '3/4']);
    expect(find.text('Correct'), findsOneWidget);
  });

  testWidgets('jumping preserves drafts and restores submitted answers', (
    tester,
  ) async {
    final session = await _open(
      tester,
      deck: PracticeDeck.english,
      navigable: true,
    );
    final navigation = find.byType(QuestionNavigator);
    final number = find.descendant(
      of: navigation,
      matching: find.byType(TextField),
    );
    final answer = find.widgetWithText(TextField, 'Your answer');
    expect(find.text('English'), findsOneWidget);
    expect(find.text('Short answer'), findsOneWidget);
    final previous = find.byTooltip('Previous question');
    final next = find.byTooltip('Next question');
    expect(tester.getSize(navigation).height, lessThanOrEqualTo(48));
    expect(tester.getSize(number), const Size.square(48));
    expect(tester.getCenter(previous).dy, tester.getCenter(next).dy);
    await tester.enterText(answer, 'My first draft');
    await tester.ensureVisible(number);
    await tester.enterText(number, '0');
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    expect(find.text('Enter a question number from 1 to 2.'), findsOneWidget);
    expect(find.text('Prompt 2'), findsOneWidget);
    await tester.enterText(number, '1');
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    expect(find.text('Prompt 1'), findsOneWidget);
    await tester.enterText(answer, 'Answer for question one');
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(answer).controller!.text, 'My first draft');
    await _tap(tester, 'Submit');
    expect(session.practice.sent, ['My first draft']);
    await tester.ensureVisible(previous);
    await tester.tap(previous);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(answer).controller!.text,
      'Answer for question one',
    );
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(answer).readOnly, isTrue);
    expect(tester.widget<TextField>(answer).controller!.text, 'My first draft');
    expect(find.text('Correct'), findsOneWidget);
    expect(find.text('Show answer'), findsNothing);
  });
}
