import 'package:flutter_test/flutter_test.dart';
import 'package:mistake_log/models/question.dart';
import 'package:mistake_log/services/grading_service.dart';

void main() {
  const service = GradingService();

  test('mcq_grading_correct_and_incorrect', () {
    const question = Question(
      id: 'mcq',
      classId: 'physics',
      conceptName: 'Forces',
      type: QuestionType.mcq,
      prompt: 'Choose the answer.',
      options: ['A', 'B'],
      correctAnswer: 1,
      explanation: 'Explanation',
    );

    expect(service.grade(question, 1).isCorrect, isTrue);
    expect(service.grade(question, 0).isCorrect, isFalse);
    expect(service.grade(question, '1').isCorrect, isFalse);
    expect(service.grade(question, 1).explanation, 'Explanation');
  });

  test('multiple_select_unordered_set_equality', () {
    const question = Question(
      id: 'multi',
      classId: 'physics',
      conceptName: 'Forces',
      type: QuestionType.multipleSelect,
      prompt: 'Choose all answers.',
      options: ['A', 'B', 'C'],
      correctAnswer: [0, 2],
      explanation: 'Explanation',
    );

    expect(service.grade(question, [2, 0]).isCorrect, isTrue);
    expect(service.grade(question, [0]).isCorrect, isFalse);
    expect(service.grade(question, [0, 1, 2]).isCorrect, isFalse);
    expect(service.grade(question, ['0', '2']).isCorrect, isFalse);
  });

  test('numerical_tolerance_boundary_check', () {
    const question = Question(
      id: 'numerical',
      classId: 'physics',
      conceptName: 'Kinematics',
      type: QuestionType.numerical,
      prompt: 'Enter the answer.',
      correctAnswer: 5.0,
      numericalTolerance: 0.01,
      explanation: 'Explanation',
    );

    expect(service.grade(question, '5.01').isCorrect, isTrue);
    expect(service.grade(question, 4.99).isCorrect, isTrue);
    expect(service.grade(question, '5.011').isCorrect, isFalse);
    expect(service.grade(question, 'not a number').isCorrect, isFalse);
  });

  test('short_answer_normalization_and_variant_matching', () {
    const question = Question(
      id: 'short',
      classId: 'english',
      conceptName: 'Literary terms',
      type: QuestionType.shortAnswer,
      prompt: 'Enter the term.',
      correctAnswer: ['simile', 'a comparison using like or as'],
      explanation: 'Explanation',
    );

    expect(
      service.grade(question, '  A   COMPARISON using like or as ').isCorrect,
      isTrue,
    );
    expect(service.grade(question, 'SIMILE').isCorrect, isTrue);
    expect(service.grade(question, 'metaphor').isCorrect, isFalse);
  });
}
