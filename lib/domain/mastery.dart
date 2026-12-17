import 'dart:math' as math;

import '../models/attempt.dart';

enum MasteryStatus {
  fresh,
  learning,
  reviewing,
  mastered;

  String get label => switch (this) {
    fresh => 'New',
    learning => 'Learning',
    reviewing => 'Reviewing',
    mastered => 'Mastered',
  };
}

class MasteryConfig {
  const MasteryConfig({
    this.reviewingStreak = 2,
    this.masteredStreak = 4,
    this.masteredMinCorrect = 4,
    this.initialEase = 2.5,
    this.minimumEase = 1.3,
    this.wrongEasePenalty = 0.2,
    this.maximumIntervalDays = 365,
    this.correctStepsDays = const [1, 3, 7, 14, 30, 60],
  });

  final int reviewingStreak;
  final int masteredStreak;
  final int masteredMinCorrect;
  final double initialEase;
  final double minimumEase;
  final double wrongEasePenalty;
  final int maximumIntervalDays;
  final List<int> correctStepsDays;
}

/// A deterministic summary of all attempts for one question.
///
/// It is calculated from attempt history instead of being stored separately,
/// so mastery can never drift away from the real review history.
class MasterySnapshot {
  const MasterySnapshot({
    required this.status,
    required this.attempts,
    required this.correct,
    required this.incorrect,
    required this.currentStreak,
    required this.bestStreak,
    required this.lapses,
    required this.intervalDays,
    required this.easeFactor,
    required this.priority,
    required this.attemptedAt,
    required this.lastAttemptedAt,
    required this.lastCorrectAt,
    required this.dueAt,
    required this.lastAttemptWasCorrect,
  });

  final MasteryStatus status;
  final int attempts;
  final int correct;
  final int incorrect;
  final int currentStreak;
  final int bestStreak;
  final int lapses;
  final int intervalDays;
  final double easeFactor;

  /// Higher means practice sooner. Derived from due date, lapses, streaks, and
  /// mastery status at the time the snapshot was calculated.
  final double priority;
  final DateTime attemptedAt;
  final DateTime? lastAttemptedAt;
  final DateTime? lastCorrectAt;
  final DateTime? dueAt;
  final bool lastAttemptWasCorrect;

  double get accuracy => attempts == 0 ? 0 : correct / attempts;

  bool isDueAt(DateTime now) =>
      attempts == 0 || dueAt == null || !dueAt!.isAfter(now);

  bool get isDueNow => isDueAt(attemptedAt);
}

class MasteryCalculator {
  const MasteryCalculator({this.config = const MasteryConfig()});

  final MasteryConfig config;

  MasterySnapshot snapshot(
    Iterable<Attempt> attempts, {
    DateTime? now,
  }) {
    final currentTime = now ?? DateTime.now();
    final sorted = attempts.toList()
      ..sort((a, b) => a.attemptedAt.compareTo(b.attemptedAt));

    if (sorted.isEmpty) {
      return MasterySnapshot(
        status: MasteryStatus.fresh,
        attempts: 0,
        correct: 0,
        incorrect: 0,
        currentStreak: 0,
        bestStreak: 0,
        lapses: 0,
        intervalDays: 0,
        easeFactor: config.initialEase,
        priority: 45,
        attemptedAt: currentTime,
        lastAttemptedAt: null,
        lastCorrectAt: null,
        dueAt: null,
        lastAttemptWasCorrect: false,
      );
    }

    var correct = 0;
    var incorrect = 0;
    var streak = 0;
    var bestStreak = 0;
    var lapses = 0;
    var intervalDays = 0;
    var ease = config.initialEase;
    DateTime? lastCorrectAt;
    DateTime? dueAt;
    var lastAttemptWasCorrect = false;
    late DateTime lastAttemptedAt;

    for (final attempt in sorted) {
      lastAttemptedAt = attempt.attemptedAt;
      if (attempt.isCorrect) {
        correct++;
        streak++;
        bestStreak = math.max(bestStreak, streak);
        lastCorrectAt = attempt.attemptedAt;
        if (streak <= config.correctStepsDays.length) {
          intervalDays = config.correctStepsDays[streak - 1];
        } else {
          intervalDays = math.max(
            intervalDays + 1,
            (intervalDays * ease).round(),
          );
        }
        intervalDays = math.min(intervalDays, config.maximumIntervalDays);
        dueAt = attempt.attemptedAt.add(Duration(days: intervalDays));
        lastAttemptWasCorrect = true;
      } else {
        incorrect++;
        if (streak > 0) lapses++;
        streak = 0;
        intervalDays = 1;
        ease = math.max(config.minimumEase, ease - config.wrongEasePenalty);
        dueAt = attempt.attemptedAt.add(const Duration(days: 1));
        lastAttemptWasCorrect = false;
      }
    }

    final status = _statusFor(
      currentStreak: streak,
      correct: correct,
    );
    final priority = _priorityFor(
      status: status,
      dueAt: dueAt,
      lapses: lapses,
      lastAttemptWasCorrect: lastAttemptWasCorrect,
      now: currentTime,
    );

    return MasterySnapshot(
      status: status,
      attempts: sorted.length,
      correct: correct,
      incorrect: incorrect,
      currentStreak: streak,
      bestStreak: bestStreak,
      lapses: lapses,
      intervalDays: intervalDays,
      easeFactor: ease,
      priority: priority,
      attemptedAt: currentTime,
      lastAttemptedAt: lastAttemptedAt,
      lastCorrectAt: lastCorrectAt,
      dueAt: dueAt,
      lastAttemptWasCorrect: lastAttemptWasCorrect,
    );
  }

  Map<String, MasterySnapshot> snapshotsByQuestion(
    Iterable<Attempt> attempts, {
    DateTime? now,
  }) {
    final grouped = <String, List<Attempt>>{};
    for (final attempt in attempts) {
      grouped.putIfAbsent(attempt.questionId, () => []).add(attempt);
    }
    return {
      for (final entry in grouped.entries)
        entry.key: snapshot(entry.value, now: now),
    };
  }

  MasteryStatus _statusFor({
    required int currentStreak,
    required int correct,
  }) {
    if (currentStreak >= config.masteredStreak &&
        correct >= config.masteredMinCorrect) {
      return MasteryStatus.mastered;
    }
    if (currentStreak >= config.reviewingStreak) {
      return MasteryStatus.reviewing;
    }
    return MasteryStatus.learning;
  }

  double _priorityFor({
    required MasteryStatus status,
    required DateTime? dueAt,
    required int lapses,
    required bool lastAttemptWasCorrect,
    required DateTime now,
  }) {
    var priority = switch (status) {
      MasteryStatus.learning => 70.0,
      MasteryStatus.reviewing => 45.0,
      MasteryStatus.mastered => 20.0,
      MasteryStatus.fresh => 45.0,
    };
    if (dueAt != null) {
      final hoursUntilDue = dueAt.difference(now).inMinutes / 60;
      if (hoursUntilDue <= 0) {
        final overdueDays = -hoursUntilDue / 24;
        priority += 35 + math.min(overdueDays, 30) * 3;
      } else {
        priority -= math.min(hoursUntilDue / 24, 14) * 0.6;
      }
    }
    priority += lapses * 7;
    if (!lastAttemptWasCorrect) priority += 22;
    return priority;
  }
}
