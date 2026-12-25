import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mistake_log/data/practice_store.dart';
import 'package:mistake_log/features/practice/question_generation_screen.dart';
import 'package:mistake_log/models/mistake_class.dart';
import 'package:mistake_log/models/question.dart';
import 'package:mistake_log/services/grading_service.dart';
import 'package:mistake_log/services/question_generation_service.dart';

void main() {
  late Directory hiveDirectory;
  late Box<Map> questionsBox;
  late Box<Map> attemptsBox;
  late PracticeStore store;

  setUpAll(() async {
    hiveDirectory = await Directory.systemTemp.createTemp(
      'question-generation-ui-',
    );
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

  testWidgets('generates, previews, and saves an individual question', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(900, 1200));
    await tester.pumpWidget(
      MaterialApp(
        home: QuestionGenerationScreen(
          classes: const [MistakeClass(id: 'physics', name: 'Physics')],
          store: store,
          generator: const FakeQuestionGenerator(),
        ),
      ),
    );
    await tester.enterText(find.byType(TextFormField), 'Kinematics');
    await tester.tap(find.byKey(const ValueKey('generate-questions-button')));
    await tester.pumpAndSettle();
    expect(find.text('3 questions to review'), findsOneWidget);
    expect(find.text('Practice question 1 about Kinematics.'), findsOneWidget);
    await tester.ensureVisible(find.text('Save question').first);
    await tester.tap(find.text('Save question').first);
    await _flushHiveWrite(
      tester,
      questionsBox,
      find.text('Question saved to your practice bank.'),
    );
    expect(find.text('Question saved to your practice bank.'), findsOneWidget);
    expect(find.text('2 questions to review'), findsOneWidget);
    expect(
      store.questions.where((question) => question.difficulty != null),
      hasLength(1),
    );
    final saved = store.questions.singleWhere(
      (question) => question.difficulty != null,
    );
    final result = const GradingService().grade(saved, saved.correctAnswer);
    expect(result.isCorrect, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('saves an entire generated set', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(900, 1200));
    await tester.pumpWidget(
      MaterialApp(
        home: QuestionGenerationScreen(
          classes: const [MistakeClass(id: 'physics', name: 'Physics')],
          store: store,
          generator: const FakeQuestionGenerator(),
        ),
      ),
    );
    await tester.enterText(find.byType(TextFormField), 'Kinematics');
    await tester.tap(find.byKey(const ValueKey('generate-questions-button')));
    await tester.pumpAndSettle();

    for (
      var attempt = 0;
      attempt < 6 && find.text('Save all 3 questions').evaluate().isEmpty;
      attempt++
    ) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -600));
      await tester.pumpAndSettle();
    }
    expect(find.text('Save all 3 questions'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save all 3 questions'));
    await _flushHiveWrite(
      tester,
      questionsBox,
      find.text('Saved 3 questions to your practice bank.'),
    );

    expect(
      find.text('Saved 3 questions to your practice bank.'),
      findsOneWidget,
    );
    expect(find.text('No questions left to review'), findsOneWidget);
    expect(
      store.questions.where((question) => question.difficulty != null),
      hasLength(3),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('discards an unsaved generated set', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(900, 1200));
    await tester.pumpWidget(
      MaterialApp(
        home: QuestionGenerationScreen(
          classes: const [MistakeClass(id: 'physics', name: 'Physics')],
          store: store,
          generator: const FakeQuestionGenerator(),
        ),
      ),
    );
    await tester.enterText(find.byType(TextFormField), 'Kinematics');
    await tester.tap(find.byKey(const ValueKey('generate-questions-button')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Discard all'));
    await tester.pumpAndSettle();
    expect(find.text('Generated questions discarded.'), findsOneWidget);
    expect(
      store.questions.where((question) => question.difficulty != null),
      isEmpty,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('shows an error and retries failed generation', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final generator = _FailingGenerator();
    await tester.binding.setSurfaceSize(const Size(900, 1200));
    await tester.pumpWidget(
      MaterialApp(
        home: QuestionGenerationScreen(
          classes: const [MistakeClass(id: 'physics', name: 'Physics')],
          store: store,
          generator: generator,
        ),
      ),
    );
    await tester.enterText(find.byType(TextFormField), 'Kinematics');
    await tester.tap(find.byKey(const ValueKey('generate-questions-button')));
    await tester.pumpAndSettle();

    expect(find.text('Mock proxy failure'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(generator.calls, 2);
    expect(find.text('Mock proxy failure'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'discards an individual question and guards against overwriting unsaved set',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      await tester.pumpWidget(
        MaterialApp(
          home: QuestionGenerationScreen(
            classes: const [MistakeClass(id: 'physics', name: 'Physics')],
            store: store,
            generator: const FakeQuestionGenerator(),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('generate-questions-button')));
      await tester.pumpAndSettle();
      expect(find.text('Enter a topic.'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField), 'Kinematics');
      await tester.tap(find.byKey(const ValueKey('generate-questions-button')));
      await tester.pumpAndSettle();

      expect(find.text('3 questions to review'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('generate-questions-button')));
      await tester.pumpAndSettle();
      expect(
        find.text('Save or discard this set before generating another.'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsNothing);

      await tester.ensureVisible(find.text('Discard').first);
      await tester.tap(find.text('Discard').first);
      await tester.pumpAndSettle();

      expect(find.text('Question discarded.'), findsOneWidget);
      expect(find.text('2 questions to review'), findsOneWidget);
      expect(find.text('Practice question 1 about Kinematics.'), findsNothing);
      expect(
        find.text('Practice question 2 about Kinematics.'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('recovers from non-Exception Errors without getting stuck', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(900, 1200));
    await tester.pumpWidget(
      MaterialApp(
        home: QuestionGenerationScreen(
          classes: const [MistakeClass(id: 'physics', name: 'Physics')],
          store: store,
          generator: _ErrorThrowingGenerator(),
        ),
      ),
    );
    await tester.enterText(find.byType(TextFormField), 'Kinematics');
    await tester.tap(find.byKey(const ValueKey('generate-questions-button')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Unexpected generator failure'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.byKey(const ValueKey('generate-questions-button')),
    );
    expect(button.onPressed, isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

Future<void> _flushHiveWrite(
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

class _FailingGenerator implements QuestionGenerator {
  int calls = 0;

  @override
  Future<List<Question>> generate(QuestionGenerationRequest request) async {
    calls++;
    throw const QuestionGenerationException('Mock proxy failure');
  }
}

class _ErrorThrowingGenerator implements QuestionGenerator {
  @override
  Future<List<Question>> generate(QuestionGenerationRequest request) async {
    throw StateError('Unexpected generator failure');
  }
}
