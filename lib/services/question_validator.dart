import '../models/question.dart';

class QuestionValidator {
  const QuestionValidator._();

  static void validate(Question question) {
    _requireText(question.id, 'id');
    _requireText(question.classId, 'classId');
    _requireText(question.conceptName, 'conceptName');
    _requireText(question.prompt, 'prompt');
    _requireText(question.explanation, 'explanation');
    if (question.difficulty case final difficulty?
        when difficulty.trim().isEmpty) {
      throw const FormatException('Question difficulty cannot be empty.');
    }

    switch (question.type) {
      case QuestionType.mcq:
        if (question.numericalTolerance != null) {
          throw const FormatException(
            'MCQ questions must not define a numerical tolerance.',
          );
        }
        final options = question.options;
        if (options == null || options.length < 2) {
          throw const FormatException(
            'MCQ questions need at least two options.',
          );
        }
        _validateOptions(options);
        final answer = question.correctAnswer;
        if (answer is! int || answer < 0 || answer >= options.length) {
          throw const FormatException(
            'MCQ correctAnswer must be a valid option index.',
          );
        }
      case QuestionType.multipleSelect:
        if (question.numericalTolerance != null) {
          throw const FormatException(
            'Multiple-select questions must not define a numerical tolerance.',
          );
        }
        final options = question.options;
        if (options == null || options.length < 2) {
          throw const FormatException(
            'Multiple-select questions need at least two options.',
          );
        }
        _validateOptions(options);
        final answer = question.correctAnswer;
        if (answer is! List ||
            answer.isEmpty ||
            answer.any(
              (entry) => entry is! int || entry < 0 || entry >= options.length,
            ) ||
            answer.toSet().length != answer.length) {
          throw const FormatException(
            'Multiple-select correctAnswer must contain unique valid option indices.',
          );
        }
      case QuestionType.numerical:
        if (question.options != null) {
          throw const FormatException(
            'Numerical questions must not contain answer options.',
          );
        }
        final answer = question.correctAnswer;
        if (answer is! num || !answer.isFinite) {
          throw const FormatException(
            'Numerical correctAnswer must be a finite number.',
          );
        }
        final tolerance = question.numericalTolerance;
        if (tolerance != null && (!tolerance.isFinite || tolerance < 0)) {
          throw const FormatException(
            'Numerical tolerance must be a finite non-negative number.',
          );
        }
      case QuestionType.shortAnswer:
        if (question.options != null) {
          throw const FormatException(
            'Open-ended questions must not contain answer options.',
          );
        }
        if (question.numericalTolerance != null) {
          throw const FormatException(
            'Open-ended questions must not define a numerical tolerance.',
          );
        }
        final answer = question.correctAnswer;
        if (answer is! List ||
            answer.isEmpty ||
            answer.any((entry) => entry is! String || entry.trim().isEmpty)) {
          throw const FormatException(
            'Open-ended correctAnswer must contain acceptable answer text.',
          );
        }
    }
  }

  static void _requireText(String value, String field) {
    if (value.trim().isEmpty) {
      throw FormatException('Question $field cannot be empty.');
    }
  }

  static void _validateOptions(List<String> options) {
    if (options.any((option) => option.trim().isEmpty)) {
      throw const FormatException('Question options cannot be empty.');
    }
    final normalized = options
        .map((option) => option.trim().toLowerCase())
        .toSet();
    if (normalized.length != options.length) {
      throw const FormatException('Question options must be distinct.');
    }
  }
}
