import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mistake_log/data/practice_store.dart';
import 'package:mistake_log/models/attempt.dart';
import 'package:mistake_log/models/practice_session.dart';
import 'package:mistake_log/models/question.dart';

void main() {
  late Directory hiveDirectory;
  late Box<Map> questionsBox;
  late Box<Map> attemptsBox;
  late Box<Map> sessionsBox;
  late PracticeStore store;

  setUpAll(() async {
    hiveDirectory = await Directory.systemTemp.createTemp('practice-store-');
    Hive.init(hiveDirectory.path);
    questionsBox = await Hive.openBox<Map>('questions');
    attemptsBox = await Hive.openBox<Map>('attempts');
    sessionsBox = await Hive.openBox<Map>('sessions');
    store = PracticeStore(questionsBox, attemptsBox, sessionsBox: sessionsBox);
  });

  setUp(() async {
    await questionsBox.clear();
    await attemptsBox.clear();
    await sessionsBox.clear();
  });

  tearDownAll(() async {
    await questionsBox.close();
    await attemptsBox.close();
    await sessionsBox.close();
    await hiveDirectory.delete(recursive: true);
  });

  const validQuestion = Question(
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

  test('does not seed sample questions into a real library', () async {
    await store.initialize();

    expect(store.questions, isEmpty);
    expect(store.questionsForClass('physics'), isEmpty);

    await store.saveQuestion(validQuestion);
    await store.initialize();
    expect(store.questions, hasLength(1));
  });

  test('removes the legacy sample questions on upgrade', () async {
    await questionsBox.put('sample-physics-mcq', {'id': 'sample-physics-mcq'});
    await questionsBox.put('sample-english-short-answer', {
      'id': 'sample-english-short-answer',
    });
    await store.saveQuestion(validQuestion);

    await store.initialize();

    expect(store.questions.map((question) => question.id), ['gen-1']);
  });

  test('saves and retrieves attempts persistently', () async {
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
      sessionId: 'session-1',
      source: 'mistake',
      selfAssessed: true,
    );

    await store.saveAttempt(attempt);

    final reloadedStore = PracticeStore(
      questionsBox,
      attemptsBox,
      sessionsBox: sessionsBox,
    );
    final saved = reloadedStore.attempts.single;
    expect(saved.id, attempt.id);
    expect(saved.questionId, attempt.questionId);
    expect(saved.userAnswer, attempt.userAnswer);
    expect(saved.isCorrect, isTrue);
    expect(saved.timeSpentSeconds, 14);
    expect(saved.attemptedAt, attemptedAt);
    expect(saved.sessionId, 'session-1');
    expect(saved.source, 'mistake');
    expect(saved.selfAssessed, isTrue);
  });

  test('rejects invalid generated questions before persistence', () async {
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
      store.saveQuestions([validQuestion, invalid]),
      throwsFormatException,
    );
    expect(store.questions, isEmpty);
  });

  test(
    'persists generated questions and rejects duplicate batch IDs',
    () async {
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

      await store.saveQuestion(validQuestion);
      await store.saveQuestions([second]);

      final reloaded = PracticeStore(questionsBox, attemptsBox);
      final csaQuestions = reloaded.questionsForClass('csa');
      expect(csaQuestions, hasLength(2));
      expect(csaQuestions.first.difficulty, 'Easy');
      expect(csaQuestions.last.difficulty, 'Medium');

      await expectLater(
        store.saveQuestions([validQuestion, validQuestion]),
        throwsFormatException,
      );
    },
  );

  test('deletes questions and saves practice sessions', () async {
    await store.saveQuestion(validQuestion);
    await store.deleteQuestion(validQuestion.id);
    expect(store.questions, isEmpty);

    final session = PracticeSession(
      id: 'session-1',
      startedAt: DateTime(2026, 12, 17, 9),
      completedAt: DateTime(2026, 12, 17, 9, 5),
      mode: 'due',
      subjectId: 'csa',
      questionIds: const ['q1', 'q2'],
      answeredCount: 2,
      correctCount: 1,
    );
    await store.saveSession(session);

    final reloaded = PracticeStore(
      questionsBox,
      attemptsBox,
      sessionsBox: sessionsBox,
    );
    final saved = reloaded.sessions.single;
    expect(saved.id, 'session-1');
    expect(saved.mode, 'due');
    expect(saved.subjectId, 'csa');
    expect(saved.questionIds, ['q1', 'q2']);
    expect(saved.answeredCount, 2);
    expect(saved.correctCount, 1);
  });

  test('loads legacy questions saved without difficulty', () async {
    final legacyMap = <String, Object?>{
      'id': 'legacy-q',
      'classId': 'physics',
      'conceptName': 'Kinematics',
      'type': 'mcq',
      'prompt': 'A legacy question.',
      'options': ['A', 'B'],
      'correctAnswer': 0,
      'explanation': 'Because A.',
    };
    await questionsBox.put('legacy-q', legacyMap);

    final reloaded = PracticeStore(questionsBox, attemptsBox);
    final loaded = reloaded.questions.single;
    expect(loaded.id, 'legacy-q');
    expect(loaded.difficulty, isNull);
  });
}
