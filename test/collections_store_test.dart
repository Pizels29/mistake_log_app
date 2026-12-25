import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mistake_log/data/mistake_store.dart';
import 'package:mistake_log/models/mistake.dart';

void main() {
  late Directory hiveDirectory;
  late Box<Map> box;
  late Box<Map> classesBox;
  late Box<Map> collectionsBox;
  late MistakeStore store;

  setUpAll(() async {
    hiveDirectory = await Directory.systemTemp.createTemp('collections-test-');
    Hive.init(hiveDirectory.path);
    box = await Hive.openBox<Map>('mistakes');
    classesBox = await Hive.openBox<Map>('classes');
    collectionsBox = await Hive.openBox<Map>('collections');
    store = MistakeStore(box, classesBox, collectionsBox: collectionsBox);
  });

  setUp(() async {
    await box.clear();
    await classesBox.clear();
    await collectionsBox.clear();
    await store.initialize();
  });

  tearDownAll(() async {
    await box.close();
    await classesBox.close();
    await collectionsBox.close();
    await hiveDirectory.delete(recursive: true);
  });

  Mistake mistake(String id, {List<String> collectionIds = const []}) =>
      Mistake(
        id: id,
        classId: 'mathematics',
        description: 'Solve the equation.',
        createdAt: DateTime(2026, 12, 1),
        reviewed: false,
        collectionIds: collectionIds,
      );

  test('collections can be created, renamed, and deleted', () async {
    final first = await store.addCollection('Algebra slips');
    final second = await store.addCollection('Exam review');
    expect(store.collections.map((entry) => entry.name), [
      'Algebra slips',
      'Exam review',
    ]);

    await expectLater(
      store.addCollection('algebra slips'),
      throwsArgumentError,
    );
    await expectLater(store.addCollection('   '), throwsArgumentError);

    await store.renameCollection(first.id, 'Quadratics');
    expect(
      store.collections.singleWhere((entry) => entry.id == first.id).name,
      'Quadratics',
    );
    await expectLater(
      store.renameCollection(first.id, 'Exam review'),
      throwsArgumentError,
    );

    await store.deleteCollection(second.id);
    expect(store.collections.map((entry) => entry.id), [first.id]);
  });

  test(
    'deleting a collection removes it from mistakes but keeps the mistakes',
    () async {
      final collection = await store.addCollection('Hard problems');
      final item = mistake('m1', collectionIds: [collection.id]);
      await store.add(item);

      await store.deleteCollection(collection.id);

      expect(store.collections, isEmpty);
      expect(store.all.single.id, 'm1');
      expect(store.all.single.collectionIds, isEmpty);
    },
  );

  test(
    'setMistakeCollections keeps only real collection ids and preserves fields',
    () async {
      final a = await store.addCollection('A');
      final b = await store.addCollection('B');
      final item = mistake('m1');
      await store.add(item);

      await store.setMistakeCollections(item, [a.id, 'missing-id', b.id, a.id]);

      final updated = store.all.single;
      expect(updated.collectionIds.toSet(), {a.id, b.id});
      expect(updated.collectionIds, hasLength(2));
      expect(updated.description, item.description);
    },
  );

  test('extended mistake fields round-trip through Hive', () async {
    final photo = Uint8List.fromList([1, 2, 3, 4]);
    final full = Mistake(
      id: 'full',
      classId: 'physics',
      description: 'Find the acceleration.',
      createdAt: DateTime(2026, 12, 2, 10, 30),
      reviewed: true,
      reviewedAt: DateTime(2026, 12, 3, 11),
      photoBytes: photo,
      tags: const ['calculation', 'careful'],
      topic: 'Mechanics',
      difficulty: MistakeDifficulty.hard,
      priority: MistakePriority.high,
      questionType: MistakeQuestionType.numerical,
      answerOptions: const ['9.8', '10'],
      correctOptionIndexes: const [0],
      acceptedAnswers: const ['9.8'],
      modelAnswer: '9.8 m/s²',
      explanation: 'Use F = ma.',
      originalAnswer: '19.6',
      whyWrong: 'Forgot to divide by mass.',
      notes: 'Check units first.',
      source: 'Unit 3 quiz',
      numericalAnswer: 9.8,
      numericalTolerance: 0.1,
      collectionIds: const ['c1'],
    );
    await store.add(full);

    final loaded = store.all.single;
    expect(loaded.description, full.description);
    expect(loaded.createdAt, full.createdAt);
    expect(loaded.reviewed, isTrue);
    expect(loaded.reviewedAt, full.reviewedAt);
    expect(loaded.photoBytes, photo);
    expect(loaded.tags, full.tags);
    expect(loaded.topic, 'Mechanics');
    expect(loaded.difficulty, MistakeDifficulty.hard);
    expect(loaded.priority, MistakePriority.high);
    expect(loaded.questionType, MistakeQuestionType.numerical);
    expect(loaded.answerOptions, ['9.8', '10']);
    expect(loaded.correctOptionIndexes, [0]);
    expect(loaded.acceptedAnswers, ['9.8']);
    expect(loaded.modelAnswer, '9.8 m/s²');
    expect(loaded.explanation, 'Use F = ma.');
    expect(loaded.originalAnswer, '19.6');
    expect(loaded.whyWrong, 'Forgot to divide by mass.');
    expect(loaded.notes, 'Check units first.');
    expect(loaded.source, 'Unit 3 quiz');
    expect(loaded.numericalAnswer, 9.8);
    expect(loaded.numericalTolerance, 0.1);
    expect(loaded.collectionIds, ['c1']);
  });

  test(
    'setReviewed keeps all extended fields and refreshes archive state',
    () async {
      final item = Mistake(
        id: 'm1',
        classId: 'physics',
        description: 'Question',
        createdAt: DateTime(2026, 12, 1),
        reviewed: false,
        topic: 'Optics',
        difficulty: MistakeDifficulty.easy,
        priority: MistakePriority.low,
        questionType: MistakeQuestionType.shortAnswer,
        acceptedAnswers: const ['convex'],
        whyWrong: 'Mixed up lens types.',
        collectionIds: const ['c1'],
      );
      await store.add(item);

      await store.setReviewed(item, true, now: DateTime(2026, 12, 5));

      final archived = store.all.single;
      expect(archived.reviewed, isTrue);
      expect(archived.reviewedAt, DateTime(2026, 12, 5));
      expect(archived.topic, 'Optics');
      expect(archived.acceptedAnswers, ['convex']);
      expect(archived.whyWrong, 'Mixed up lens types.');
      expect(archived.collectionIds, ['c1']);
    },
  );

  test('subject helpers list topics and tags sorted', () async {
    await store.add(
      Mistake(
        id: 'a',
        classId: 'mathematics',
        description: 'A',
        createdAt: DateTime(2026, 12, 1),
        reviewed: false,
        topic: 'Vectors',
        tags: const ['zeta', 'alpha'],
      ),
    );
    await store.add(
      Mistake(
        id: 'b',
        classId: 'mathematics',
        description: 'B',
        createdAt: DateTime(2026, 12, 2),
        reviewed: false,
        topic: 'algebra',
        tags: const ['beta'],
      ),
    );

    expect(store.topicsFor('mathematics'), ['algebra', 'Vectors']);
    expect(store.allTags, ['alpha', 'beta', 'zeta']);
    expect(store.classNameFor('unknown'), 'Unassigned');
  });
}
