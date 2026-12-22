import 'package:ai_tutor/core/navigation/workspace_actions.dart';

import 'dart:async';

import 'package:ai_tutor/core/platform/device_audio.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/tasks/data/models/task_models.dart';
import 'package:ai_tutor/features/tasks/data/repositories/dictation_preferences.dart';
import 'package:ai_tutor/features/tasks/data/repositories/task_repository.dart';
import 'package:ai_tutor/features/tasks/data/repositories/stroke_repository.dart';
import 'package:ai_tutor/features/tasks/presentation/view_models/dictation_review_view_model.dart';
import 'package:ai_tutor/features/tasks/presentation/view_models/task_view_models.dart';
import 'package:ai_tutor/features/tasks/presentation/views/dictation_player.dart';
import 'package:ai_tutor/features/tasks/presentation/views/exercise_exit_guard.dart';
import 'package:ai_tutor/features/tasks/presentation/views/task_editor.dart';
import 'package:ai_tutor/l10n/generated/app_localizations.dart';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void _mockPlayback() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    deviceAudio,
    (call) async => call.method == 'playWave',
  );
  addTearDown(() => messenger.setMockMethodCallHandler(deviceAudio, null));
}

class _Tasks implements TaskRepository {
  HouseholdTask? saved;
  StartDictation? started;
  UpdateDictationOptions? updated;
  int played = 0;
  Future<Uint8List>? firstAudio;
  String firstWord = '必雨';
  String secondWord = '雨';
  bool examActive = false;
  final clips = <ReviewAudio>[];
  bool noClip = false;

  @override
  Future<Uint8List> reviewAudio(
    String child,
    String assignment,
    ReviewAudio body,
  ) async {
    clips.add(body);
    if (noClip) throw StateError('no audio');
    return Uint8List.fromList([1, 2]);
  }

  @override
  Future<List<HouseholdTask>> tasks() async => [?saved];

  @override
  Future<HouseholdTask> save(HouseholdTask task) async =>
      saved = task.copyWith(id: 'list', version: 1);

  @override
  Future<DictationSetup> dictationSetup(
    String child,
    String assignment, {
    bool includeWords = true,
  }) async => DictationSetup(
    words: examActive || !includeWords ? [] : [firstWord, secondWord],
    total: 2,
    examActive: examActive,
  );

  @override
  Future<DictationTurn> start(
    String child,
    String assignment,
    StartDictation body,
  ) async {
    started = body;
    return DictationTurn(
      id: 'run',
      mode: body.mode,
      voice: body.voice ?? 'yue',
      position: 0,
      total: body.positions?.length ?? 2,
      repetitions: body.repetitions,
      pauseSeconds: 4,
      secondsLeft: body.mode == 'exam' ? 5 : null,
      word: body.mode != 'learn'
          ? null
          : body.positions?.firstOrNull == 1
          ? '雨'
          : firstWord,
      finished: false,
    );
  }

  @override
  Future<Uint8List> audio(
    String child,
    String assignment,
    DictationTurn current,
  ) async => current.position == 0 && firstAudio != null
      ? await firstAudio!
      : Uint8List(0);

  @override
  Future<DictationTurn> next(
    String child,
    String assignment,
    DictationTurn current, {
    bool manual = false,
  }) async => current.copyWith(
    position: current.position + 1,
    word: current.mode == 'learn' && current.position == 0 ? '雨' : null,
    finished: current.position == 1,
  );

  int discarded = 0;

  @override
  Future<DictationTurn> setDictationOptions(
    String child,
    String assignment,
    String run,
    UpdateDictationOptions body,
  ) async {
    updated = body;
    final turn = await start(child, assignment, started!);
    return turn.copyWith(
      voice: body.voice ?? turn.voice,
      position: body.position,
      repetitions: body.repetitions,
      pauseSeconds: body.secondsPerCharacter * 2,
      word: turn.mode == 'learn' && body.position == 1 ? '雨' : turn.word,
    );
  }

  @override
  Future<DictationTurn> pauseExam(
    String child,
    String assignment,
    DictationTurn turn,
    bool paused,
  ) async => turn.copyWith(paused: paused);

  @override
  Future<void> discardExam(String child, String assignment, String run) async {
    discarded++;
  }

  @override
  Future<DictationTurn> previous(
    String child,
    String assignment,
    DictationTurn current,
  ) async => current.copyWith(
    position: current.position - 1,
    word: current.mode == 'learn' ? firstWord : null,
  );

  @override
  Future<DictationTurn> selectWord(
    String child,
    String assignment,
    String run,
    int position,
  ) async => (await start(child, assignment, started!)).copyWith(
    position: position,
    word: [firstWord, '雨'][started!.positions?[position] ?? position],
  );

  @override
  Future<DictationTurn> reveal(
    String child,
    String assignment,
    DictationTurn current,
  ) async => current.copyWith(word: current.position == 0 ? '必雨' : '雨');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Preferences implements DictationPreferencesRepository {
  DictationPreferences saved = const DictationPreferences();
  List<int>? selection;
  ReviewPicks picks = (join: false, offsets: const {});
  @override
  Future<ReviewPicks> readReview(AssignedTask task) async => picks;
  @override
  Future<void> writeReview(AssignedTask task, ReviewPicks value) async {
    picks = value;
  }

  @override
  Future<DictationPreferences> read(
    AssignedTask task, {
    required bool useLegacy,
  }) async => saved;

  @override
  Future<void> write(AssignedTask task, DictationPreferences value) async {
    saved = value;
  }

  @override
  Future<List<int>?> readSelection(AssignedTask task) async => selection;

  @override
  Future<void> writeSelection(AssignedTask task, List<int> indices) async {
    selection = indices;
  }
}

Future<void> _open(
  WidgetTester tester,
  _Tasks tasks,
  Widget body, {
  StrokeRepository? strokes,
  Archive? cantonese,
  ThemeData? theme,
  _Preferences? preferences,
}) async {
  final actions = ValueNotifier<List<Widget>>(const []);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        taskRepositoryProvider.overrideWith((_) async => tasks),
        dictationPreferencesRepositoryProvider.overrideWithValue(
          preferences ?? _Preferences(),
        ),
        if (strokes != null)
          strokeRepositoryProvider.overrideWithValue(strokes),
        if (cantonese != null)
          pronunciationClipsProvider('yue')
              .overrideWith((_) async => cantonese),
      ],
      child: MaterialApp(
        theme: theme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          appBar: AppBar(
            actions: [
              ValueListenableBuilder(
                valueListenable: actions,
                builder: (_, children, _) =>
                    Row(mainAxisSize: MainAxisSize.min, children: children),
              ),
            ],
          ),
          body: WorkspaceActionScope(
            actions: actions,
            child: SingleChildScrollView(child: body),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _chooseSpeed(WidgetTester tester, int stop) async {
  final slider = find.byType(Slider);
  await tester.ensureVisible(slider);
  final track = tester.getRect(slider);
  await tester.tapAt(
    Offset(track.left + track.width * (0.2 + 0.3 * stop), track.center.dy),
  );
  await tester.pumpAndSettle();
  expect(tester.widget<Slider>(slider).value, stop.toDouble());
}

void _expectSettingsBeforeProgress(WidgetTester tester) {
  final settings = tester.getRect(find.widgetWithText(TextButton, 'Settings'));
  final progress = tester.getRect(find.text('Word 1 of 2'));
  expect(settings.right, lessThan(progress.left));
  expect(settings.center.dy, closeTo(progress.center.dy, 1));
}

void main() {
  test('word review keeps punctuation out and masks whole words only', () {
    final words = sentenceWords("“Don’t,” said Éva's well-known friend.")
        .toList();
    expect(words.map((word) => word.text), [
      'Don’t',
      'said',
      "Éva's",
      'well-known',
      'friend',
    ]);
    expect(
      reviewClue(sentenceWords('In winter, come in!').first),
      '____ winter, come ____!',
    );
    expect(
      reviewWords(sentenceWords('rain, rain!'), join: false),
      hasLength(1),
    );
    expect(reviewClue(sentenceWords('Rain!').first), 'R • • •');
    final chinese = sentenceWords('下雨，雨傘。').toList();
    expect(reviewWords(chinese, join: false).map((w) => w.text), [
      '下',
      '雨',
      '傘',
    ]);
    expect(reviewWords(chinese, join: true).map((w) => w.text), ['下雨', '雨傘']);
    expect(reviewClue(reviewWords(chinese, join: true).last), '下雨，____。');
  });

  const reviewTask = AssignedTask(
    id: 'assignment',
    taskId: 'list',
    taskVersion: 1,
    childId: 'child',
    kind: 'dictation',
    subject: 'english',
    title: 'Sentences',
    voices: ['uk', 'en'],
  );

  testWidgets('only picked words play, and Try later repeats the hard ones', (
    tester,
  ) async {
    final session = IdentitySession(() async => throw StateError('unused'))
      ..signedIn((isParent: false, childId: 'child'));
    addTearDown(session.dispose);
    final tasks = _Tasks()
      ..firstWord = "I can't find the umbrella."
      ..secondWord = 'Bring your raincoat!';
    final preferences = _Preferences()..selection = [0];
    _mockPlayback();
    await _open(
      tester,
      tasks,
      DictationPlayer(session: session, task: reviewTask),
      preferences: preferences,
    );
    Future<void> tap(String label) async {
      final target = find.descendant(
        of: find.byType(Dialog),
        matching: find.text(label),
      );
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('Pick words to review'));
    await tester.pumpAndSettle();
    final start = find.widgetWithText(FilledButton, 'Review selected words');
    expect(tester.widget<FilledButton>(start).onPressed, isNull);
    await tap('raincoat');
    await tap('umbrella');
    await tap("can't");
    await tap("can't");
    expect(find.text('Selected · 2'), findsOneWidget);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final width in [320.0, 390.0, 768.0, 1440.0]) {
      tester.view.physicalSize = Size(width, 840);
      tester.platformDispatcher.textScaleFactorTestValue = width == 320 ? 2 : 1;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    await tap('Review selected words');
    const umbrella = ReviewAudio(
      position: 0,
      start: 17,
      length: 8,
      voice: 'uk',
    );
    const raincoat = ReviewAudio(
      position: 1,
      start: 11,
      length: 8,
      voice: 'uk',
    );
    expect(tasks.clips, [umbrella]);
    expect(find.text('umbrella'), findsNothing);
    await tap('Hint');
    expect(find.text("I can't find the ____."), findsOneWidget);
    await tap('Show answer');
    expect(find.text('umbrella'), findsOneWidget);
    await tap('Try later');
    expect(tasks.clips.last, raincoat);
    await tap('Show answer');
    await tap('Got it');
    expect(find.text('Words to try again · 1'), findsOneWidget);
    tasks.noClip = true;
    await tap('Review tricky words');
    expect(find.text('Word 1 of 1'), findsOneWidget);
    expect(tasks.clips, [umbrella, raincoat, umbrella]);
    expect(find.text("I can't find the ____."), findsOneWidget);
    expect(find.text('Play audio'), findsNothing);
    await tap('Show answer');
    await tap('Got it');
    await tap('Done');
    expect(tasks.started, isNull);
    expect(preferences.selection, [0]);
  });

  testWidgets(
    'Chinese review joins chosen neighbours and rechecks for a new exam',
    (tester) async {
      final session = IdentitySession(() async => throw StateError('unused'))
        ..signedIn((isParent: false, childId: 'child'));
      addTearDown(session.dispose);
      final tasks = _Tasks()..firstWord = '我帶了雨傘。';
      _mockPlayback();
      await _open(
        tester,
        tasks,
        DictationPlayer(
          session: session,
          task: reviewTask.copyWith(subject: 'chinese', voices: ['cmn', 'yue']),
        ),
      );
      await tester.tap(find.text('Pick words to review'));
      await tester.pumpAndSettle();
      Future<void> tap(String label) async {
        final target = find
            .descendant(of: find.byType(Dialog), matching: find.text(label))
            .first;
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap('傘');
      await tap('雨');
      await tap('Read neighbouring characters as one word');
      expect(find.text('Selected · 1'), findsOneWidget);
      expect(find.text('雨傘'), findsOneWidget);
      await tap('Review selected words');
      expect(
        tasks.clips.single,
        const ReviewAudio(position: 0, start: 3, length: 2, voice: 'cmn'),
      );
      await tap('Show answer');
      expect(find.text('雨傘'), findsOneWidget);
      expect(find.text('Change words'), findsNothing);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pick words to review'));
      await tester.pumpAndSettle();
      expect(find.text('雨傘'), findsOneWidget);
      tasks.examActive = true;
      await tap('Review selected words');
      expect(tasks.clips, hasLength(1));
      expect(find.text('傘'), findsNothing);
      expect(find.text('Restart exam'), findsOneWidget);
      expect(find.text('Pick words to review'), findsNothing);
    },
  );

  test(
    'All dictation options round-trip per child, assignment and version',
    () async {
      final original = SharedPreferencesAsyncPlatform.instance;
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      addTearDown(() => SharedPreferencesAsyncPlatform.instance = original);
      final preferences = LocalDictationPreferences(SharedPreferencesAsync.new);
      await preferences.preferences.setString(
        'dictation.v1.${reviewTask.childId}.${reviewTask.subject}',
        '{"mode":"exam"}',
      );
      expect(
        (await preferences.read(reviewTask, useLegacy: true))?.mode,
        'exam',
      );
      expect(await preferences.read(reviewTask, useLegacy: false), isNull);
      const settings = DictationPreferences(
        mode: 'practice',
        voice: 'en',
        rate: 0.6,
        modes: {
          'learn': DictationModeOptions(autoplay: false),
          'practice': DictationModeOptions(
            typing: true,
            practiceStage: 'sentence',
            randomOrder: true,
            autoplay: false,
            automaticNext: true,
            repetitions: 4,
            secondsPerCharacter: 7,
          ),
          'exam': DictationModeOptions(repetitions: 3),
        },
      );
      await preferences.write(reviewTask, settings);
      final reopened = LocalDictationPreferences(SharedPreferencesAsync.new);
      expect(await reopened.read(reviewTask, useLegacy: true), settings);
      for (final other in [
        reviewTask.copyWith(childId: 'sibling'),
        reviewTask.copyWith(id: 'other'),
        reviewTask.copyWith(taskVersion: 2),
      ]) {
        expect(await reopened.read(other, useLegacy: false), isNull);
      }
    },
  );

  test(
    'review offsets persist separately per child, assignment and version',
    () async {
      final original = SharedPreferencesAsyncPlatform.instance;
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      addTearDown(() => SharedPreferencesAsyncPlatform.instance = original);
      final preferences = LocalDictationPreferences(SharedPreferencesAsync.new);
      await preferences.writeSelection(reviewTask, [1]);
      await preferences.writeReview(reviewTask, (
        offsets: {'1.4', '0.3'},
        join: true,
      ));
      final reopened = LocalDictationPreferences(SharedPreferencesAsync.new);
      final saved = await reopened.readReview(reviewTask);
      expect(saved.offsets, {'1.4', '0.3'});
      expect(saved.join, isTrue);
      expect(await reopened.readSelection(reviewTask), [1]);
      for (final other in [
        reviewTask.copyWith(childId: 'sibling'),
        reviewTask.copyWith(id: 'other'),
        reviewTask.copyWith(taskVersion: 2),
      ]) {
        expect((await reopened.readReview(other)).offsets, isEmpty);
      }
    },
  );

  testWidgets(
    'Review reopens edited picks, navigates without grading and hides missing Azure audio',
    (tester) async {
      final session = IdentitySession(() async => throw StateError('unused'))
        ..signedIn((isParent: false, childId: 'child'));
      addTearDown(session.dispose);
      final tasks = _Tasks()
        ..firstWord = 'Under the umbrella.'
        ..secondWord = 'Bring raincoats.';
      final calls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceAudio, (call) async {
        calls.add(call.method);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceAudio, null));
      await _open(
        tester,
        tasks,
        DictationPlayer(session: session, task: reviewTask),
      );
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      final open = find.text('Pick words to review');
      await tap(open);
      await tap(find.text('Under'));
      await tap(find.text('umbrella'));
      await tap(find.byTooltip('Close'));
      await tap(open);
      expect(find.text('Under · umbrella'), findsOneWidget);
      await tap(find.text('Under'));
      await tap(find.text('raincoats'));
      await tap(find.byTooltip('Close'));
      await tap(open);
      expect(find.text('umbrella · raincoats'), findsOneWidget);
      await tap(find.text('Review selected words'));
      expect(
        tasks.clips.single,
        const ReviewAudio(position: 0, start: 10, length: 8, voice: 'uk'),
      );
      expect(calls, contains('playWave'));
      expect(find.text('Play audio'), findsOneWidget);
      tasks.noClip = true;
      await tap(find.byTooltip('Next word'));
      expect(find.text('Word 2 of 2'), findsOneWidget);
      expect(find.text('Play audio'), findsNothing);
      expect(find.text('Bring ____.'), findsOneWidget);
      await tap(find.text('Show answer'));
      await tap(find.text('Try later'));
      expect(find.text('Word 1 of 2'), findsOneWidget);
      await tap(find.byTooltip('Next word'));
      await tap(find.byTooltip('Previous word'));
      expect(find.text('umbrella'), findsNothing);
      await tap(find.text('Show answer'));
      await tap(find.text('Got it'));
      expect(find.text('Words to try again · 1'), findsOneWidget);
      expect(calls, isNot(contains('speak')));
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('switching child closes access to an open word review', (
    tester,
  ) async {
    final session = IdentitySession(() async => throw StateError('unused'))
      ..signedIn((isParent: false, childId: 'child'));
    addTearDown(session.dispose);
    await _open(
      tester,
      _Tasks()..firstWord = 'Bring the umbrella.',
      DictationPlayer(session: session, task: reviewTask),
    );
    await tester.tap(find.text('Pick words to review'));
    await tester.pumpAndSettle();
    expect(find.text('umbrella'), findsOneWidget);
    session.signedIn((isParent: false, childId: 'sibling'));
    await tester.pumpAndSettle();
    expect(find.text('umbrella'), findsNothing);
    expect(find.text('Review selected words'), findsNothing);
  });

  testWidgets('Dictation setup shares audio and word selection across modes', (
    tester,
  ) async {
    final preferences = _Preferences()
      ..saved = DictationPreferences.fromJson({
        'modes': {
          'learn': {'voice': 'cmn'},
        },
      });
    final tasks = _Tasks();
    final session = IdentitySession(() async => throw StateError('unused'))
      ..signedIn((isParent: false, childId: 'child'));
    addTearDown(session.dispose);
    Widget player() => DictationPlayer(
      session: session,
      task: const AssignedTask(
        id: 'assignment',
        taskId: 'list',
        taskVersion: 1,
        childId: 'child',
        kind: 'dictation',
        subject: 'chinese',
        title: 'Weather words',
        voices: ['yue', 'cmn'],
      ),
    );
    await _open(
      tester,
      tasks,
      player(),
      preferences: preferences,
      strokes: const _Strokes({}),
    );
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.byTooltip('Word list'));
    final word = find.widgetWithText(FilterChip, '必雨');
    final mandarin = find.widgetWithText(ChoiceChip, 'Mandarin');
    final cantonese = find.widgetWithText(ChoiceChip, 'Cantonese');
    final select = find.text('Select all');
    final startLearn = find.widgetWithText(FilledButton, 'Start learning');
    final startPractice = find.widgetWithText(FilledButton, 'Start practice');
    final startExam = find.widgetWithText(FilledButton, 'Start exam');
    final learnMode = find.widgetWithText(ChoiceChip, 'Learn');
    final practiceMode = find.widgetWithText(ChoiceChip, 'Practice');
    final examMode = find.widgetWithText(ChoiceChip, 'Exam');
    final modePanel = find.ancestor(
      of: learnMode,
      matching: find.byType(Panel),
    );
    final modeOptions = find.descendant(
      of: modePanel,
      matching: find.byType(Switch),
    );
    final paper = find.byTooltip('Create dictation paper');
    expect(find.byType(Slider), findsNothing);
    await tap(find.text('Round settings'));
    expect(tester.widget<ChoiceChip>(mandarin).selected, isTrue);
    expect(tester.widget<Slider>(find.byType(Slider)).value, 1);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    tester.view.devicePixelRatio = 1;
    for (final width in [320.0, 390.0, 768.0, 1440.0]) {
      tester.view.physicalSize = Size(width, 840);
      await tester.pumpAndSettle();
      expect(modeOptions, findsOneWidget);
      expect(
        tester.getBottomLeft(learnMode).dy,
        lessThan(tester.getTopLeft(modeOptions).dy),
      );
      expect(
        tester.getBottomLeft(modeOptions).dy,
        lessThan(tester.getTopLeft(startLearn).dy),
      );
      expect(
        tester.getBottomLeft(word).dy,
        lessThan(tester.getTopLeft(mandarin).dy),
      );
      expect(tester.getSize(learnMode).height, greaterThanOrEqualTo(64));
      expect(
        tester.getBottomLeft(find.text('Fast')).dy,
        lessThan(tester.getTopLeft(find.text('Learn')).dy),
      );
      final speedLabel = tester.getRect(find.text('Playback speed'));
      final slider = tester.getRect(find.byType(Slider));
      expect(speedLabel.right, lessThan(slider.left));
      expect(speedLabel.center.dy, inInclusiveRange(slider.top, slider.bottom));
      expect(paper, findsNothing);
      expect(tester.takeException(), isNull);
    }
    expect(tester.widget<ChoiceChip>(learnMode).selected, isTrue);
    await tap(find.text('Clear selection'));
    expect(tester.widget<FilledButton>(startLearn).onPressed, isNull);
    expect(tester.getCenter(select).dx, greaterThan(tester.getCenter(word).dx));
    expect(
      tester.getBottomLeft(select).dy,
      lessThanOrEqualTo(tester.getTopLeft(word).dy),
    );
    await tap(select);
    expect(tester.widget<FilterChip>(word).selected, isTrue);
    await tap(word);
    await tap(cantonese);
    await _chooseSpeed(tester, 2);
    await tap(find.byType(Switch));
    await tap(practiceMode);
    expect(tester.widget<ChoiceChip>(practiceMode).selected, isTrue);
    expect(tester.widget<ChoiceChip>(learnMode).selected, isFalse);
    expect(startPractice, findsOneWidget);
    expect(paper, findsNothing);
    tester.view.physicalSize = const Size(320, 840);
    await tester.pumpAndSettle();
    final advance = find.text('Go to the next word automatically');
    final advanceSwitch = find.descendant(
      of: find.widgetWithText(
        SwitchListTile,
        'Go to the next word automatically',
      ),
      matching: find.byType(Switch),
    );
    final random = find.widgetWithText(SwitchListTile, 'Random order');
    expect(find.text('Plays per word'), findsNothing);
    expect(
      tester.getCenter(advance).dy,
      closeTo(tester.getCenter(advanceSwitch).dy, 1),
    );
    expect(tester.widget<FilterChip>(word).selected, isFalse);
    expect(tester.widget<Slider>(find.byType(Slider)).value, 2);
    expect(tester.widget<ChoiceChip>(cantonese).selected, isTrue);
    await tap(advanceSwitch);
    expect(find.text('Plays per word'), findsOneWidget);
    expect(find.text('Writing time per character'), findsOneWidget);
    await tap(examMode);
    expect(tester.widget<ChoiceChip>(examMode).selected, isTrue);
    expect(startExam, findsOneWidget);
    await tap(random);
    expect(tester.widget<FilterChip>(word).selected, isFalse);
    expect(paper, findsNothing);
    await tap(find.byTooltip('Increase Plays per word'));
    await tester.pumpWidget(const SizedBox.shrink());
    await _open(
      tester,
      tasks,
      player(),
      preferences: preferences,
      strokes: const _Strokes({}),
    );
    expect(find.text('3'), findsOneWidget);
    await tap(find.byTooltip('Word list'));
    await tap(find.text('Round settings'));
    expect(tester.widget<Slider>(find.byType(Slider)).value, 2);
    await tap(practiceMode);
    expect(tester.widget<Switch>(advanceSwitch).value, isTrue);
    expect(tester.widget<SwitchListTile>(random).value, isFalse);
    await tap(learnMode);
    expect(random, findsNothing);
    expect(tester.widget<FilterChip>(word).selected, isFalse);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    await tap(examMode);
    expect(tester.widget<SwitchListTile>(random).value, isTrue);
    await tap(startExam);
    expect(tasks.started?.randomOrder, isTrue);
    expect(tasks.started?.positions, [1]);
    expect(tasks.started?.mode, 'exam');
    expect(tasks.started?.voice, 'yue');
    expect(tasks.started?.repetitions, 3);
    expect(find.text('Word 1 of 1'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    tasks.examActive = true;
    await _open(tester, tasks, player(), preferences: preferences);
    expect(tester.widget<ChoiceChip>(examMode).selected, isTrue);
    expect(tester.widget<ChoiceChip>(learnMode).onSelected, isNull);
    expect(tester.widget<ChoiceChip>(practiceMode).onSelected, isNull);
    expect(find.widgetWithText(FilledButton, 'Restart exam'), findsOneWidget);
    expect(word, findsNothing);
    expect(find.text('Pick words to review'), findsNothing);
  });

  testWidgets('A parent saves a dictation list before selecting any child', (
    tester,
  ) async {
    final tasks = _Tasks();
    final session = IdentitySession(() async => throw StateError('unused'))
      ..signedIn((isParent: true, childId: null));
    addTearDown(session.dispose);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 840);
    HouseholdTask? saved;
    await _open(
      tester,
      tasks,
      Consumer(
        builder: (_, ref, _) => TaskEditor(
          commands: ref.watch(taskCommandsProvider(session)),
          task: const HouseholdTask(
            kind: 'dictation',
            subject: 'chinese',
            language: 'zh-HK',
            voice: 'yue',
          ),
          onSaved: (task) => saved = task,
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final width in [390.0, 768.0, 1440.0]) {
      tester.view.physicalSize = Size(width, 840);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    final printer = find.byWidgetPredicate(
      (widget) =>
          widget is IconButton && widget.tooltip == 'Create dictation paper',
    );
    expect(tester.widget<IconButton>(printer).onPressed, isNull);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Title'),
      'Weather words',
    );
    Future<void> add(String word) async {
      await tester.tap(find.byTooltip('Add to word list'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byWidgetPredicate(
          (widget) =>
              widget is MenuItemButton && widget.semanticsLabel == 'Add word',
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).last, word);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    await add('Clouds');
    expect(find.text('English'), findsOneWidget);
    expect(printer, findsNothing);
    expect(find.text('Mandarin'), findsNothing);
    await add('雨傘');
    expect(
      find.textContaining('Use either Chinese or English'),
      findsOneWidget,
    );
    final saveButton = find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == 'Save',
    );
    expect(tester.widget<IconButton>(saveButton).onPressed, isNull);
    await tester.tap(find.byTooltip('Delete word').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Chinese'), findsOneWidget);
    await add('晴朗');
    await tester.tap(find.text('晴朗'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Delete word'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField).last).style?.fontFamily,
      'FreeHKKai',
    );
    await tester.enterText(find.byType(TextFormField).last, '晴天');
    await tester.tap(find.byTooltip('Done'));
    await tester.pumpAndSettle();
    await add('冬天');
    await tester.tap(find.byTooltip('Delete word').last);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AlertDialog, '冬天'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('冬天'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete word').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    tester
        .widget<ReorderableListView>(find.byType(ReorderableListView))
        .onReorderItem!(1, 0);
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(printer).onPressed, isNotNull);
    expect(
      find.descendant(of: find.byType(AppBar), matching: printer),
      findsOneWidget,
    );
    expect(tasks.saved, isNull);
    await tester.tap(find.byTooltip('Save'));
    await tester.pumpAndSettle();
    expect(tasks.saved?.words, ['晴天', '雨傘']);
    expect(tasks.saved?.subject, 'chinese');
    expect(tasks.saved?.voice, isNull);
    expect(saved?.title, 'Weather words');
  });

  for (final stalled in [false, true]) {
    testWidgets(
      'Exam advances on time with ${stalled ? 'pending' : 'completed'} playback',
      (tester) async {
        final downloaded = Completer<Uint8List>();
        final tasks = _Tasks()..firstAudio = stalled ? downloaded.future : null;
        final session = IdentitySession(() async => throw StateError('unused'))
          ..signedIn((isParent: false, childId: 'child'));
        addTearDown(session.dispose);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final playback = Completer<bool>();
        messenger.setMockMethodCallHandler(deviceAudio, (call) async {
          if (call.method == 'playWave') {
            expect((call.arguments as Map)['rate'], stalled ? 0.6 : 0.8);
            tasks.played++;
            if (stalled && tasks.played == 1) return playback.future;
          }
          if (call.method == 'stopWave' && !playback.isCompleted) {
            playback.complete(true);
          }
          return true;
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(deviceAudio, null),
        );
        await _open(
          tester,
          tasks,
          DictationPlayer(
            session: session,
            task: const AssignedTask(
              id: 'assignment',
              taskId: 'list',
              taskVersion: 1,
              childId: 'child',
              kind: 'dictation',
              subject: 'chinese',
              title: 'Weather words',
            ),
          ),
        );
        await tester.tap(find.widgetWithText(ChoiceChip, 'Exam'));
        await tester.pumpAndSettle();
        expect(find.text('Plays per word'), findsOneWidget);
        if (!stalled) {
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(320, 780);
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          await tester.pumpAndSettle();
          expect(find.text('Writing time per character'), findsOneWidget);
          expect(find.byType(DropdownButtonFormField<int>), findsNothing);
          final pace = find.byTooltip('Increase Writing time per character');
          await tester.ensureVisible(pace);
          await tester.tap(pace);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        } else {
          await tester.tap(find.text('Round settings'));
          await tester.pumpAndSettle();
          await _chooseSpeed(tester, 0);
        }
        final start = find.widgetWithText(FilledButton, 'Start exam');
        await tester.ensureVisible(start);
        await tester.tap(start);
        if (stalled) {
          await tester.pump();
          await tester.pump(const Duration(seconds: 6));
          expect(tasks.played, 0);
          expect(find.text('Word 1 of 2'), findsOneWidget);
          expect(find.text('Listen to the word'), findsOneWidget);
          downloaded.complete(Uint8List(0));
        }
        await tester.pumpAndSettle();
        expect(tasks.started?.mode, 'exam');
        expect(tasks.started?.secondsPerCharacter, stalled ? 2 : 3);
        expect(tasks.played, stalled ? 1 : 2);
        expect(find.text('Word 1 of 2'), findsOneWidget);
        expect(find.byTooltip('Show answer'), findsNothing);
        expect(find.byKey(const ValueKey('stroke-demo')), findsNothing);
        expect(find.text('Next word'), findsOneWidget);
        expect(find.text('Previous word'), findsNothing);
        await tester.pump(Duration(seconds: stalled ? 4 : 3));
        expect(find.text('Word 1 of 2'), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        if (stalled) {
          expect(find.text('Word 1 of 2'), findsOneWidget);
          await tester.pump(const Duration(seconds: 2));
        }
        await tester.pumpAndSettle();
        expect(find.text('Word 2 of 2'), findsOneWidget);
        expect(tasks.played, stalled ? 3 : 4);
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        expect(
          find.text('You’ve reached the end of the list.'),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  }

  testWidgets('Learn uses bundled paths for each character', (tester) async {
    final bundled = AssetStrokeRepository(rootBundle);
    await tester.runAsync(() async {
      for (final (query, language) in [
        ('cing4', 'yue'),
        ('qing', 'cmn'),
        ('qíng', 'cmn'),
        ('晴天', 'yue'),
      ]) {
        final matches = await bundled.find(query, language);
        expect(matches.map((item) => item.character), containsAll(['晴', '情']));
        expect(
          matches.firstWhere((item) => item.character == '晴').example,
          '晴天',
        );
      }
      expect(await bundled.find('missing', 'cmn'), isEmpty);
    });
    final values = await tester.runAsync(
      () async => {
        for (final letter in ['必', '雨', '望', '亮'])
          letter: await bundled.read(letter),
      },
    );
    expect(values!['必']!.hongKong, isTrue);
    expect(values['必']!.outlines, hasLength(5));
    expect(values['雨']!.outlines, hasLength(8));
    expect(values['望']!.outlines.first, startsWith('M315.9,636.6'));
    expect(values['亮']!.outlines.first, startsWith('M514.5,703.7'));
    final cantonese = await tester.runAsync(() async {
      final bytes = await rootBundle.load('assets/strokes/yue.zip');
      return ZipDecoder().decodeBytes(Uint8List.sublistView(bytes));
    });
    final recorded = cantonese!.findFile('bit1.mp3')!.content;
    final mandarin = await tester.runAsync(() async {
      final bytes = await rootBundle.load('assets/strokes/cmn.zip');
      return ZipDecoder().decodeBytes(Uint8List.sublistView(bytes));
    });
    expect(mandarin!.findFile('bì.mp3')!.content, isNotEmpty);
    final session = IdentitySession(() async => throw StateError('unused'))
      ..signedIn((isParent: false, childId: 'child'));
    addTearDown(session.dispose);
    const wordList = '必，雨！望亮';
    final tasks = _Tasks()..firstWord = wordList;
    final played = <Map<Object?, Object?>>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceAudio, (call) async {
      expect(call.method, isNot('speak'));
      if (call.method == 'playWave') {
        played.add(call.arguments as Map<Object?, Object?>);
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(deviceAudio, null));
    await _open(
      tester,
      tasks,
      DictationPlayer(
        session: session,
        task: const AssignedTask(
          id: 'assignment',
          taskId: 'list',
          taskVersion: 1,
          childId: 'child',
          kind: 'dictation',
          subject: 'chinese',
          title: 'Weather words',
          voices: ['yue', 'cmn'],
        ),
      ),
      strokes: _Strokes(values),
      cantonese: cantonese,
      theme: tutorTheme(Brightness.dark),
    );
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Round settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mandarin'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Round settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Start learning'));
    await tester.pumpAndSettle();
    expect(tasks.started?.voice, 'cmn');
    final demo = find.byKey(const ValueKey('stroke-demo'));
    final size = tester.getSize(demo);
    final colors = Theme.of(tester.element(demo)).colorScheme;
    final complete = paints;
    for (var stroke = 0; stroke < 5; stroke++) {
      complete.path(color: colors.onSurface);
    }
    expect(
      (Canvas canvas) =>
          tester.widget<CustomPaint>(demo).painter!.paint(canvas, size),
      complete,
    );
    expect(tester.widget<Text>(find.text('必')).style?.fontFamily, 'FreeHKKai');
    expect(find.widgetWithText(TextButton, '，'), findsNothing);
    expect(find.widgetWithText(TextButton, '！'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, '必'), findsNothing);
    expect(values['必']!.radical, '心');
    expect(values['雨']!.cantonese, 'jyu5');
    expect(values['必']!.relatedWords, contains('必須'));
    expect(values['雨']!.relatedWords, contains('下雨'));
    expect(find.text('Radical'), findsOneWidget);
    expect(find.text('Mandarin'), findsOneWidget);
    expect(find.text('Cantonese'), findsOneWidget);
    final wordCard = find.byKey(const ValueKey('related-words-card'));
    final word = find.descendant(of: wordCard, matching: find.text('必須'));
    final counter = find.byKey(const ValueKey('stroke-counter'));
    expect(word, findsOneWidget);
    expect(tester.widget<Text>(word).style?.fontSize, greaterThan(20));
    expect(find.text('Words with 必'), findsNothing);
    expect(counter, findsNothing);
    expect(find.byIcon(Icons.info_outline), findsNothing);
    expect(
      tester
          .element(find.text('bit1'))
          .findAncestorWidgetOfExactType<Row>()!
          .children
          .first,
      isA<Icon>(),
    );
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final width in [320.0, 600.0, 768.0, 1440.0]) {
      tester.view.physicalSize = Size(width, 880);
      tester.platformDispatcher.textScaleFactorTestValue = width == 320 ? 2 : 1;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('dictation-learn-word-list')),
        width == 320 ? findsNothing : findsOneWidget,
      );
      final mandarin = tester.getCenter(find.byTooltip('Play Mandarin')).dx;
      final cantonese = tester.getCenter(find.byTooltip('Play Cantonese')).dx;
      expect(
        tester.getCenter(wordCard).dx,
        closeTo((mandarin + cantonese) / 2, 0.1),
      );
      expect(tester.getTopLeft(word).dx, tester.getTopLeft(wordCard).dx + 12);
      if (width == 1440) {
        expect(
          tester.getSize(find.byTooltip('Play Mandarin')).width,
          lessThanOrEqualTo(140),
        );
      }
      for (final (name, lines) in [('田字格', 2), ('米字格', 4), ('九宮格', 4)]) {
        final control = find.byWidgetPredicate(
          (widget) => widget is IconButton && widget.tooltip == name,
        );
        await tester.ensureVisible(control);
        await tester.tap(control);
        await tester.pumpAndSettle();
        expect(tester.widget<IconButton>(control).isSelected, isTrue);
        final guide = paints;
        for (var line = 0; line < lines * 8; line++) {
          guide.line(
            color: Color.lerp(colors.outline, colors.surface, 0.22),
            strokeWidth: 1.25,
          );
        }
        guide.path();
        expect(
          (Canvas canvas) => tester
              .widget<CustomPaint>(demo)
              .painter!
              .paint(canvas, tester.getSize(demo)),
          guide,
        );
        await tester.tap(control);
        await tester.pumpAndSettle();
        expect(tester.widget<IconButton>(control).isSelected, isFalse);
      }
    }
    final yue = find.text(values['必']!.cantonese!);
    await tester.ensureVisible(yue);
    await tester.tap(yue);
    await tester.pumpAndSettle();
    expect(played.single, {'bytes': recorded, 'rate': 0.8});
    final play = find.byTooltip('Play strokes');
    final stop = find.byTooltip('Stop and show all strokes');
    await tester.ensureVisible(play);
    final board = tester.getRect(demo);
    expect(tester.getBottomRight(play).dy, greaterThan(board.bottom));
    expect(tester.getBottomRight(play).dx, greaterThan(board.right));
    expect(tester.getBottomLeft(stop).dy, greaterThan(board.bottom));
    expect(tester.getBottomLeft(stop).dx, lessThan(board.left));
    await tester.tap(play);
    await tester.pump();
    expect(tester.widget<Text>(counter).data, '1');
    await tester.pump(const Duration(milliseconds: 550));
    expect(tester.widget<Text>(counter).data, '2');
    expect(find.byTooltip('Pause strokes'), findsOneWidget);
    await tester.tap(find.byTooltip('Pause strokes'));
    await tester.pumpAndSettle();
    expect(counter, findsNothing);
    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(counter, findsNothing);

    tester.view.physicalSize = const Size(390, 620);
    await tester.pumpAndSettle();
    final trace = find.byTooltip('Trace character');
    await tester.ensureVisible(trace);
    expect(tester.getTopRight(trace).dy, lessThan(tester.getRect(demo).top));
    expect(
      tester.getTopRight(trace).dx,
      greaterThan(tester.getRect(demo).right),
    );
    await tester.tap(trace);
    await tester.pumpAndSettle();
    expect(counter, findsNothing);
    await tester.ensureVisible(demo);
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    final offset = scroll.position.pixels;
    final finger = await tester.startGesture(tester.getCenter(demo));
    await finger.moveBy(const Offset(0, -50));
    await finger.up();
    await tester.pump();
    expect(scroll.position.pixels, offset);
    expect(counter, findsNothing);
    final ink = paints;
    for (var stroke = 0; stroke < 5; stroke++) {
      ink.path(style: PaintingStyle.fill);
    }
    ink.path(color: colors.primary, style: PaintingStyle.stroke);
    void paintBoard(Canvas canvas) => tester
        .widget<CustomPaint>(demo)
        .painter!
        .paint(canvas, tester.getSize(demo));
    expect(paintBoard, ink);
    final clear = find.byTooltip('Clear tracing');
    await tester.ensureVisible(clear);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(paintBoard, isNot(ink));
    expect(counter, findsNothing);
    await tester.ensureVisible(stop);
    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(counter, findsNothing);
    expect(paintBoard, complete);

    tester.view.physicalSize = const Size(1440, 880);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(TextButton, '雨'));
    await tester.tap(find.widgetWithText(TextButton, '雨'));
    await tester.pumpAndSettle();
    expect(find.text('下雨'), findsOneWidget);
    expect(find.text('必須'), findsNothing);
    expect(find.byTooltip('Play strokes'), findsOneWidget);
    await tester.ensureVisible(play);
    await tester.tap(play);
    await tester.pump(const Duration(seconds: 5));
    expect(counter, findsNothing);

    for (final (letter, count) in [('望', 11), ('亮', 9)]) {
      final character = find.widgetWithText(TextButton, letter);
      await tester.ensureVisible(character);
      await tester.tap(character);
      await tester.pumpAndSettle();
      final outlined = paints;
      for (var stroke = 0; stroke < count; stroke++) {
        outlined.path(color: colors.onSurface);
      }
      expect(paintBoard, outlined);
    }
    await tester.ensureVisible(find.text('Next word'));
    final previous = find.widgetWithText(OutlinedButton, 'Previous word');
    expect(tester.widget<OutlinedButton>(previous).onPressed, isNull);
    await tester.tap(find.widgetWithText(ListTile, '雨'));
    await tester.pumpAndSettle();
    expect(find.text('Word 2 of 2'), findsOneWidget);
    await tester.tap(previous);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, '必'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Practice can revisit a word with its answer hidden', (
    tester,
  ) async {
    final session = IdentitySession(() async => throw StateError('unused'))
      ..signedIn((isParent: false, childId: 'child'));
    addTearDown(session.dispose);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceAudio, (_) async => true);
    addTearDown(() => messenger.setMockMethodCallHandler(deviceAudio, null));
    await _open(
      tester,
      _Tasks(),
      DictationPlayer(
        session: session,
        task: const AssignedTask(
          id: 'assignment',
          taskId: 'list',
          taskVersion: 1,
          childId: 'child',
          kind: 'dictation',
          subject: 'chinese',
          title: 'Weather words',
        ),
      ),
      strokes: const _Strokes({}),
    );
    await tester.tap(find.widgetWithText(ChoiceChip, 'Practice'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Start practice'));
    await tester.pumpAndSettle();
    expect(
      tester.getBottomLeft(find.text('Show answer')).dy,
      lessThan(
        tester.getTopLeft(find.widgetWithText(OutlinedButton, 'Next word')).dy,
      ),
    );
    expect(find.text('Pick words to review'), findsNothing);
    await tester.tap(find.text('Show answer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pick words to review'));
    await tester.pumpAndSettle();
    expect(find.byType(FilterChip), findsNWidgets(2));
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Word 1 of 2'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '必'), findsNothing);
    expect(find.widgetWithText(TextButton, '必'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '雨'));
    await tester.pumpAndSettle();
    expect(find.text('Stroke data is unavailable for 雨.'), findsOneWidget);
    await tester.tap(find.text('Hide answer'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, '必'), findsNothing);
    expect(find.text('Stroke data is unavailable for 雨.'), findsNothing);
    await tester.tap(find.text('Show answer'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, '必'), findsOneWidget);
    await tester.tap(find.text('Next word'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Previous word'));
    await tester.pumpAndSettle();
    expect(find.text('Word 1 of 2'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '必'), findsNothing);
  });

  testWidgets('Learn and Practice settings apply to the current word', (
    tester,
  ) async {
    final session = IdentitySession(() async => throw StateError('unused'))
      ..signedIn((isParent: false, childId: 'child'));
    addTearDown(session.dispose);
    final tasks = _Tasks();
    final preferences = _Preferences();
    final rates = <double>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceAudio, (call) async {
      if (call.method == 'playWave') {
        final args = call.arguments;
        rates.add(args is Map ? args['rate'] as double : 1);
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(deviceAudio, null));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final guard = ExerciseExitGuard();
    await _open(
      tester,
      tasks,
      DictationPlayer(
        session: session,
        exitGuard: guard,
        task: const AssignedTask(
          id: 'assignment',
          taskId: 'list',
          taskVersion: 1,
          childId: 'child',
          kind: 'dictation',
          subject: 'chinese',
          title: 'Weather words',
          voices: ['yue', 'cmn'],
        ),
      ),
      preferences: preferences,
      strokes: const _Strokes({}),
    );
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.widgetWithText(FilledButton, 'Start learning'));
    for (final width in [320.0, 768.0, 1440.0]) {
      tester.view.physicalSize = Size(width, 640);
      await tester.pumpAndSettle();
      _expectSettingsBeforeProgress(tester);
      for (final label in ['Previous word', 'Play audio', 'Next word']) {
        final size = tester.getSize(
          find
              .ancestor(
                of: find.text(label),
                matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
              )
              .first,
        );
        expect(size.width, greaterThanOrEqualTo(64));
        expect(size.height, greaterThanOrEqualTo(64));
      }
      expect(tester.takeException(), isNull);
    }
    tester.view.physicalSize = const Size(320, 640);
    await tester.pumpAndSettle();
    await tap(find.text('Next word'));
    await tap(find.text('Settings'));
    await tap(find.widgetWithText(ChoiceChip, 'Mandarin'));
    await _chooseSpeed(tester, 0);
    await tap(find.byType(Switch));
    await tap(find.text('Save'));
    expect(tasks.updated?.position, 1);
    expect(tasks.updated?.voice, 'cmn');
    expect(preferences.saved.modes['learn']?.autoplay, isFalse);
    expect(preferences.saved.voice, 'cmn');
    expect(preferences.saved.rate, 0.6);
    expect(find.text('Word 2 of 2'), findsOneWidget);
    expect(rates, [0.8, 0.8]);
    await tap(find.text('Play audio'));
    expect(rates.last, 0.6);
    expect(await guard.mayExit(), isTrue);
    await tester.pumpAndSettle();

    await tap(find.widgetWithText(ChoiceChip, 'Practice'));
    await tap(find.widgetWithText(FilledButton, 'Start practice'));
    expect(tasks.started?.voice, 'cmn');
    _expectSettingsBeforeProgress(tester);
    await tap(find.text('Settings'));
    await tap(find.byType(Switch));
    await tap(find.byTooltip('Increase Plays per word'));
    await tap(find.byTooltip('Increase Writing time per character'));
    final before = rates.length;
    await tap(find.text('Save'));
    expect(tasks.updated?.position, 0);
    expect(tasks.updated?.repetitions, 3);
    expect(tasks.updated?.secondsPerCharacter, 3);
    expect(rates.skip(before), [0.6, 0.6, 0.6]);
    expect(find.text('6 s'), findsOneWidget);
    await tap(find.text('Settings'));
    await tester.pump(const Duration(seconds: 10));
    final cancel = MaterialLocalizations.of(
      tester.element(find.byType(SheetPanel)),
    ).cancelButtonLabel;
    await tap(find.text(cancel));
    expect(find.text('Word 1 of 2'), findsOneWidget);
    expect(find.text('6 s'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('Timed Practice repeats each word and waits before advancing', (
    tester,
  ) async {
    final session = IdentitySession(() async => throw StateError('unused'))
      ..signedIn((isParent: false, childId: 'child'));
    addTearDown(session.dispose);
    final tasks = _Tasks();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceAudio, (call) async {
      if (call.method == 'playWave') tasks.played++;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(deviceAudio, null));
    await _open(
      tester,
      tasks,
      DictationPlayer(
        session: session,
        task: const AssignedTask(
          id: 'assignment',
          taskId: 'list',
          taskVersion: 1,
          childId: 'child',
          kind: 'dictation',
          subject: 'english',
          title: 'Spelling',
        ),
      ),
      preferences: _Preferences()
        ..saved = const DictationPreferences(
          mode: 'practice',
          modes: {
            'practice': DictationModeOptions(
              automaticNext: true,
              repetitions: 3,
              secondsPerCharacter: 30,
            ),
          },
        ),
    );
    expect(find.text('30 s'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is IconButton &&
                  widget.tooltip == 'Increase Writing time per character',
            ),
          )
          .onPressed,
      isNull,
    );
    final start = find.widgetWithText(FilledButton, 'Start practice');
    await tester.ensureVisible(start);
    await tester.tap(start);
    await tester.pumpAndSettle();
    expect(tasks.started?.secondsPerCharacter, 30);
    expect(tasks.played, 3);
    expect(find.text('4 s'), findsOneWidget);
    await tester.tap(find.text('Show answer'));
    await tester.pump();
    await tester.tap(find.text('Hide answer'));
    await tester.pump();
    expect(find.text('Show answer'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Word 1 of 2'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(tasks.played, 6);
    expect(find.text('Word 2 of 2'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
    'Exam pause, manual next, and confirmed exit return to dictation modes',
    (tester) async {
      final session = IdentitySession(() async => throw StateError('unused'))
        ..signedIn((isParent: false, childId: 'child'));
      addTearDown(session.dispose);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceAudio, (_) async => true);
      addTearDown(() => messenger.setMockMethodCallHandler(deviceAudio, null));
      final guard = ExerciseExitGuard();
      final tasks = _Tasks();
      await _open(
        tester,
        tasks,
        DictationPlayer(
          session: session,
          exitGuard: guard,
          task: const AssignedTask(
            id: 'list',
            taskId: 'task',
            taskVersion: 1,
            childId: 'child',
            kind: 'dictation',
            subject: 'chinese',
            title: 'Weather words',
            voices: ['yue', 'cmn'],
          ),
        ),
      );
      Future<void> tap(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tester.tap(find.widgetWithText(ChoiceChip, 'Exam'));
      await tester.pumpAndSettle();
      await tap('Start exam');
      expect(find.text('4 s'), findsOneWidget);
      expect(find.text('Previous word'), findsNothing);
      _expectSettingsBeforeProgress(tester);
      await tap('Pause');
      await tap('Settings');
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Mandarin'))
            .onSelected,
        isNull,
      );
      expect(find.text('Plays per word'), findsNothing);
      await _chooseSpeed(tester, 0);
      await tap('Save');
      expect(tasks.updated, isNull);
      await tester.pump(const Duration(seconds: 12));
      expect(find.text('Word 1 of 2'), findsOneWidget);
      expect(find.text('Exam paused'), findsOneWidget);
      await tap('Resume');
      await tap('Next word');
      expect(find.text('Word 2 of 2'), findsOneWidget);
      final firstExit = guard.mayExit();
      await tester.pumpAndSettle();
      await tap('Keep going');
      expect(await firstExit, isFalse);
      final exit = guard.mayExit();
      await tester.pumpAndSettle();
      await tap('End exam');
      expect(await exit, isTrue);
      expect(tasks.discarded, 1);
      expect(find.widgetWithText(FilledButton, 'Start exam'), findsOneWidget);
    },
  );
}

class _Strokes implements StrokeRepository {
  @override
  Future<List<CharacterMatch>> find(String query, String language) async => [];
  const _Strokes(this.values);
  final Map<String, StrokeOrder?> values;

  @override
  Future<StrokeOrder?> read(String character) async => values[character];
}
