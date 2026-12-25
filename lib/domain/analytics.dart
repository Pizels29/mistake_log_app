import '../core/formatting.dart';
import '../models/attempt.dart';
import '../models/mistake.dart';
import '../models/mistake_class.dart';

class SubjectPerformance {
  const SubjectPerformance({
    required this.subjectId,
    required this.subjectName,
    required this.mistakes,
    required this.attempts,
    required this.correct,
  });

  final String subjectId;
  final String subjectName;
  final int mistakes;
  final int attempts;
  final int correct;

  double? get accuracy => attempts == 0 ? null : correct / attempts;
}

class TopicPerformance {
  const TopicPerformance({
    required this.topic,
    required this.attempts,
    required this.correct,
    required this.mistakes,
    this.subjectId,
  });

  final String topic;
  final int attempts;
  final int correct;
  final int mistakes;
  final String? subjectId;

  int get incorrect => attempts - correct;

  double? get accuracy => attempts == 0 ? null : correct / attempts;

  /// Ranks topics that need attention. Untried mistakes count, and repeated
  /// errors weigh more than a single slip.
  double get weaknessScore {
    final accuracyValue = accuracy ?? 0;
    return incorrect * 3 +
        (attempts == 0 ? mistakes.toDouble() : 0) +
        (attempts > 0 ? mistakes * 0.2 : 0) +
        (attempts > 0 ? (1 - accuracyValue) * 2 : 0);
  }
}

class DashboardAnalytics {
  const DashboardAnalytics._();

  static const int dailyGoal = 10;

  static Map<String, List<Attempt>> groupAttempts(Iterable<Attempt> attempts) {
    final grouped = <String, List<Attempt>>{};
    for (final attempt in attempts) {
      grouped.putIfAbsent(attempt.questionId, () => []).add(attempt);
    }
    return grouped;
  }

  static List<Attempt> attemptsOnDay(Iterable<Attempt> attempts, DateTime day) {
    return attempts
        .where(
          (attempt) =>
              attempt.attemptedAt.year == day.year &&
              attempt.attemptedAt.month == day.month &&
              attempt.attemptedAt.day == day.day,
        )
        .toList();
  }

  static List<SubjectPerformance> subjectPerformance({
    required List<MistakeClass> subjects,
    required List<Mistake> mistakes,
    required List<Attempt> attempts,
  }) {
    final names = {for (final subject in subjects) subject.id: subject.name};
    final mistakeCounts = <String, int>{};
    for (final mistake in mistakes) {
      mistakeCounts.update(
        mistake.classId,
        (value) => value + 1,
        ifAbsent: () => 1,
      );
    }
    final stats = <String, _MutableSubject>{};
    for (final subject in subjects) {
      stats[subject.id] = _MutableSubject(subject.name);
    }
    for (final entry in mistakeCounts.entries) {
      stats
              .putIfAbsent(
                entry.key,
                () => _MutableSubject(names[entry.key] ?? 'Unassigned'),
              )
              .mistakes +=
          entry.value;
    }
    for (final attempt in attempts) {
      stats.putIfAbsent(
        attempt.classId,
        () => _MutableSubject(names[attempt.classId] ?? 'Unassigned'),
      );
      final row = stats[attempt.classId]!;
      row.attempts++;
      if (attempt.isCorrect) row.correct++;
    }
    final rows = [
      for (final entry in stats.entries)
        SubjectPerformance(
          subjectId: entry.key,
          subjectName: entry.value.name,
          mistakes: entry.value.mistakes,
          attempts: entry.value.attempts,
          correct: entry.value.correct,
        ),
    ]..removeWhere((row) => row.mistakes == 0 && row.attempts == 0);
    rows.sort((a, b) {
      final aAccuracy = a.accuracy;
      final bAccuracy = b.accuracy;
      if (aAccuracy == null && bAccuracy == null) {
        return a.subjectName.compareTo(b.subjectName);
      }
      if (aAccuracy == null) return 1;
      if (bAccuracy == null) return -1;
      return aAccuracy.compareTo(bAccuracy);
    });
    return rows;
  }

  static List<TopicPerformance> topicPerformance({
    required List<Mistake> mistakes,
    required List<Attempt> attempts,
  }) {
    final rows = <String, _MutableTopic>{};
    for (final mistake in mistakes) {
      final label = mistake.displayTopic;
      final key = label.toLowerCase();
      final row = rows.putIfAbsent(
        key,
        () => _MutableTopic(label, mistake.classId),
      );
      row.mistakes++;
    }
    for (final attempt in attempts) {
      final raw = attempt.conceptName.trim();
      final label = raw.isEmpty ? 'General' : raw;
      final key = label.toLowerCase();
      final row = rows.putIfAbsent(
        key,
        () => _MutableTopic(label, attempt.classId),
      );
      row.attempts++;
      if (attempt.isCorrect) row.correct++;
    }
    return [
      for (final entry in rows.entries)
        TopicPerformance(
          topic: entry.value.label,
          attempts: entry.value.attempts,
          correct: entry.value.correct,
          mistakes: entry.value.mistakes,
          subjectId: entry.value.subjectId,
        ),
    ];
  }

  /// A small, privacy-light summary of the learning history for AI weakness
  /// detection. It contains only the data needed to spot topic patterns.
  static Map<String, Object?> weaknessContext({
    required List<MistakeClass> subjects,
    required List<Mistake> mistakes,
    required List<Attempt> attempts,
    DateTime? now,
    int maxMistakes = 30,
  }) {
    final current = now ?? DateTime.now();
    final subjectNames = {
      for (final subject in subjects) subject.id: subject.name,
    };
    final subjectRows = subjectPerformance(
      subjects: subjects,
      mistakes: mistakes,
      attempts: attempts,
    );
    final topics = weakestTopics(
      mistakes: mistakes,
      attempts: attempts,
      limit: 10,
    );
    final today = attemptsOnDay(attempts, current);
    final sorted = mistakes.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return {
      'generatedAt': current.toIso8601String(),
      'totalMistakes': mistakes.length,
      'totalAttempts': attempts.length,
      'correctAttempts': attempts.where((attempt) => attempt.isCorrect).length,
      'attemptsToday': today.length,
      'subjects': [
        for (final row in subjectRows)
          {
            'subject': row.subjectName,
            'mistakes': row.mistakes,
            'attempts': row.attempts,
            'accuracy': row.accuracy,
          },
      ],
      'weakestTopics': [
        for (final row in topics)
          {
            'topic': row.topic,
            'subject': row.subjectId == null
                ? null
                : subjectNames[row.subjectId],
            'mistakes': row.mistakes,
            'attempts': row.attempts,
            'accuracy': row.accuracy,
          },
      ],
      'mistakes': [
        for (final mistake in sorted.take(maxMistakes))
          {
            'subject': subjectNames[mistake.classId] ?? 'Unassigned',
            'topic': mistake.displayTopic,
            'question': excerpt(mistake.displayPrompt, maxLength: 280),
            'questionType': mistake.questionType.label,
            'difficulty': mistake.difficulty?.label,
            'studentAnswer': mistake.originalAnswer == null
                ? null
                : excerpt(mistake.originalAnswer!, maxLength: 240),
            'whyWrong': mistake.whyWrong == null
                ? null
                : excerpt(mistake.whyWrong!, maxLength: 280),
            'createdAt': mistake.createdAt.toIso8601String(),
          },
      ],
    };
  }

  static List<TopicPerformance> weakestTopics({
    required List<Mistake> mistakes,
    required List<Attempt> attempts,
    int limit = 5,
    bool includeUntried = true,
  }) {
    final rows =
        topicPerformance(mistakes: mistakes, attempts: attempts)
            .where(
              (row) =>
                  row.incorrect > 0 ||
                  (includeUntried && row.mistakes > 0 && row.attempts == 0),
            )
            .toList()
          ..sort((a, b) {
            final score = b.weaknessScore.compareTo(a.weaknessScore);
            if (score != 0) return score;
            final accuracy = (a.accuracy ?? 0).compareTo(b.accuracy ?? 0);
            if (accuracy != 0) return accuracy;
            return a.topic.compareTo(b.topic);
          });
    return rows.take(limit).toList();
  }
}

class _MutableSubject {
  _MutableSubject(this.name);

  final String name;
  int mistakes = 0;
  int attempts = 0;
  int correct = 0;
}

class _MutableTopic {
  _MutableTopic(this.label, this.subjectId);

  final String label;
  final String? subjectId;
  int mistakes = 0;
  int attempts = 0;
  int correct = 0;
}
