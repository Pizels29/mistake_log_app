import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:hive_flutter/hive_flutter.dart';

import '../models/attempt.dart';
import '../models/practice_session.dart';
import '../models/question.dart';
import '../services/question_validator.dart';

class PracticeStore {
  PracticeStore(this._questionsBox, this._attemptsBox, {this.sessionsBox});

  final Box<Map> _questionsBox;
  final Box<Map> _attemptsBox;
  final Box<Map>? sessionsBox;

  late final ValueListenable<Box<Map>> _questionsChanges = _questionsBox
      .listenable();
  late final ValueListenable<Box<Map>> _attemptsChanges = _attemptsBox
      .listenable();
  late final ValueListenable<Box<Map>>? _sessionsChanges = sessionsBox
      ?.listenable();

  ValueListenable<Box<Map>> get questionsChanges => _questionsChanges;
  ValueListenable<Box<Map>> get attemptsChanges => _attemptsChanges;
  ValueListenable<Box<Map>>? get sessionsChanges => _sessionsChanges;

  /// IDs of the placeholder questions that the first version seeded into
  /// every install.
  static const legacySampleQuestionIds = [
    'sample-physics-mcq',
    'sample-precalculus-multiple-select',
    'sample-physics-numerical',
    'sample-english-short-answer',
  ];

  /// Kept for callers from the first version. Sample questions are no longer
  /// injected; old installs get the known sample questions removed once.
  Future<void> initialize() async {
    final legacyIds = [
      for (final id in legacySampleQuestionIds)
        if (_questionsBox.containsKey(id)) id,
    ];
    if (legacyIds.isNotEmpty) {
      await _questionsBox.deleteAll(legacyIds);
    }
  }

  List<Question> get questions =>
      _questionsBox.values.map(Question.fromMap).toList()
        ..sort((a, b) => a.id.compareTo(b.id));

  List<Attempt> get attempts =>
      _attemptsBox.values.map(Attempt.fromMap).toList()
        ..sort((a, b) => b.attemptedAt.compareTo(a.attemptedAt));

  List<Question> questionsForClass(String classId) =>
      questions.where((question) => question.classId == classId).toList();

  List<Attempt> attemptsFor(String questionId) =>
      attempts.where((attempt) => attempt.questionId == questionId).toList();

  Future<void> saveAttempt(Attempt attempt) =>
      _attemptsBox.put(attempt.id, attempt.toMap());

  Future<void> saveQuestion(Question question) async {
    final updated = question.withUpdatedAt(DateTime.now());
    QuestionValidator.validate(updated);
    await _questionsBox.put(updated.id, updated.toMap());
  }

  Future<void> saveQuestionFromCloud(Question question) async {
    QuestionValidator.validate(question);
    await _questionsBox.put(question.id, question.toMap());
  }

  Future<void> saveQuestions(List<Question> questions) async {
    final ids = <String>{};
    for (final question in questions) {
      QuestionValidator.validate(question);
      if (!ids.add(question.id)) {
        throw const FormatException('Generated question IDs must be unique.');
      }
    }
    await _questionsBox.putAll({
      for (final question in questions)
        question.id: question.withUpdatedAt(DateTime.now()).toMap(),
    });
  }

  Future<void> deleteQuestion(String id) => _questionsBox.delete(id);

  List<PracticeSession> get sessions {
    final box = sessionsBox;
    if (box == null) return const [];
    return box.values.map(PracticeSession.fromMap).toList()
      ..sort((a, b) => b.completedAt.compareTo(a.completedAt));
  }

  Future<void> saveSession(PracticeSession session) async {
    final box = sessionsBox;
    if (box == null) return;
    await box.put(
      session.id,
      PracticeSession(
        id: session.id,
        startedAt: session.startedAt,
        completedAt: session.completedAt,
        mode: session.mode,
        subjectId: session.subjectId,
        questionIds: session.questionIds,
        answeredCount: session.answeredCount,
        correctCount: session.correctCount,
        updatedAt: DateTime.now(),
      ).toMap(),
    );
  }

  Future<void> saveSessionFromCloud(PracticeSession session) async {
    final box = sessionsBox;
    if (box == null) return;
    await box.put(session.id, session.toMap());
  }
}
