import 'package:flutter_test/flutter_test.dart';
import 'package:mistake_log/domain/practice_queue.dart';
import 'package:mistake_log/models/attempt.dart';
import 'package:mistake_log/models/mistake.dart';
import 'package:mistake_log/models/practice_item.dart';

PracticeItem _item(
  String id, {
  String subjectId = 'mathematics',
  String topic = 'Algebra',
  MistakePriority priority = MistakePriority.normal,
  bool archived = false,
}) => PracticeItem(
  id: id,
  subjectId: subjectId,
  topic: topic,
  prompt: 'Question $id',
  type: MistakeQuestionType.openEnded,
  userPriority: priority,
  archived: archived,
);

Attempt _attempt(
  String questionId, {
  required bool correct,
  required DateTime at,
}) => Attempt(
  id: 'attempt-$questionId-${at.microsecondsSinceEpoch}',
  questionId: questionId,
  classId: 'mathematics',
  conceptName: 'Algebra',
  userAnswer: 'answer',
  isCorrect: correct,
  timeSpentSeconds: 10,
  attemptedAt: at,
);

void main() {
  final now = DateTime(2026, 12, 17, 12);

  test('topic filter matches the displayed topic without case sensitivity', () {
    final items = [
      _item('algebra-1', topic: 'Algebra'),
      _item('geometry', topic: 'Geometry'),
      _item('general', topic: '   '),
    ];

    final algebra = PracticeQueueBuilder.build(
      items: items,
      attempts: const [],
      mode: PracticeMode.all,
      topic: ' algebra ',
      now: now,
    );
    expect(algebra.map((item) => item.id), ['algebra-1']);

    final general = PracticeQueueBuilder.build(
      items: items,
      attempts: const [],
      mode: PracticeMode.all,
      topic: 'General',
      now: now,
    );
    expect(general.map((item) => item.id), ['general']);

    expect(
      PracticeQueueBuilder.countFor(
        items: items,
        attempts: const [],
        mode: PracticeMode.all,
        topic: 'geometry',
        now: now,
      ),
      1,
    );
  });

  test('due mode returns new, overdue, and non-archived items only', () {
    final items = [
      _item('fresh'),
      _item('archived', archived: true),
      _item('due-now', subjectId: 'physics'),
      _item('not-due', subjectId: 'physics'),
    ];
    final attempts = [
      _attempt(
        'due-now',
        correct: true,
        at: now.subtract(const Duration(days: 3)),
      ),
      _attempt(
        'not-due',
        correct: true,
        at: now.subtract(const Duration(hours: 2)),
      ),
    ];

    final queue = PracticeQueueBuilder.build(
      items: items,
      attempts: attempts,
      mode: PracticeMode.due,
      now: now,
    );

    expect(queue.map((item) => item.id), containsAll(['fresh', 'due-now']));
    expect(queue.map((item) => item.id), isNot(contains('archived')));
    expect(queue.map((item) => item.id), isNot(contains('not-due')));
  });

  test('weak mode returns attempted items that are not yet mastered', () {
    final items = [_item('missed'), _item('mastered'), _item('untried')];
    final attempts = [
      _attempt(
        'missed',
        correct: true,
        at: now.subtract(const Duration(days: 10)),
      ),
      _attempt(
        'missed',
        correct: false,
        at: now.subtract(const Duration(days: 9)),
      ),
      for (var i = 0; i < 4; i++)
        _attempt(
          'mastered',
          correct: true,
          at: now.subtract(Duration(days: 20 - i)),
        ),
    ];

    final queue = PracticeQueueBuilder.build(
      items: items,
      attempts: attempts,
      mode: PracticeMode.weak,
      now: now,
    );

    expect(queue.map((item) => item.id), ['missed']);
  });

  test(
    'all mode includes every active item and respects subject and limit',
    () {
      final items = [
        _item('m1'),
        _item('m2'),
        _item('p1', subjectId: 'physics', topic: 'Mechanics'),
        _item('archived', subjectId: 'physics', archived: true),
      ];

      final all = PracticeQueueBuilder.build(
        items: items,
        attempts: const [],
        mode: PracticeMode.all,
        now: now,
      );
      expect(all.map((item) => item.id), containsAll(['m1', 'm2', 'p1']));
      expect(all, hasLength(3));

      final physics = PracticeQueueBuilder.build(
        items: items,
        attempts: const [],
        mode: PracticeMode.all,
        subjectId: 'physics',
        now: now,
      );
      expect(physics.map((item) => item.id), ['p1']);

      final limited = PracticeQueueBuilder.build(
        items: items,
        attempts: const [],
        mode: PracticeMode.all,
        limit: 2,
        now: now,
      );
      expect(limited, hasLength(2));
    },
  );

  test('queue orders wrong and overdue items before fresh items', () {
    final items = [
      _item('fresh-a', topic: 'A'),
      _item('fresh-b', topic: 'B'),
      _item('missed', topic: 'C'),
      _item('overdue', topic: 'D', subjectId: 'physics'),
      _item('boosted', topic: 'E', priority: MistakePriority.high),
    ];
    final attempts = [
      _attempt(
        'missed',
        correct: false,
        at: now.subtract(const Duration(days: 1)),
      ),
      _attempt(
        'overdue',
        correct: true,
        at: now.subtract(const Duration(days: 30)),
      ),
    ];

    final queue = PracticeQueueBuilder.build(
      items: items,
      attempts: attempts,
      mode: PracticeMode.all,
      now: now,
    );
    final order = queue.map((item) => item.id).toList();

    expect(order.indexOf('missed'), lessThan(order.indexOf('fresh-a')));
    expect(order.indexOf('overdue'), lessThan(order.indexOf('fresh-a')));
    expect(order.indexOf('boosted'), lessThan(order.indexOf('fresh-b')));
  });

  test('countFor matches the queue length without a limit', () {
    final items = [
      _item('a'),
      _item('b', subjectId: 'physics'),
      _item('c', archived: true),
    ];
    final attempts = [
      _attempt('a', correct: false, at: now.subtract(const Duration(hours: 1))),
    ];

    expect(
      PracticeQueueBuilder.countFor(
        items: items,
        attempts: attempts,
        mode: PracticeMode.all,
        now: now,
      ),
      2,
    );
    expect(
      PracticeQueueBuilder.countFor(
        items: items,
        attempts: attempts,
        mode: PracticeMode.weak,
        now: now,
      ),
      1,
    );
    expect(
      PracticeQueueBuilder.countFor(
        items: items,
        attempts: attempts,
        mode: PracticeMode.due,
        subjectId: 'physics',
        now: now,
      ),
      1,
    );
  });
}
