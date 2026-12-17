import '../models/attempt.dart';
import '../models/mistake.dart';
import '../models/practice_item.dart';
import 'mastery.dart';

enum PracticeMode {
  due,
  weak,
  all;

  String get label => switch (this) {
    due => 'Due review',
    weak => 'Weak areas',
    all => 'All questions',
  };

  String get description => switch (this) {
    due => 'Questions that are new or due for review.',
    weak => 'Questions you missed or have not mastered yet.',
    all => 'Every question, ordered by review priority.',
  };
}

class PracticeQueueBuilder {
  const PracticeQueueBuilder._();

  static final MasteryCalculator _calculator = const MasteryCalculator();

  static List<PracticeItem> build({
    required Iterable<PracticeItem> items,
    required Iterable<Attempt> attempts,
    PracticeMode mode = PracticeMode.due,
    String? subjectId,
    String? topic,
    int? limit,
    DateTime? now,
  }) {
    final currentTime = now ?? DateTime.now();
    final snapshots = _calculator.snapshotsByQuestion(
      attempts,
      now: currentTime,
    );
    final topicKey = topic?.trim().toLowerCase();
    final candidates = items
        .where((item) => !item.archived)
        .where((item) => subjectId == null || item.subjectId == subjectId)
        .where(
          (item) =>
              topicKey == null ||
              topicKey.isEmpty ||
              item.displayTopic.toLowerCase() == topicKey,
        )
        .where((item) {
          final snapshot = snapshots[item.id];
          return switch (mode) {
            PracticeMode.due =>
              snapshot == null || snapshot.isDueAt(currentTime),
            PracticeMode.weak =>
              snapshot != null &&
                  snapshot.attempts > 0 &&
                  (snapshot.accuracy < 0.8 ||
                      snapshot.lapses > 0 ||
                      !snapshot.lastAttemptWasCorrect ||
                      snapshot.status != MasteryStatus.mastered),
            PracticeMode.all => true,
          };
        })
        .toList();

    double priority(PracticeItem item) {
      final base = snapshots[item.id]?.priority ?? 45.0;
      final userBoost = switch (item.userPriority) {
        MistakePriority.high => 12.0,
        MistakePriority.low => -6.0,
        _ => 0.0,
      };
      return base + userBoost;
    }

    candidates.sort((a, b) {
      final byPriority = priority(b).compareTo(priority(a));
      if (byPriority != 0) return byPriority;
      final byTopic = a.displayTopic.compareTo(b.displayTopic);
      if (byTopic != 0) return byTopic;
      return a.id.compareTo(b.id);
    });

    if (limit != null && limit > 0 && candidates.length > limit) {
      return candidates.take(limit).toList();
    }
    return candidates;
  }

  static int countFor({
    required Iterable<PracticeItem> items,
    required Iterable<Attempt> attempts,
    required PracticeMode mode,
    String? subjectId,
    String? topic,
    DateTime? now,
  }) => build(
    items: items,
    attempts: attempts,
    mode: mode,
    subjectId: subjectId,
    topic: topic,
    now: now,
  ).length;
}
