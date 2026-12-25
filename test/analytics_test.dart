import 'package:flutter_test/flutter_test.dart';
import 'package:mistake_log/domain/analytics.dart';
import 'package:mistake_log/models/attempt.dart';
import 'package:mistake_log/models/mistake.dart';
import 'package:mistake_log/models/mistake_class.dart';

Attempt _attempt({
  required String id,
  required String questionId,
  required bool correct,
  required DateTime at,
  String classId = 'mathematics',
  String topic = 'Algebra',
}) => Attempt(
  id: id,
  questionId: questionId,
  classId: classId,
  conceptName: topic,
  userAnswer: 'A',
  isCorrect: correct,
  timeSpentSeconds: 20,
  attemptedAt: at,
);

Mistake _mistake({
  required String id,
  String classId = 'mathematics',
  String topic = 'Algebra',
  String description = 'Solve for x.',
}) => Mistake(
  id: id,
  classId: classId,
  description: description,
  createdAt: DateTime(2026, 12, 1),
  reviewed: false,
  topic: topic,
);

void main() {
  const subjects = [
    MistakeClass(id: 'mathematics', name: 'Mathematics'),
    MistakeClass(id: 'physics', name: 'Physics'),
    MistakeClass(id: 'biology', name: 'Biology'),
  ];
  final day = DateTime(2026, 12, 17, 10);

  test('daily goal is 10 attempts', () {
    expect(DashboardAnalytics.dailyGoal, 10);
  });

  test('attemptsOnDay keeps only attempts from the same calendar day', () {
    final attempts = [
      _attempt(
        id: 'a1',
        questionId: 'q1',
        correct: true,
        at: DateTime(2026, 12, 17, 8),
      ),
      _attempt(
        id: 'a2',
        questionId: 'q2',
        correct: false,
        at: DateTime(2026, 12, 17, 23, 59),
      ),
      _attempt(
        id: 'a3',
        questionId: 'q3',
        correct: true,
        at: DateTime(2026, 12, 16, 23, 59),
      ),
      _attempt(
        id: 'a4',
        questionId: 'q4',
        correct: true,
        at: DateTime(2026, 12, 18, 0, 1),
      ),
    ];

    expect(DashboardAnalytics.attemptsOnDay(attempts, day), hasLength(2));
  });

  test(
    'subject performance counts mistakes and attempts and ranks by accuracy',
    () {
      final mistakes = [
        _mistake(id: 'm1', classId: 'mathematics', topic: 'Algebra'),
        _mistake(id: 'm2', classId: 'mathematics', topic: 'Geometry'),
        _mistake(id: 'm3', classId: 'physics', topic: 'Mechanics'),
      ];
      final attempts = [
        _attempt(
          id: 'a1',
          questionId: 'm1',
          correct: true,
          at: day,
          classId: 'mathematics',
          topic: 'Algebra',
        ),
        _attempt(
          id: 'a2',
          questionId: 'm2',
          correct: false,
          at: day,
          classId: 'mathematics',
          topic: 'Geometry',
        ),
        _attempt(
          id: 'a3',
          questionId: 'm3',
          correct: true,
          at: day,
          classId: 'physics',
          topic: 'Mechanics',
        ),
        _attempt(
          id: 'a4',
          questionId: 'm3',
          correct: true,
          at: day,
          classId: 'physics',
          topic: 'Mechanics',
        ),
      ];

      final rows = DashboardAnalytics.subjectPerformance(
        subjects: subjects,
        mistakes: mistakes,
        attempts: attempts,
      );

      expect(rows.map((row) => row.subjectId), ['mathematics', 'physics']);
      final math = rows.first;
      expect(math.subjectName, 'Mathematics');
      expect(math.mistakes, 2);
      expect(math.attempts, 2);
      expect(math.correct, 1);
      expect(math.accuracy, 0.5);
      final physics = rows.last;
      expect(physics.accuracy, 1);
      expect(physics.mistakes, 1);
    },
  );

  test(
    'subject performance includes unknown classes and skips empty subjects',
    () {
      final rows = DashboardAnalytics.subjectPerformance(
        subjects: subjects,
        mistakes: [_mistake(id: 'm1', classId: 'history', topic: 'Rome')],
        attempts: [
          _attempt(
            id: 'a1',
            questionId: 'm1',
            correct: false,
            at: day,
            classId: 'history',
            topic: 'Rome',
          ),
        ],
      );

      expect(rows, hasLength(1));
      expect(rows.single.subjectId, 'history');
      expect(rows.single.attempts, 1);
      expect(rows.single.accuracy, 0);
    },
  );

  test('topic performance merges topics that differ only by case', () {
    final rows = DashboardAnalytics.topicPerformance(
      mistakes: [
        _mistake(id: 'm1', topic: 'Algebra'),
        _mistake(id: 'm2', topic: 'algebra'),
      ],
      attempts: [
        _attempt(
          id: 'a1',
          questionId: 'm1',
          correct: true,
          at: day,
          topic: 'ALGEBRA',
        ),
        _attempt(
          id: 'a2',
          questionId: 'm2',
          correct: false,
          at: day,
          topic: 'Algebra',
        ),
      ],
    );

    expect(rows, hasLength(1));
    expect(rows.single.mistakes, 2);
    expect(rows.single.attempts, 2);
    expect(rows.single.correct, 1);
    expect(rows.single.accuracy, 0.5);
  });

  test('weakest topics rank errors first and can hide untried mistakes', () {
    final mistakes = [
      _mistake(id: 'm1', topic: 'Algebra'),
      _mistake(id: 'm2', topic: 'Geometry'),
      _mistake(id: 'm3', topic: 'Statistics'),
    ];
    final attempts = [
      _attempt(
        id: 'a1',
        questionId: 'm1',
        correct: false,
        at: day,
        topic: 'Algebra',
      ),
      _attempt(
        id: 'a2',
        questionId: 'm1',
        correct: false,
        at: day,
        topic: 'Algebra',
      ),
      _attempt(
        id: 'a3',
        questionId: 'm2',
        correct: true,
        at: day,
        topic: 'Geometry',
      ),
    ];

    final weakest = DashboardAnalytics.weakestTopics(
      mistakes: mistakes,
      attempts: attempts,
      limit: 2,
    );
    expect(weakest.first.topic, 'Algebra');
    expect(weakest.first.incorrect, 2);
    expect(weakest, hasLength(2));
    expect(weakest.map((row) => row.topic), contains('Statistics'));

    final triedOnly = DashboardAnalytics.weakestTopics(
      mistakes: mistakes,
      attempts: attempts,
      includeUntried: false,
    );
    expect(triedOnly.map((row) => row.topic), ['Algebra']);
  });

  test('weaknessContext summarizes history for AI detection', () {
    final mistakes = [
      for (var i = 0; i < 4; i++)
        _mistake(
          id: 'm$i',
          description: 'Question $i',
          topic: i.isEven ? 'Algebra' : 'Geometry',
        ),
    ];
    final attempts = [
      _attempt(
        id: 'a1',
        questionId: 'm0',
        correct: false,
        at: day,
        topic: 'Algebra',
      ),
    ];

    final context = DashboardAnalytics.weaknessContext(
      subjects: subjects,
      mistakes: mistakes,
      attempts: attempts,
      now: day,
      maxMistakes: 2,
    );

    expect(context['totalMistakes'], 4);
    expect(context['totalAttempts'], 1);
    expect(context['correctAttempts'], 0);
    expect(context['attemptsToday'], 1);
    expect(context['generatedAt'], day.toIso8601String());
    final rows = context['mistakes'] as List;
    expect(rows, hasLength(2));
    expect((rows.first as Map)['subject'], 'Mathematics');
    final topics = context['weakestTopics'] as List;
    expect((topics.first as Map)['topic'], 'Algebra');
  });
}
