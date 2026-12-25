import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:hive_flutter/hive_flutter.dart';

import '../core/ids.dart';
import '../models/collection.dart';
import '../models/mistake.dart';
import '../models/mistake_class.dart';

class MistakeStore {
  static const reviewInterval = Duration(days: 7);

  MistakeStore(this._box, this._classesBox, {this.collectionsBox});

  final Box<Map> _box;
  final Box<Map> _classesBox;
  final Box<Map>? collectionsBox;

  late final ValueListenable<Box<Map>> _changes = _box.listenable();
  late final ValueListenable<Box<Map>> _classesChanges = _classesBox
      .listenable();
  late final ValueListenable<Box<Map>>? _collectionsChanges = collectionsBox
      ?.listenable();

  ValueListenable<Box<Map>> get changes => _changes;
  ValueListenable<Box<Map>> get classesChanges => _classesChanges;
  ValueListenable<Box<Map>>? get collectionsChanges => _collectionsChanges;

  static const unassignedClassId = 'unassigned';
  static const _defaultClasses = [
    MistakeClass(id: 'mathematics', name: 'Mathematics'),
    MistakeClass(id: 'physics', name: 'Physics'),
    MistakeClass(id: 'chemistry', name: 'Chemistry'),
    MistakeClass(id: 'biology', name: 'Biology'),
    MistakeClass(id: 'english', name: 'English'),
    MistakeClass(id: 'history', name: 'History'),
    MistakeClass(id: 'computerScience', name: 'Computer Science'),
    MistakeClass(id: unassignedClassId, name: 'Unassigned'),
  ];

  Future<void> initialize() async {
    if (_classesBox.isEmpty) {
      for (final entry in _defaultClasses) {
        await _classesBox.put(entry.id, entry.toMap());
      }
    } else if (!_classesBox.containsKey(unassignedClassId)) {
      final unassigned = _defaultClasses.last;
      await _classesBox.put(unassigned.id, unassigned.toMap());
    }

    final referencedClasses = <String>{};
    for (final entry in _box.toMap().entries) {
      final map = Map<dynamic, dynamic>.from(entry.value);
      var changed = false;
      if (map['classId'] == null && map['subject'] != null) {
        map['classId'] = map.remove('subject');
        changed = true;
      }
      if (map['reviewed'] == true && map['reviewedAt'] == null) {
        map['reviewedAt'] = DateTime.now().toIso8601String();
        changed = true;
      }
      final classId = map['classId'];
      if (classId is String && classId.isNotEmpty) {
        referencedClasses.add(classId);
      }
      if (changed) {
        await _box.put(entry.key, map);
      }
    }

    // Keep old subject IDs usable: if an existing mistake points at a class
    // that is missing (for example a legacy `csa` or custom ID), add it back.
    final knownClasses = _classesBox.keys.map((key) => key.toString()).toSet();
    for (final classId in referencedClasses) {
      if (knownClasses.contains(classId)) continue;
      await _classesBox.put(
        classId,
        MistakeClass(id: classId, name: _classDisplayName(classId)).toMap(),
      );
    }
  }

  static const _legacyClassNames = {
    'csa': 'Computer Science A',
    'precalculus': 'Precalculus',
  };

  static String _classDisplayName(String id) {
    final legacy = _legacyClassNames[id.toLowerCase()];
    if (legacy != null) return legacy;
    final spaced = id
        .replaceAllMapped(
          RegExp(r'([a-z0-9])([A-Z])'),
          (match) => '${match[1]} ${match[2]}',
        )
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .trim();
    if (spaced.isEmpty) return 'Unassigned';
    return spaced
        .split(RegExp(r'\s+'))
        .map(
          (word) => word.isEmpty
              ? word
              : '${word[0].toUpperCase()}${word.substring(1)}',
        )
        .join(' ');
  }

  List<MistakeClass> get classes =>
      _classesBox.values.map(MistakeClass.fromMap).toList()..sort((a, b) {
        if (a.id == unassignedClassId) return 1;
        if (b.id == unassignedClassId) return -1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

  List<Mistake> get all =>
      _box.values.map(Mistake.fromMap).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  String classNameFor(String id) =>
      classes
          .where((entry) => entry.id == id)
          .map((entry) => entry.name)
          .firstOrNull ??
      'Unassigned';

  List<String> get allTags {
    final tags = <String>{};
    for (final mistake in all) {
      for (final tag in mistake.tags) {
        final trimmed = tag.trim();
        if (trimmed.isNotEmpty) tags.add(trimmed);
      }
    }
    return tags.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  List<String> topicsFor(String classId) {
    final topics = <String>{};
    for (final mistake in all.where((entry) => entry.classId == classId)) {
      final topic = mistake.topic.trim();
      if (topic.isNotEmpty) topics.add(topic);
    }
    return topics.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  Future<void> add(Mistake mistake) {
    final updated = mistake.withUpdatedAt(DateTime.now());
    return _box.put(updated.id, updated.toMap());
  }

  Future<void> save(Mistake mistake) => add(mistake);

  Future<void> saveFromCloud(Mistake mistake) =>
      _box.put(mistake.id, mistake.toMap());

  Future<void> setReviewed(
    Mistake mistake,
    bool reviewed, {
    DateTime? now,
  }) async {
    final map = Map<String, Object?>.from(mistake.toMap());
    map['reviewed'] = reviewed;
    map['reviewedAt'] = reviewed
        ? (now ?? DateTime.now()).toIso8601String()
        : null;
    map['updatedAt'] = (now ?? DateTime.now()).toIso8601String();
    await _box.put(mistake.id, map);
  }

  Future<void> refreshDueReviews({DateTime? now}) async {
    final currentTime = now ?? DateTime.now();
    for (final mistake in all) {
      final reviewedAt = mistake.reviewedAt;
      if (mistake.reviewed &&
          reviewedAt != null &&
          !reviewedAt.add(reviewInterval).isAfter(currentTime)) {
        final map = Map<String, Object?>.from(mistake.toMap());
        map['reviewed'] = false;
        map['reviewedAt'] = null;
        map['updatedAt'] = currentTime.toIso8601String();
        await _box.put(mistake.id, map);
      }
    }
  }

  Future<void> deleteMistake(String id) => _box.delete(id);

  Future<void> addClass(MistakeClass mistakeClass) async {
    _validateClassName(mistakeClass.name);
    await _classesBox.put(
      mistakeClass.id,
      MistakeClass(
        id: mistakeClass.id,
        name: mistakeClass.name.trim(),
        updatedAt: DateTime.now(),
      ).toMap(),
    );
  }

  Future<void> saveClassFromCloud(MistakeClass mistakeClass) =>
      _classesBox.put(mistakeClass.id, mistakeClass.toMap());

  Future<void> renameClass(MistakeClass mistakeClass, String name) async {
    if (mistakeClass.id == unassignedClassId) {
      throw StateError('The Unassigned class cannot be renamed.');
    }
    _validateClassName(name, excludingId: mistakeClass.id);
    await _classesBox.put(
      mistakeClass.id,
      MistakeClass(
        id: mistakeClass.id,
        name: name.trim(),
        updatedAt: DateTime.now(),
      ).toMap(),
    );
  }

  Future<void> removeClass(MistakeClass mistakeClass) async {
    if (mistakeClass.id == unassignedClassId) {
      throw StateError('The Unassigned class cannot be removed.');
    }
    for (final mistake in all.where(
      (entry) => entry.classId == mistakeClass.id,
    )) {
      final map = Map<String, Object?>.from(mistake.toMap());
      map['classId'] = unassignedClassId;
      map['updatedAt'] = DateTime.now().toIso8601String();
      await _box.put(mistake.id, map);
    }
    await _classesBox.delete(mistakeClass.id);
  }

  List<MistakeCollection> get collections {
    final box = collectionsBox;
    if (box == null) return const [];
    return box.values.map(MistakeCollection.fromMap).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  Future<MistakeCollection> addCollection(String name) async {
    final box = _requireCollectionsBox();
    final trimmed = name.trim();
    _validateCollectionName(trimmed);
    final collection = MistakeCollection(
      id: newId('collection'),
      name: trimmed,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    await box.put(collection.id, collection.toMap());
    return collection;
  }

  Future<void> renameCollection(String id, String name) async {
    final box = _requireCollectionsBox();
    final trimmed = name.trim();
    _validateCollectionName(trimmed, excludingId: id);
    final existing = collections.where((entry) => entry.id == id).firstOrNull;
    if (existing == null) throw StateError('That collection no longer exists.');
    await box.put(
      id,
      MistakeCollection(
        id: id,
        name: trimmed,
        createdAt: existing.createdAt,
        updatedAt: DateTime.now(),
      ).toMap(),
    );
  }

  Future<void> saveCollectionFromCloud(MistakeCollection collection) =>
      _requireCollectionsBox().put(collection.id, collection.toMap());

  Future<void> deleteCollection(String id) async {
    final box = _requireCollectionsBox();
    for (final mistake in all.where(
      (entry) => entry.collectionIds.contains(id),
    )) {
      final next = mistake.collectionIds.where((entry) => entry != id).toList();
      await add(mistake.withCollectionIds(next));
    }
    await box.delete(id);
  }

  Future<void> setMistakeCollections(
    Mistake mistake,
    Iterable<String> ids,
  ) async {
    final box = _requireCollectionsBox();
    final validIds = box.keys.map((key) => key.toString()).toSet();
    final selected = ids.where(validIds.contains).toList();
    await add(mistake.withCollectionIds(selected));
  }

  Box<Map> _requireCollectionsBox() {
    final box = collectionsBox;
    if (box == null) {
      throw StateError('Collections are not available in this store.');
    }
    return box;
  }

  void _validateClassName(String name, {String? excludingId}) {
    final normalized = name.trim().toLowerCase();
    if (normalized.isEmpty) {
      throw ArgumentError('Class name cannot be empty.');
    }
    if (classes.any(
      (entry) =>
          entry.id != excludingId &&
          entry.name.trim().toLowerCase() == normalized,
    )) {
      throw ArgumentError('A class with that name already exists.');
    }
  }

  void _validateCollectionName(String name, {String? excludingId}) {
    if (name.isEmpty) {
      throw ArgumentError('Collection name cannot be empty.');
    }
    if (name.length > 60) {
      throw ArgumentError('Collection name must be 60 characters or fewer.');
    }
    if (collections.any(
      (entry) =>
          entry.id != excludingId &&
          entry.name.trim().toLowerCase() == name.toLowerCase(),
    )) {
      throw ArgumentError('A collection with that name already exists.');
    }
  }
}
