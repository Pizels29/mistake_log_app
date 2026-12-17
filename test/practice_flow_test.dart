import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mistake_log/data/practice_store.dart';
import 'package:mistake_log/features/practice/practice_screen.dart';
import 'package:mistake_log/models/mistake_class.dart';
import 'package:mistake_log/services/question_generation_service.dart';

void main() {
  late Directory hiveDirectory;
  late Box<Map> questionsBox;
  late Box<Map> attemptsBox;
  late PracticeStore store;

  setUpAll(() async {
    hiveDirectory = await Directory.systemTemp.createTemp('practice-flow-');
    Hive.init(hiveDirectory.path);
    questionsBox = await Hive.openBox<Map>('questions');
    attemptsBox = await Hive.openBox<Map>('attempts');
    store = PracticeStore(questionsBox, attemptsBox);
  });

  setUp(() async {
    await questionsBox.clear();
    await attemptsBox.clear();
    await store.initialize();
  });

  tearDownAll(() async {
    await questionsBox.close();
    await attemptsBox.close();
    await hiveDirectory.delete(recursive: true);
  });

  testWidgets(
    'complete mock workflow: generate, preview, discard, individual save, bulk save, and practice',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(900, 1200));

      const classes = [
        MistakeClass(id: 'csa', name: 'Computer Science A'),
        MistakeClass(id: 'physics', name: 'Physics'),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: PracticeScreen(
            classes: classes,
            store: store,
            questionGenerator: const FakeQuestionGenerator(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Computer Science A (initially has 0 questions).
      await tester.tap(find.text('Physics'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Computer Science A').last);
      await tester.pumpAndSettle();
      expect(
        find.text('No practice questions for Computer Science A'),
        findsOneWidget,
      );

      // Navigate to QuestionGenerationScreen (should pre-select Computer Science A).
      await tester.tap(find.text('Generate'));
      await tester.pumpAndSettle();
      expect(find.text('Computer Science A'), findsOneWidget);

      // Generate 3 MCQ questions about Recursion.
      await tester.enterText(find.byType(TextFormField), 'Recursion');
      await tester.tap(find.byKey(const ValueKey('generate-questions-button')));
      await tester.pumpAndSettle();

      expect(find.text('3 questions to review'), findsOneWidget);
      expect(find.text('Practice question 1 about Recursion.'), findsOneWidget);

      // Discard question 1.
      await tester.ensureVisible(find.text('Discard').first);
      await tester.tap(find.text('Discard').first);
      await tester.pumpAndSettle();
      expect(find.text('2 questions to review'), findsOneWidget);
      expect(find.text('Practice question 1 about Recursion.'), findsNothing);

      // Save question 2 individually.
      await tester.ensureVisible(find.text('Save question').first);
      await tester.tap(find.text('Save question').first);
      await _flushHive(
        tester,
        questionsBox,
        find.text('Question saved to your practice bank.'),
      );
      expect(find.text('1 question to review'), findsOneWidget);

      // Bulk-save the remaining 1 question.
      await tester.ensureVisible(find.text('Save all 1 question'));
      await tester.tap(find.text('Save all 1 question'));
      await _flushHive(
        tester,
        questionsBox,
        find.text('Saved 1 question to your practice bank.'),
      );
      expect(find.text('No questions left to review'), findsOneWidget);

      // Also generate & bulk-save an open-ended (shortAnswer) question.
      await tester.tap(find.text('Multiple choice'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open-ended').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('3'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1').last);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('generate-questions-button')));
      await tester.pumpAndSettle();
      expect(find.text('1 question to review'), findsOneWidget);

      await tester.ensureVisible(find.text('Save all 1 question'));
      await tester.tap(find.text('Save all 1 question'));
      await _flushHive(
        tester,
        questionsBox,
        find.text('Saved 1 question to your practice bank.'),
      );

      // Also generate & bulk-save a select-all-that-apply question.
      await tester.tap(find.text('Open-ended'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select all that apply').last);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('generate-questions-button')));
      await tester.pumpAndSettle();
      expect(find.text('1 question to review'), findsOneWidget);

      await tester.ensureVisible(find.text('Save all 1 question'));
      await tester.tap(find.text('Save all 1 question'));
      await _flushHive(
        tester,
        questionsBox,
        find.text('Saved 1 question to your practice bank.'),
      );

      // Verify 4 questions saved for Computer Science A.
      expect(store.questionsForClass('csa'), hasLength(4));

      // Navigate back to PracticeScreen and practice the saved questions.
      await tester.tap(find.byTooltip('Back to practice'));
      await tester.pumpAndSettle();

      expect(find.text('Recursion · 1 of 4'), findsOneWidget);
      expect(find.text('Practice question 2 about Recursion.'), findsOneWidget);

      // Answer MCQ correctly ('Correct answer' is option 0).
      await tester.tap(find.text('Correct answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submit answer'));
      await _flushHive(tester, attemptsBox, find.text('Correct!'));

      expect(find.text('Correct!'), findsOneWidget);
      expect(
        find.text('This sample explanation is provided by the mock generator.'),
        findsOneWidget,
      );

      // Advance to question 2 (MCQ) and answer incorrectly.
      await tester.tap(find.text('Next question'));
      await tester.pumpAndSettle();
      expect(find.text('Recursion · 2 of 4'), findsOneWidget);

      await tester.tap(find.text('Distractor A'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submit answer'));
      await _flushHive(tester, attemptsBox, find.text('Not quite'));
      expect(find.text('Not quite'), findsOneWidget);

      // Advance to question 3 (shortAnswer) and answer with normalized match.
      await tester.tap(find.text('Next question'));
      await tester.pumpAndSettle();
      expect(find.text('Recursion · 3 of 4'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '  SAMPLE answer ');
      await tester.tap(find.text('Submit answer'));
      await _flushHive(tester, attemptsBox, find.text('Correct!'));
      expect(find.text('Correct!'), findsOneWidget);

      // Advance to question 4 (multipleSelect) and select both correct options.
      await tester.tap(find.text('Next question'));
      await tester.pumpAndSettle();
      expect(find.text('Recursion · 4 of 4'), findsOneWidget);

      await tester.tap(find.text('Correct answer A'));
      await tester.tap(find.text('Correct answer B'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submit answer'));
      await _flushHive(tester, attemptsBox, find.text('Correct!'));
      expect(find.text('Correct!'), findsOneWidget);

      // Verify all 4 attempts were persisted.
      expect(store.attempts, hasLength(4));
      expect(store.attempts.where((attempt) => attempt.isCorrect), hasLength(3));

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

Future<void> _flushHive(
  WidgetTester tester,
  Box<Map> box,
  Finder expectedAfterSave,
) async {
  for (var i = 0; i < 40 && expectedAfterSave.evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pumpAndSettle();
  }
  await tester.runAsync(() => box.flush());
}
