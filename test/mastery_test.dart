import 'package:flutter_test/flutter_test.dart';
import 'package:mistake_log/domain/mastery.dart';
import 'package:mistake_log/models/attempt.dart';

Attempt _attempt(
  String id, {
  required bool correct,
  required DateTime at,
  String questionId = 'q1',
}) => Attempt(
  id: id,
  questionId: questionId,
  classId: 'mathematics',
  conceptName: 'Algebra',
  userAnswer: correct ? 'A' : 'B',
  isCorrect: correct,
  timeSpentSeconds: 12,
  attemptedAt: at,
  source: 'mistake',
);

void main() {
  const calculator = MasteryCalculator();
  final start = DateTime(2026, 12, 1, 9);

  test('fresh question has no history and is due now', () {
    final snapshot = calculator.snapshot(const [], now: start);

    expect(snapshot.status, MasteryStatus.fresh);
    expect(snapshot.attempts, 0);
    expect(snapshot.accuracy, 0);
    expect(snapshot.intervalDays, 0);
    expect(snapshot.dueAt, isNull);
    expect(snapshot.priority, 45);
    expect(snapshot.isDueAt(start), isTrue);
  });

  test('correct answers build streak, interval, and mastery status', () {
    final attempts = <Attempt>[];
    var day = start;
    for (var i = 0; i < 4; i++) {
      attempts.add(_attempt('a$i', correct: true, at: day));
      day = day.add(const Duration(days: 1));
    }

    final first = calculator.snapshot(attempts.take(1), now: start);
    expect(first.status, MasteryStatus.learning);
    expect(first.intervalDays, 1);
    expect(first.dueAt, start.add(const Duration(days: 1)));

    final second = calculator.snapshot(attempts.take(2), now: start);
    expect(second.status, MasteryStatus.reviewing);
    expect(second.intervalDays, 3);

    final third = calculator.snapshot(attempts.take(3), now: start);
    expect(third.status, MasteryStatus.reviewing);
    expect(third.intervalDays, 7);

    final fourth = calculator.snapshot(attempts, now: start);
    expect(fourth.status, MasteryStatus.mastered);
    expect(fourth.currentStreak, 4);
    expect(fourth.correct, 4);
    expect(fourth.accuracy, 1);
    expect(fourth.intervalDays, 14);
    expect(
      fourth.dueAt,
      attempts.last.attemptedAt.add(const Duration(days: 14)),
    );
    expect(fourth.isDueAt(attempts.last.attemptedAt), isFalse);
    expect(
      fourth.isDueAt(attempts.last.attemptedAt.add(const Duration(days: 14))),
      isTrue,
    );
  });

  test('a wrong answer resets the streak, eases off, and schedules sooner', () {
    final attempts = <Attempt>[
      for (var i = 0; i < 4; i++)
        _attempt('c$i', correct: true, at: start.add(Duration(days: i))),
    ];
    final mastered = calculator.snapshot(attempts, now: start);
    expect(mastered.status, MasteryStatus.mastered);

    final wrongAt = start.add(const Duration(days: 6));
    attempts.add(_attempt('w1', correct: false, at: wrongAt));
    final afterWrong = calculator.snapshot(
      attempts,
      now: wrongAt.add(const Duration(hours: 1)),
    );

    expect(afterWrong.status, MasteryStatus.learning);
    expect(afterWrong.currentStreak, 0);
    expect(afterWrong.bestStreak, 4);
    expect(afterWrong.lapses, 1);
    expect(afterWrong.incorrect, 1);
    expect(afterWrong.intervalDays, 1);
    expect(afterWrong.easeFactor, lessThan(mastered.easeFactor));
    expect(afterWrong.lastAttemptWasCorrect, isFalse);
    expect(afterWrong.dueAt, wrongAt.add(const Duration(days: 1)));
    expect(
      afterWrong.isDueAt(wrongAt.add(const Duration(hours: 23))),
      isFalse,
    );
    expect(afterWrong.isDueAt(wrongAt.add(const Duration(days: 1))), isTrue);
  });

  test('mastery requires four correct answers in a row', () {
    final attempts = <Attempt>[
      _attempt('a0', correct: true, at: start),
      _attempt('a1', correct: true, at: start.add(const Duration(days: 1))),
      _attempt('a2', correct: true, at: start.add(const Duration(days: 2))),
      _attempt('a3', correct: false, at: start.add(const Duration(days: 3))),
      _attempt('a4', correct: true, at: start.add(const Duration(days: 4))),
      _attempt('a5', correct: true, at: start.add(const Duration(days: 5))),
      _attempt('a6', correct: true, at: start.add(const Duration(days: 6))),
    ];
    final snapshot = calculator.snapshot(attempts, now: start);
    expect(snapshot.currentStreak, 3);
    expect(snapshot.correct, 6);
    expect(snapshot.status, MasteryStatus.reviewing);
    expect(snapshot.status, isNot(MasteryStatus.mastered));
  });

  test('intervals follow the configured steps and are capped', () {
    final attempts = <Attempt>[];
    for (var i = 0; i < 8; i++) {
      attempts.add(
        _attempt('s$i', correct: true, at: start.add(Duration(days: i * 2))),
      );
    }
    MasterySnapshot at(int count) =>
        calculator.snapshot(attempts.take(count), now: start);

    expect(
      [for (var i = 1; i <= 6; i++) at(i).intervalDays],
      [1, 3, 7, 14, 30, 60],
    );
    expect(at(7).intervalDays, 150);
    expect(at(8).intervalDays, 365);
  });

  test('priority rises when a review is overdue', () {
    final attempts = [
      _attempt('a1', correct: true, at: start),
      _attempt('a2', correct: true, at: start.add(const Duration(days: 1))),
      _attempt('a3', correct: true, at: start.add(const Duration(days: 4))),
    ];
    final last = attempts.last.attemptedAt;
    final early = calculator.snapshot(
      attempts,
      now: last.add(const Duration(hours: 1)),
    );
    final overdue = calculator.snapshot(
      attempts,
      now: last.add(const Duration(days: 20)),
    );

    expect(overdue.dueAt, early.dueAt);
    expect(overdue.priority, greaterThan(early.priority));
  });

  test('snapshotsByQuestion groups attempts by question id', () {
    final attempts = [
      _attempt('a1', correct: true, at: start, questionId: 'q1'),
      _attempt('b1', correct: false, at: start, questionId: 'q2'),
      _attempt(
        'a2',
        correct: true,
        at: start.add(const Duration(days: 1)),
        questionId: 'q1',
      ),
    ];
    final snapshots = calculator.snapshotsByQuestion(attempts, now: start);

    expect(snapshots.keys, unorderedEquals(['q1', 'q2']));
    expect(snapshots['q1']!.attempts, 2);
    expect(snapshots['q1']!.currentStreak, 2);
    expect(snapshots['q2']!.incorrect, 1);
    expect(snapshots['q2']!.lastAttemptWasCorrect, isFalse);
  });
}
