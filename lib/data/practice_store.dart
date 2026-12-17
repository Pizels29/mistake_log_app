import 'package:hive_flutter/hive_flutter.dart';

import '../models/attempt.dart';
import '../models/question.dart';
import '../services/question_validator.dart';

class PracticeStore {
  PracticeStore(this._questionsBox, this._attemptsBox);

  final Box<Map> _questionsBox;
  final Box<Map> _attemptsBox;

  Future<void> initialize() async {
    if (_questionsBox.isEmpty) {
      for (final question in sampleQuestions) {
        await _questionsBox.put(question.id, question.toMap());
      }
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

  Future<void> saveAttempt(Attempt attempt) =>
      _attemptsBox.put(attempt.id, attempt.toMap());

  Future<void> saveQuestion(Question question) async {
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
      for (final question in questions) question.id: question.toMap(),
    });
  }

  static const sampleQuestions = [
    Question(
      id: 'sample-physics-mcq',
      classId: 'physics',
      conceptName: 'Newton’s laws',
      type: QuestionType.mcq,
      prompt: 'What is the net force on a 2 kg object accelerating at 3 m/s²?',
      options: ['1.5 N', '5 N', '6 N', '9 N'],
      correctAnswer: 2,
      explanation: 'Newton’s second law gives F = ma = 2 × 3 = 6 N.',
    ),
    Question(
      id: 'sample-precalculus-multiple-select',
      classId: 'precalculus',
      conceptName: 'Quadratic functions',
      type: QuestionType.multipleSelect,
      prompt: 'Which numbers are roots of x² − 5x + 6 = 0?',
      options: ['1', '2', '3', '4'],
      correctAnswer: [1, 2],
      explanation:
          'Factor the expression as (x − 2)(x − 3), so the roots are 2 and 3.',
    ),
    Question(
      id: 'sample-physics-numerical',
      classId: 'physics',
      conceptName: 'Kinematics',
      type: QuestionType.numerical,
      prompt: 'A car travels 100 m in 20 s. What is its average speed in m/s?',
      correctAnswer: 5.0,
      numericalTolerance: 0.01,
      explanation:
          'Average speed is distance divided by time: 100 ÷ 20 = 5 m/s.',
    ),
    Question(
      id: 'sample-english-short-answer',
      classId: 'english',
      conceptName: 'Literary terms',
      type: QuestionType.shortAnswer,
      prompt: 'What literary device compares two things using “like” or “as”?',
      correctAnswer: ['simile', 'a simile'],
      explanation:
          'A simile makes an explicit comparison using “like” or “as”.',
    ),
  ];
}
