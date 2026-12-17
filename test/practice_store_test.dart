import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mistake_log/data/practice_store.dart';
import 'package:mistake_log/models/attempt.dart';
import 'package:mistake_log/models/question.dart';

void main() {
  late Directory hiveDirectory;
  late Box<Map> questionsBox;
  late Box<Map> attemptsBox;
  late PracticeStore store;

  setUpAll(() async {
    hiveDirectory = await Directory.systemTemp.createTemp('practice-store-');
    Hive.init(hiveDirectory.path);
    questionsBox = await Hive.openBox<Map>('questions');
    attemptsBox = await Hive.openBox<Map>('attempts');
    store = PracticeStore(questionsBox, attemptsBox);
  });

  setUp(() async {
    await questionsBox.clear();
    await attemptsBox.clear();
  });

  tearDownAll(() async {
    await questionsBox.close();
    await attemptsBox.close();
    await hiveDirectory.delete(recursive: true);
  });

  test('seeds_initial_questions_if_empty', () async {
    await store.initialize();

    expect(store.questions, hasLength(4));
    expect(
      store.questions.map((question) => question.type).toSet(),
      containsAll(QuestionType.values),
    );
    expect(store.questionsForClass('physics'), hasLength(2));

    await questionsBox.delete('sample-physics-mcq');
    await store.initialize();
    expect(store.questions, hasLength(3));
  });

  test('saves_and_retrieves_attempts_persistently', () async {
    await store.initialize();
    final attemptedAt = DateTime(2026, 12, 11, 8, 0);
    final attempt = Attempt(
      id: 'attempt-1',
      questionId: 'sample-physics-mcq',
      classId: 'physics',
      conceptName: 'Newton’s laws',
      userAnswer: 2,
      isCorrect: true,
      timeSpentSeconds: 14,
      attemptedAt: attemptedAt,
    );

    await store.saveAttempt(attempt);

    final reloadedStore = PracticeStore(questionsBox, attemptsBox);
    final saved = reloadedStore.attempts.single;
    expect(saved.id, attempt.id);
    expect(saved.questionId, attempt.questionId);
    expect(saved.userAnswer, attempt.userAnswer);
    expect(saved.isCorrect, isTrue);
    expect(saved.timeSpentSeconds, 14);
    expect(saved.attemptedAt, attemptedAt);
  });

  test('rejects invalid generated questions before persistence', () async {
    await store.initialize();
    final originalCount = store.questions.length;
    const invalid = Question(
      id: 'invalid-question',
      classId: 'physics',
      conceptName: 'Invalid',
      type: QuestionType.mcq,
      prompt: 'Choose an answer.',
      options: ['A', 'B'],
      correctAnswer: 100,
      explanation: 'Invalid option index.',
    );

    await expectLater(store.saveQuestion(invalid), throwsFormatException);
    await expectLater(
      store.saveQuestions([PracticeStore.sampleQuestions.first, invalid]),
      throwsFormatException,
    );
    expect(store.questions, hasLength(originalCount));
  });

  test('persists generated questions and rejects duplicate batch IDs', () async {
    await store.initialize();
    const first = Question(
      id: 'gen-1',
      classId: 'csa',
      conceptName: 'Recursion',
      type: QuestionType.mcq,
      prompt: 'What stops infinite recursion?',
      options: ['Base case', 'Loop counter'],
      correctAnswer: 0,
      explanation: 'A base case terminates recursive calls.',
      difficulty: 'Easy',
    );
    const second = Question(
      id: 'gen-2',
      classId: 'csa',
      conceptName: 'Recursion',
      type: QuestionType.shortAnswer,
      prompt: 'Name the memory structure used for call frames.',
      correctAnswer: ['call stack', 'stack'],
      explanation: 'Recursive calls use the call stack.',
      difficulty: 'Medium',
    );

    await store.saveQuestion(first);
    await store.saveQuestions([second]);

    final reloaded = PracticeStore(questionsBox, attemptsBox);
    final csaQuestions = reloaded.questionsForClass('csa');
    expect(csaQuestions, hasLength(2));
    expect(csaQuestions.first.difficulty, 'Easy');
    expect(csaQuestions.last.difficulty, 'Medium');

    await expectLater(
      store.saveQuestions([first, first]),
      throwsFormatException,
    );
  });

  test('loads legacy questions saved without difficulty', () async {
    final legacyMap = PracticeStore.sampleQuestions.first.toMap()
      ..remove('difficulty');
    await questionsBox.put('legacy-q', legacyMap);

    final reloaded = PracticeStore(questionsBox, attemptsBox);
    final loaded = reloaded.questions.single;
    expect(loaded.id, 'sample-physics-mcq');
    expect(loaded.difficulty, isNull);
  });
}
