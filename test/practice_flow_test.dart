import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mistake_log/app/app_scope.dart';
import 'package:mistake_log/app/app_theme.dart';
import 'package:mistake_log/data/ai_analysis_store.dart';
import 'package:mistake_log/data/mistake_store.dart';
import 'package:mistake_log/data/practice_store.dart';
import 'package:mistake_log/domain/practice_queue.dart';
import 'package:mistake_log/features/practice/practice_screen.dart';
import 'package:mistake_log/features/practice/practice_session_screen.dart';
import 'package:mistake_log/models/mistake.dart';
import 'package:mistake_log/models/practice_item.dart';
import 'package:mistake_log/models/question.dart';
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
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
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
  late MistakeStore mistakeStore;
  late PracticeStore practiceStore;
  late AppServices services;

  var boxCounter = 0;

  setUpAll(() async {
    hiveDirectory = await Directory.systemTemp.createTemp('practice-flow-');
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
    services = AppServices(
      mistakeStore: mistakeStore,
      practiceStore: practiceStore,
      analysisStore: AiAnalysisStore(analysesBox),
      aiService: ProxyAiService(endpoint: null),
      questionGenerator: const FakeQuestionGenerator(),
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

  Future<void> seedLibrary(WidgetTester tester) async {
    await tester.runAsync(() async {
      await mistakeStore.add(
        Mistake(
          id: 'm-mcq',
          classId: 'mathematics',
          description: 'Solve 2x + 4 = 8.',
          createdAt: DateTime(2026, 12, 10),
          reviewed: false,
          topic: 'Algebra',
          questionType: MistakeQuestionType.multipleChoice,
          answerOptions: const ['2', '4', '6'],
          correctOptionIndexes: const [0],
          explanation: 'Subtract 4, then divide by 2.',
          difficulty: MistakeDifficulty.easy,
        ),
      );
      await mistakeStore.add(
        Mistake(
          id: 'm-short',
          classId: 'computerScience',
          description: 'Which structure stores call frames?',
          createdAt: DateTime(2026, 12, 11),
          reviewed: false,
          topic: 'Recursion',
          questionType: MistakeQuestionType.shortAnswer,
          acceptedAnswers: const ['stack', 'call stack'],
          explanation: 'Recursive calls use the call stack.',
        ),
      );
      await mistakeStore.add(
        Mistake(
          id: 'm-open',
          classId: 'biology',
          description: 'Explain why mitochondria matter.',
          createdAt: DateTime(2026, 12, 12),
          reviewed: false,
          topic: 'Cells',
          questionType: MistakeQuestionType.openEnded,
          modelAnswer: 'They make most of the cell’s ATP.',
          explanation: 'ATP is the cell’s energy currency.',
        ),
      );
      await mistakeStore.add(
        Mistake(
          id: 'm-num',
          classId: 'physics',
          description: 'What is g near Earth?',
          createdAt: DateTime(2026, 12, 13),
          reviewed: false,
          topic: 'Mechanics',
          questionType: MistakeQuestionType.numerical,
          numericalAnswer: 9.8,
          numericalTolerance: 0.1,
          explanation: 'Standard gravity is about 9.8 m/s².',
        ),
      );
      await practiceStore.saveQuestion(
        const Question(
          id: 'q-gen',
          classId: 'computerScience',
          conceptName: 'Recursion',
          type: QuestionType.mcq,
          prompt: 'What ends a recursive function?',
          options: ['Base case', 'Loop counter'],
          correctAnswer: 0,
          explanation: 'A base case stops the recursion.',
          difficulty: 'Easy',
        ),
      );
    });
  }

  Widget harness(Widget home) =>
      MaterialApp(theme: AppTheme.dark(), home: home);

  testWidgets('starts a due session, grades an answer, and saves history', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1000, 1900));
    await seedLibrary(tester);

    await tester.pumpWidget(
      harness(Scaffold(body: PracticeScreen(services: services))),
    );
    await tester.pumpAndSettle();

    // Queue counts include four saved mistakes and one generated question.
    expect(find.text('5 questions'), findsNWidgets(2));
    expect(find.text('0 questions'), findsOneWidget);
    expect(find.text('1 generated question saved.'), findsOneWidget);

    // Filter to Mathematics, which has one due mistake.
    await tester.tap(find.byKey(const ValueKey('practice-subject-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mathematics').last);
    await tester.pumpAndSettle();

    expect(find.text('Algebra'), findsOneWidget);
    expect(find.text('1 question'), findsNWidgets(2));
    expect(find.text('Start session (1)'), findsOneWidget);

    await _tapVisible(
      tester,
      find.byKey(const ValueKey('start-session-button')),
    );
    expect(find.text('Question 1 of 1'), findsOneWidget);
    expect(find.text('Solve 2x + 4 = 8.'), findsOneWidget);

    // Submit button is disabled until an option is selected.
    final submitFinder = find.byKey(const ValueKey('submit-answer-button'));
    expect(tester.widget<FilledButton>(submitFinder).onPressed, isNull);

    await _tapVisible(tester, find.byKey(const ValueKey('practice-option-0')));
    await _tapVisible(tester, submitFinder);
    await _pumpUntil(tester, () => find.text('Correct!').evaluate().isNotEmpty);

    expect(find.text('Correct!'), findsOneWidget);
    expect(find.text('Subtract 4, then divide by 2.'), findsOneWidget);
    expect(find.text('Expected answer'), findsWidgets);
    expect(practiceStore.attempts, hasLength(1));
    final attempt = practiceStore.attempts.single;
    expect(attempt.questionId, 'm-mcq');
    expect(attempt.userAnswer, 0);
    expect(attempt.isCorrect, isTrue);
    expect(attempt.source, 'mistake');
    expect(attempt.selfAssessed, isFalse);
    expect(attempt.sessionId, isNotNull);

    // Finish the session and check the saved summary.
    expect(find.text('Finish session'), findsOneWidget);
    await _tapVisible(
      tester,
      find.byKey(const ValueKey('practice-next-button')),
    );
    await _pumpUntil(
      tester,
      () => find.text('Session complete').evaluate().isNotEmpty,
    );

    expect(find.text('100%'), findsOneWidget);
    expect(find.text('1 of 1 answered correctly'), findsOneWidget);
    expect(find.byKey(const ValueKey('retry-incorrect-button')), findsNothing);
    final session = practiceStore.sessions.single;
    expect(session.mode, 'due');
    expect(session.subjectId, 'mathematics');
    expect(session.answeredCount, 1);
    expect(session.correctCount, 1);
    expect(session.questionIds, ['m-mcq']);

    await _tapVisible(
      tester,
      find.byKey(const ValueKey('session-done-button')),
    );
    expect(find.text('Practice'), findsOneWidget);
    expect(find.textContaining('1 of 1 correct'), findsOneWidget);

    // The generated question bank lists and removes generated questions.
    await _tapVisible(
      tester,
      find.byKey(const ValueKey('manage-question-bank-button')),
    );
    expect(find.text('What ends a recursive function?'), findsOneWidget);
    await _tapVisible(
      tester,
      find.byKey(const ValueKey('delete-question-q-gen')),
    );
    await tester.tap(find.byKey(const ValueKey('confirm-dialog-button')));
    // Wait for the confirmation snack, which appears only after the delete
    // has been written to disk.
    await _pumpUntil(
      tester,
      () => find.text('Question removed from the bank.').evaluate().isNotEmpty,
    );
    expect(practiceStore.questions, isEmpty);
    expect(find.text('What ends a recursive function?'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('self-check answers, early finish, and retry missed questions', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(900, 1400));

    const shortItem = PracticeItem(
      id: 's1',
      subjectId: 'computerScience',
      topic: 'Recursion',
      prompt: 'Which structure stores call frames?',
      type: MistakeQuestionType.shortAnswer,
      acceptedAnswers: ['stack', 'call stack'],
      explanation: 'Recursive calls use the call stack.',
    );
    const openItem = PracticeItem(
      id: 'o1',
      subjectId: 'biology',
      topic: 'Cells',
      prompt: 'Explain why mitochondria matter.',
      type: MistakeQuestionType.openEnded,
      modelAnswer: 'They make most of the cell’s ATP.',
      explanation: 'ATP is the cell’s energy currency.',
    );

    await tester.pumpWidget(
      harness(
        PracticeSessionScreen(
          services: services,
          items: const [shortItem, openItem],
          mode: PracticeMode.all,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Question 1 of 2'), findsOneWidget);
    expect(find.text('Self-check'), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('practice-answer-field')),
      'queue',
    );
    await tester.pump();
    await _tapVisible(
      tester,
      find.byKey(const ValueKey('submit-answer-button')),
    );
    await _pumpUntil(
      tester,
      () => find.text('Not quite').evaluate().isNotEmpty,
    );

    expect(find.text('Not quite'), findsOneWidget);
    expect(find.text('stack or call stack'), findsOneWidget);
    expect(find.text('Your answer: queue'), findsOneWidget);
    expect(practiceStore.attempts, hasLength(1));
    expect(practiceStore.attempts.single.isCorrect, isFalse);

    await _tapVisible(
      tester,
      find.byKey(const ValueKey('practice-next-button')),
    );
    expect(find.text('Question 2 of 2'), findsOneWidget);
    expect(find.text('Self-check'), findsOneWidget);
    expect(find.byKey(const ValueKey('submit-answer-button')), findsNothing);

    await _tapVisible(tester, find.byKey(const ValueKey('show-answer-button')));
    expect(find.text('They make most of the cell’s ATP.'), findsOneWidget);
    expect(find.text('I got it right'), findsOneWidget);
    expect(find.text('I missed it'), findsOneWidget);

    await _tapVisible(tester, find.byKey(const ValueKey('self-wrong-button')));
    await _pumpUntil(
      tester,
      () => find.text('Marked as missed').evaluate().isNotEmpty,
    );
    expect(practiceStore.attempts, hasLength(2));
    final selfAttempt = practiceStore.attempts.firstWhere(
      (attempt) => attempt.questionId == 'o1',
    );
    expect(selfAttempt.selfAssessed, isTrue);
    expect(selfAttempt.isCorrect, isFalse);

    // No duplicate attempt is saved when the same question is submitted again.
    expect(find.byKey(const ValueKey('self-wrong-button')), findsNothing);

    await _tapVisible(
      tester,
      find.byKey(const ValueKey('practice-next-button')),
    );
    await _pumpUntil(
      tester,
      () => find.text('Session complete').evaluate().isNotEmpty,
    );
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('0 of 2 answered correctly'), findsOneWidget);
    expect(find.text('Retry missed (2)'), findsOneWidget);
    expect(practiceStore.sessions.single.answeredCount, 2);
    expect(practiceStore.sessions.single.correctCount, 0);

    // Retry starts a new session with only the missed questions.
    await _tapVisible(
      tester,
      find.byKey(const ValueKey('retry-incorrect-button')),
    );
    expect(find.text('Question 1 of 2'), findsOneWidget);
    expect(find.text('Which structure stores call frames?'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('finishing early asks first and records skipped questions', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(900, 1400));

    const mcq = PracticeItem(
      id: 'q1',
      subjectId: 'mathematics',
      topic: 'Arithmetic',
      prompt: 'What is 2 + 2?',
      type: MistakeQuestionType.multipleChoice,
      options: ['4', '5'],
      correctOptionIndexes: [0],
    );
    const open = PracticeItem(
      id: 'q2',
      subjectId: 'biology',
      topic: 'Cells',
      prompt: 'Name one cell organelle.',
      type: MistakeQuestionType.openEnded,
      modelAnswer: 'Mitochondria.',
    );

    await tester.pumpWidget(
      harness(
        PracticeSessionScreen(
          services: services,
          items: const [mcq, open],
          mode: PracticeMode.all,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _tapVisible(tester, find.byKey(const ValueKey('practice-option-0')));
    await _tapVisible(
      tester,
      find.byKey(const ValueKey('submit-answer-button')),
    );
    await _pumpUntil(tester, () => find.text('Correct!').evaluate().isNotEmpty);

    expect(find.byKey(const ValueKey('finish-session-button')), findsOneWidget);
    await _tapVisible(
      tester,
      find.byKey(const ValueKey('finish-session-button')),
    );
    expect(find.text('Finish early?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm-dialog-button')));
    await _pumpUntil(
      tester,
      () => find.text('Session complete').evaluate().isNotEmpty,
    );

    expect(find.text('1 of 1 answered correctly'), findsOneWidget);
    expect(find.text('Skipped'), findsWidgets);
    expect(find.text('Skipped'), findsOneWidget);
    expect(find.byKey(const ValueKey('retry-incorrect-button')), findsNothing);
    final session = practiceStore.sessions.single;
    expect(session.answeredCount, 1);
    expect(session.correctCount, 1);
    expect(session.questionIds, ['q1', 'q2']);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
