import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mistake_log/app/app_scope.dart';
import 'package:mistake_log/data/ai_analysis_store.dart';
import 'package:mistake_log/data/mistake_store.dart';
import 'package:mistake_log/data/practice_store.dart';
import 'package:mistake_log/main.dart';
import 'package:mistake_log/models/ai_models.dart';
import 'package:mistake_log/models/attempt.dart';
import 'package:mistake_log/models/mistake.dart';
import 'package:mistake_log/services/ai_service.dart';
import 'package:mistake_log/services/question_generation_service.dart';

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int tries = 100,
}) async {
  for (var i = 0; i < tries && !condition(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  // Use fixed pumps instead of pumpAndSettle: a focused text cursor or a
  // loading spinner can keep scheduling frames and make pumpAndSettle hang.
  await _settleFrames(tester);
}

Future<void> _settleFrames(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _tapVisible(
  WidgetTester tester,
  Finder finder, {
  bool settle = true,
}) async {
  // The detail screen uses a lazy ListView. Widgets below the fold are not
  // built until the list is scrolled to them.
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(finder, 200);
    await _settleFrames(tester);
  }
  await tester.ensureVisible(finder);
  await _settleFrames(tester);
  await tester.tap(finder);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

class _FakeAiService implements AiService {
  int analyzeCalls = 0;
  int explainCalls = 0;

  @override
  bool get isConfigured => true;

  @override
  Future<MistakeAnalysis> analyzeMistake({
    required Mistake mistake,
    required String subjectName,
    List<Attempt> attempts = const [],
    bool refresh = false,
  }) async {
    analyzeCalls++;
    return MistakeAnalysis(
      concept: 'Linear equations',
      confirmedFacts: const [
        'The question asks to solve 2x + 4 = 8.',
        'The saved answer is 4.',
      ],
      reasoningError: 'The order of operations may have slipped.',
      likelyCauses: const [
        LikelyCause(
          text: 'Divided before subtracting.',
          evidence: 'The saved answer is 4.',
          confidence: 'low',
        ),
      ],
      missingPrerequisites: const ['Inverse operations'],
      suggestedApproach: const [
        'Subtract 4 from both sides.',
        'Divide both sides by 2.',
      ],
      reviewTopics: const ['Linear equations'],
      generatedAt: DateTime(2026, 12, 17, 10),
      model: 'fake-model',
    );
  }

  @override
  Future<String> explainMistake({
    required Mistake mistake,
    required String subjectName,
    required ExplanationStyle style,
    bool refresh = false,
  }) async {
    explainCalls++;
    return 'Tutor note: undo the plus first, then undo the times. '
        'Style used: ${style.shortLabel}.';
  }

  @override
  Future<WeaknessReport> detectWeaknesses({
    required Map<String, Object?> context,
    bool refresh = false,
  }) async => WeaknessReport(
    summary: 'Algebra needs attention first.',
    patterns: const [
      WeaknessPattern(
        topic: 'Algebra',
        mistakeCount: 1,
        evidence: 'One saved mistake in Algebra.',
        recommendation: 'Practice two linear equations.',
        confidence: 'low',
        accuracy: null,
      ),
    ],
    generatedAt: DateTime(2026, 12, 17, 10),
    model: 'fake-model',
  );
}

void main() {
  late Directory hiveDirectory;
  late Box<Map> mistakesBox;
  late Box<Map> classesBox;
  late Box<Map> collectionsBox;
  late Box<Map> questionsBox;
  late Box<Map> attemptsBox;
  late Box<Map> sessionsBox;
  late Box<Map> analysesBox;
  late Box<dynamic> settingsBox;
  late MistakeStore mistakeStore;
  late PracticeStore practiceStore;
  late AiAnalysisStore analysisStore;
  late _FakeAiService aiService;
  late AppServices services;

  var boxCounter = 0;

  setUpAll(() async {
    hiveDirectory = await Directory.systemTemp.createTemp('app-flow-');
    Hive.init(hiveDirectory.path);
  });

  setUp(() async {
    // Open fresh boxes for every test. Hive serializes file operations per
    // box, and a widget test's fake async zone can leave that queue pending
    // for later tests if they share a box.
    final suffix = ++boxCounter;
    mistakesBox = await Hive.openBox<Map>('mistakes_$suffix');
    classesBox = await Hive.openBox<Map>('classes_$suffix');
    collectionsBox = await Hive.openBox<Map>('collections_$suffix');
    questionsBox = await Hive.openBox<Map>('questions_$suffix');
    attemptsBox = await Hive.openBox<Map>('attempts_$suffix');
    sessionsBox = await Hive.openBox<Map>('sessions_$suffix');
    analysesBox = await Hive.openBox<Map>('ai_analyses_$suffix');
    settingsBox = await Hive.openBox<dynamic>('settings_$suffix');
    mistakeStore = MistakeStore(
      mistakesBox,
      classesBox,
      collectionsBox: collectionsBox,
    );
    practiceStore = PracticeStore(
      questionsBox,
      attemptsBox,
      sessionsBox: sessionsBox,
    );
    analysisStore = AiAnalysisStore(analysesBox);
    aiService = _FakeAiService();
    services = AppServices(
      mistakeStore: mistakeStore,
      practiceStore: practiceStore,
      analysisStore: analysisStore,
      aiService: aiService,
      questionGenerator: const FakeQuestionGenerator(),
      settingsBox: settingsBox,
    );
    await mistakeStore.initialize();
    await practiceStore.initialize();
  });

  tearDownAll(() async {
    try {
      await hiveDirectory.delete(recursive: true);
    } catch (_) {
      // Open boxes may keep files locked on some platforms.
    }
  });

  testWidgets(
    'adds a mistake in the editor, finds it in the library, and uses AI on the detail screen',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(1200, 1000));

      await tester.pumpWidget(MistakeLogApp(services: services));
      await tester.pumpAndSettle();

      expect(find.text('Start your mistake log'), findsOneWidget);

      // Theme toggle switches to light mode and saves the choice.
      await tester.tap(find.byKey(const ValueKey('theme-toggle-button')));
      await tester.pumpAndSettle();
      expect(services.themeMode.value, ThemeMode.light);
      await _pumpUntil(tester, () => settingsBox.get('themeMode') == 'light');
      expect(settingsBox.get('themeMode'), 'light');

      // Open the editor and fill an MCQ mistake.
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('add-mistake-button')),
      );
      expect(find.text('Add mistake'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('mistake-prompt-field')),
        'Solve 2x + 4 = 8.',
      );
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey('mistake-topic-field')),
        'Algebra',
      );
      await tester.pump();

      await _tapVisible(
        tester,
        find.byKey(const ValueKey('mistake-subject-field')),
      );
      await tester.tap(find.text('Mathematics').last);
      await tester.pumpAndSettle();

      await _tapVisible(
        tester,
        find.byKey(const ValueKey('type-multipleChoice')),
      );
      await tester.enterText(find.byKey(const ValueKey('option-field-0')), '2');
      await tester.enterText(find.byKey(const ValueKey('option-field-1')), '4');
      await tester.enterText(find.byKey(const ValueKey('option-field-2')), '6');
      await tester.pump();
      await _tapVisible(tester, find.byKey(const ValueKey('correct-toggle-0')));

      await tester.enterText(
        find.byKey(const ValueKey('mistake-explanation-field')),
        'Subtract 4 from both sides, then divide by 2.',
      );
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey('mistake-original-answer-field')),
        '4',
      );
      await tester.enterText(
        find.byKey(const ValueKey('mistake-why-wrong-field')),
        'I divided first.',
      );
      await tester.pump();

      await _tapVisible(
        tester,
        find.byKey(const ValueKey('mistake-tag-field')),
      );
      await tester.enterText(
        find.byKey(const ValueKey('mistake-tag-field')),
        'procedural',
      );
      await tester.pump();
      await _tapVisible(tester, find.byKey(const ValueKey('add-tag-button')));

      await _tapVisible(
        tester,
        find.byKey(const ValueKey('save-mistake-button')),
      );
      await _pumpUntil(
        tester,
        () => find.text('Overview').evaluate().isNotEmpty,
      );

      final saved = mistakeStore.all.single;
      expect(saved.description, 'Solve 2x + 4 = 8.');
      expect(saved.classId, 'mathematics');
      expect(saved.topic, 'Algebra');
      expect(saved.questionType, MistakeQuestionType.multipleChoice);
      expect(saved.answerOptions, ['2', '4', '6']);
      expect(saved.correctOptionIndexes, [0]);
      expect(saved.explanation, contains('Subtract 4'));
      expect(saved.originalAnswer, '4');
      expect(saved.whyWrong, 'I divided first.');
      expect(saved.tags, ['procedural']);

      // Dashboard shows the new activity.
      expect(find.text('Mistakes saved'), findsOneWidget);
      expect(find.text('Weakest topics'), findsOneWidget);
      expect(find.text('1 active'), findsOneWidget);

      // Library lists the mistake and search works.
      await tester.tap(find.text('Library'));
      await tester.pumpAndSettle();
      expect(find.text('1 active · 0 archived'), findsOneWidget);
      expect(find.text('Solve 2x + 4 = 8.'), findsOneWidget);
      expect(find.text('procedural'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('library-search-field')),
        'zzz',
      );
      await tester.pumpAndSettle();
      expect(find.text('No matching mistakes'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('library-search-field')),
        'algebra',
      );
      await tester.pumpAndSettle();
      expect(find.text('Solve 2x + 4 = 8.'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('library-search-field')),
        '',
      );
      await tester.pumpAndSettle();

      // Open the detail screen.
      await tester.tap(find.text('Solve 2x + 4 = 8.'));
      await tester.pumpAndSettle();
      expect(find.text('Answer and review notes'), findsOneWidget);
      expect(find.text('2'), findsWidgets);
      expect(find.text('Your original answer'), findsOneWidget);
      expect(find.text('I divided first.'), findsOneWidget);
      expect(find.text('Mastery and review'), findsOneWidget);

      // Analyze with AI and save the result. The loading spinner keeps
      // animating until the saved analysis is written, so wait with
      // _pumpUntil instead of pumpAndSettle.
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('detail-analyze-button')),
        settle: false,
      );
      await _pumpUntil(
        tester,
        () => find.text('Confirmed from your mistake').evaluate().isNotEmpty,
      );
      expect(find.text('Confirmed from your mistake'), findsOneWidget);
      expect(find.text('Possible causes (not confirmed)'), findsOneWidget);
      expect(find.text('Divided before subtracting.'), findsOneWidget);
      expect(find.text('Answer and review notes'), findsOneWidget);
      expect(aiService.analyzeCalls, 1);
      expect(analysisStore.analysisFor(saved.id), isNotNull);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('detail-analyze-button')),
        200,
      );
      await _settleFrames(tester);
      expect(find.text('Refresh analysis'), findsOneWidget);

      // Explain with the selected style.
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('explain-style-whyWrong')),
      );
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('detail-explain-button')),
        settle: false,
      );
      await _pumpUntil(
        tester,
        () => find.textContaining('Tutor note').evaluate().isNotEmpty,
      );
      expect(find.textContaining('Tutor note'), findsOneWidget);
      expect(find.textContaining('Style used: My mistake'), findsOneWidget);
      expect(aiService.explainCalls, 1);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'library filters, archives, creates collections, and deletes a mistake',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(1200, 1200));
      late String quadraticsId;

      await tester.runAsync(() async {
        await mistakeStore.add(
          Mistake(
            id: 'mA',
            classId: 'mathematics',
            description: 'Hard algebra question.',
            createdAt: DateTime(2026, 12, 12),
            reviewed: false,
            topic: 'Algebra',
            difficulty: MistakeDifficulty.hard,
            priority: MistakePriority.high,
            tags: const ['exam'],
          ),
        );
        await mistakeStore.add(
          Mistake(
            id: 'mB',
            classId: 'physics',
            description: 'Easy physics question.',
            createdAt: DateTime(2026, 12, 11),
            reviewed: false,
            topic: 'Mechanics',
            difficulty: MistakeDifficulty.easy,
          ),
        );
        await mistakeStore.add(
          Mistake(
            id: 'mC',
            classId: 'mathematics',
            description: 'Medium geometry question.',
            createdAt: DateTime(2026, 12, 10),
            reviewed: false,
            topic: 'Geometry',
            difficulty: MistakeDifficulty.medium,
          ),
        );
        await mistakeStore.addCollection('Exam review');
      });

      await tester.pumpWidget(MistakeLogApp(services: services));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Library'));
      await tester.pumpAndSettle();

      expect(find.text('3 active · 0 archived'), findsOneWidget);
      expect(find.text('Hard algebra question.'), findsOneWidget);
      expect(find.text('Easy physics question.'), findsOneWidget);

      // Subject chips filter the list. The chip row scrolls sideways on a
      // 1200 px wide surface, so scroll each chip into view before tapping.
      await _tapVisible(tester, find.text('Physics').first);
      await tester.pumpAndSettle();
      expect(find.text('Easy physics question.'), findsOneWidget);
      expect(find.text('Hard algebra question.'), findsNothing);
      await _tapVisible(tester, find.text('All subjects'));
      await tester.pumpAndSettle();
      expect(find.text('Hard algebra question.'), findsOneWidget);

      // Filter sheet: difficulty Hard narrows the list.
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('library-filter-button')),
      );
      final hardChip = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Hard'),
      );
      await tester.tap(hardChip);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('apply-filters-button')));
      await tester.pumpAndSettle();
      expect(find.text('Hard algebra question.'), findsOneWidget);
      expect(find.text('Medium geometry question.'), findsNothing);
      expect(find.text('Difficulty: Hard'), findsOneWidget);

      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(find.text('Medium geometry question.'), findsOneWidget);

      // Archive hides the mistake until archived items are shown.
      await _tapVisible(tester, find.byKey(const ValueKey('mistake-menu-mA')));
      await tester.tap(find.text('Archive').last);
      await tester.pumpAndSettle();
      await _pumpUntil(
        tester,
        () => mistakeStore.all
            .firstWhere((mistake) => mistake.id == 'mA')
            .reviewed,
      );
      expect(find.text('Hard algebra question.'), findsNothing);
      expect(find.text('2 active · 1 archived'), findsOneWidget);

      await _tapVisible(
        tester,
        find.byKey(const ValueKey('library-filter-button')),
      );
      await tester.tap(
        find.byKey(const ValueKey('filter-show-archived-switch')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('apply-filters-button')));
      await tester.pumpAndSettle();
      expect(find.text('Hard algebra question.'), findsOneWidget);
      expect(find.text('Archived'), findsOneWidget);
      expect(find.text('Archived shown'), findsOneWidget);

      // Restore it again from the card menu.
      await _tapVisible(tester, find.byKey(const ValueKey('mistake-menu-mA')));
      await tester.tap(find.text('Restore').last);
      await tester.pumpAndSettle();
      await _pumpUntil(
        tester,
        () => !mistakeStore.all
            .firstWhere((mistake) => mistake.id == 'mA')
            .reviewed,
      );
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(find.text('Hard algebra question.'), findsOneWidget);

      // Manage collections: create and rename.
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('library-collections-button')),
      );
      expect(find.text('Exam review'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('new-collection-field')),
        'Quadratics',
      );
      await tester.tap(find.byKey(const ValueKey('create-collection-button')));
      await _pumpUntil(
        tester,
        () => mistakeStore.collections.any(
          (collection) => collection.name == 'Quadratics',
        ),
      );
      expect(find.text('Quadratics'), findsOneWidget);
      quadraticsId = mistakeStore.collections
          .firstWhere((collection) => collection.name == 'Quadratics')
          .id;

      await tester.tap(find.byTooltip('Rename Exam review'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('rename-collection-field')),
        'Final review',
      );
      await tester.tap(
        find.byKey(const ValueKey('rename-collection-save-button')),
      );
      await _pumpUntil(
        tester,
        () => mistakeStore.collections.any(
          (collection) => collection.name == 'Final review',
        ),
      );
      // Wait for the rename dialog to leave the tree so its text field no
      // longer shows the new name.
      await _pumpUntil(
        tester,
        () => find
            .byKey(const ValueKey('rename-collection-field'))
            .evaluate()
            .isEmpty,
      );
      expect(find.text('Final review'), findsOneWidget);

      // Dismiss the sheet by tapping the barrier above it.
      await tester.tapAt(const Offset(600, 20));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('new-collection-field')), findsNothing);

      // Add the mistake to the new collection from the card menu.
      await _tapVisible(tester, find.byKey(const ValueKey('mistake-menu-mA')));
      await tester.tap(find.text('Collections').last);
      await tester.pumpAndSettle();
      expect(find.text('Add to collections'), findsOneWidget);
      await tester.tap(find.text('Quadratics'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save-collections-button')));
      await tester.pumpAndSettle();
      await _pumpUntil(
        tester,
        () => mistakeStore.all
            .firstWhere((mistake) => mistake.id == 'mA')
            .collectionIds
            .contains(quadraticsId),
      );
      expect(
        mistakeStore.all
            .firstWhere((mistake) => mistake.id == 'mA')
            .collectionIds,
        contains(quadraticsId),
      );

      // Delete the mistake after confirmation.
      await _tapVisible(tester, find.byKey(const ValueKey('mistake-menu-mA')));
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();
      expect(find.text('Delete this mistake?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('confirm-dialog-button')));
      // The store updates in memory first. Wait for the list to rebuild after
      // the delete is written to disk.
      await _pumpUntil(
        tester,
        () =>
            find.text('Hard algebra question.').evaluate().isEmpty &&
            find.text('2 active · 0 archived').evaluate().isNotEmpty,
      );
      expect(mistakeStore.all.length, 2);
      expect(find.text('Hard algebra question.'), findsNothing);
      expect(find.text('2 active · 0 archived'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('starts a practice session for the chosen weak topic', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1200, 1400));

    await tester.runAsync(() async {
      await mistakeStore.add(
        Mistake(
          id: 'm-algebra',
          classId: 'mathematics',
          description: 'Factor x squared minus 9.',
          createdAt: DateTime(2026, 12, 12),
          reviewed: false,
          topic: 'Algebra',
        ),
      );
      for (var i = 0; i < 2; i++) {
        await mistakeStore.add(
          Mistake(
            id: 'm-geometry-$i',
            classId: 'mathematics',
            description: 'Find the area of a circle $i.',
            createdAt: DateTime(2026, 12, 12),
            reviewed: false,
            topic: 'Geometry',
          ),
        );
      }
    });

    await tester.pumpWidget(MistakeLogApp(services: services));
    await tester.pumpAndSettle();

    // Geometry has two untried mistakes, so it is the weakest topic and its
    // Practice button comes first on the dashboard.
    await _tapVisible(
      tester,
      find.widgetWithText(TextButton, 'Practice').first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Topic: Geometry'), findsOneWidget);
    expect(find.text('Start session (2)'), findsOneWidget);

    // Removing the topic filter returns the full queue.
    tester.widget<InputChip>(find.byType(InputChip)).onDeleted!();
    await tester.pumpAndSettle();
    expect(find.text('Topic: Geometry'), findsNothing);
    expect(find.text('Start session (3)'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
