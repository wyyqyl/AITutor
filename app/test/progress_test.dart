import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/progress/data/repositories/progress_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_question_view.dart';
import 'package:ai_tutor/features/progress/data/models/progress_contract.dart';
import 'package:ai_tutor/features/progress/presentation/views/progress_screen.dart';
import 'package:ai_tutor/features/progress/presentation/views/study_limits.dart';
import 'package:ai_tutor/l10n/generated/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Records implements ProgressRepository {
  int revision = 0;
  Map<String, dynamic> example = {};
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
  }) async => [
    EvidenceEntry.fromJson({
      'id': 'sample',
      'question': 'What is 2 + 3?',
      'answer_label': '5',
      'response': '5',
      'item_version_id': 'item-one',
      'answer_format': 'number',
      'choices': [],
      'solution_steps': ['2 + 3 = 5'],
      'original_outcome': 'incorrect',
      'response_mode': 'typed',
      'subject': 'math',
      'source_reference': 'synthetic:sum',
      'item_version': 1,
      'revision': revision,
      'correction_reason': revision > 0 ? 'Checked the addition' : null,
      'outcome': revision > 0 ? 'correct' : 'incorrect',
      'attempt_kind': 'independent',
      'fresh': true,
      'submitted_at': '2026-11-25T05:00:00Z',
      ...example,
    }),
  ];
  @override
  Future<FocusUsage> focusUsage(String child) async => FocusUsage.fromJson({
    'ai_seconds': 0,
    'game_seconds': 0,
    'admitted_turns': 0,
    'redirects': 0,
    'recent_reasons': [],
  });
  @override
  Future<void> correctEvidence(
    EvidenceEntry entry,
    PracticeOutcome outcome,
    String reason, {
    double? earnedMarks,
  }) async {
    expect(entry.revision, 0);
    expect(outcome, PracticeOutcome.correct);
    expect(reason, 'Checked the addition');
    revision++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Session extends IdentitySession {
  _Session()
    : super(() async => throw StateError('Already signed in for this test')) {
    signedIn((isParent: true, childId: null));
  }
  final _records = _Records();
}

Future<void> mount(
  WidgetTester tester,
  Widget body, {
  ProgressRepository? repository,
  double width = 980,
  double scale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 900);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ProviderScope(
      key: ObjectKey(repository),
      overrides: [
        if (repository != null)
          progressRepositoryProvider.overrideWith((_) async => repository),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: SingleChildScrollView(child: body)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('parent correction refreshes the saved evidence', (tester) async {
    final session = _Session();
    addTearDown(session.dispose);
    await mount(
      tester,
      ChildProgress(
        session: session,
        child: 'sample',
        parent: true,
        detail: 'accuracy',
      ),
      repository: session._records,
    );
    await tester.tap(find.text('What is 2 + 3?'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(PracticeQuestionView),
      ),
      findsOneWidget,
    );
    expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isTrue);
    expect(find.text('2 + 3 = 5'), findsOneWidget);
    expect(find.textContaining('Answered '), findsNothing);
    await tester.tap(find.text('Correct assessment'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<PracticeOutcome>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Correct').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Checked the addition');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('What is 2 + 3?'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Revision 1'), findsOneWidget);
  });
  testWidgets('history preserves selected options and non-typed attempts', (
    tester,
  ) async {
    for (final mode in ['typed', 'paper', 'audio_skip']) {
      final session = _Session();
      addTearDown(session.dispose);
      session._records.example = {
        'answer_format': mode == 'typed' ? 'choice' : 'dictation',
        'voices': mode == 'typed' ? [] : ['cmn', 'yue'],
        'choices': [
          {'id': 'a', 'label': 'First option'},
          {'id': 'b', 'label': 'Second option'},
        ],
        'response': mode == 'typed' ? 'b' : 'internal_marker',
        'answer_label': mode == 'typed' ? 'Second option' : 'internal_marker',
        'response_mode': mode,
        'outcome': mode == 'typed' ? 'incorrect' : 'unassessed',
        if (mode == 'typed')
          'feedback': {
            'correct_response': 'a',
            'explanation': 'The first option fits the question.',
          },
      };
      await mount(
        tester,
        ChildProgress(
          key: ValueKey(mode),
          session: session,
          child: 'sample',
          parent: true,
          detail: 'task',
          task: 'subject:math',
        ),
        repository: session._records,
        width: 360,
        scale: 1.3,
      );
      final question = find.text('What is 2 + 3?');
      await tester.ensureVisible(question);
      await tester.tap(question);
      await tester.pumpAndSettle();
      if (mode == 'typed') {
        Finder choice(String label) => find.descendant(
          of: find.byType(BottomSheet),
          matching: find.widgetWithText(OutlinedButton, label),
        );
        expect(
          tester.widget<OutlinedButton>(choice('First option')).onPressed,
          isNull,
        );
        expect(
          tester.widget<OutlinedButton>(choice('Second option')).onPressed,
          isNull,
        );
        expect(choice('Correct answer'), findsOneWidget);
        expect(choice('Your answer'), findsOneWidget);
        expect(
          find.text('The first option fits the question.'),
          findsOneWidget,
        );
      } else {
        expect(find.text('internal_marker'), findsNothing);
        expect(
          find.text(
            mode == 'paper'
                ? 'Answered on paper'
                : 'Skipped because audio was unavailable',
          ),
          findsOneWidget,
        );
      }
      expect(find.text('Check answer'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    }
  });
  testWidgets(
    'limits editor wraps at high text scale and rejects invalid turn caps',
    (tester) async {
      final policy = FocusPolicy.fromJson({
        'version': 0,
        'limits': {
          for (final field in LimitField.values)
            field.key: field == LimitField.game
                ? 17
                : field.isCount
                ? 3
                : 10,
          'explore_subjects': [],
        },
      });
      bool saved = false;
      await mount(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showSelectableSheet<void>(
              context: context,
              builder: (_) => PolicyEditor(
                policy: policy,
                grade: 2,
                save: (v, s, homeworkSolutions) async {
                  expect(v[LimitField.game], 17);
                  expect(v[LimitField.older], 10);
                  expect(v[LimitField.turns], 4);
                  saved = true;
                },
              ),
            ),
            child: const Text('Open limits'),
          ),
        ),
        width: 320,
        scale: 1.5,
      );
      await tester.tap(find.text('Open limits'));
      await tester.pumpAndSettle();
      expect(find.text('Daily games (min)'), findsNothing);
      expect(find.text('Grades 3–6 block (min)'), findsNothing);
      expect(find.text('Grades 1–2 block (min)'), findsOneWidget);
      final field = find.widgetWithText(TextFormField, 'Turns per session');
      await tester.ensureVisible(field);
      await tester.enterText(field, '0');
      final save = find.text('Save changes');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('Enter a whole number from 1 to 100.'), findsOneWidget);
      expect(saved, isFalse);
      await tester.ensureVisible(field);
      await tester.enterText(field, '4');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(saved, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
