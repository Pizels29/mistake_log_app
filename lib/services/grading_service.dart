import '../models/question.dart';

class GradingResult {
  const GradingResult({required this.isCorrect, required this.explanation});

  final bool isCorrect;
  final String explanation;
}

class GradingService {
  const GradingService();

  GradingResult grade(Question question, dynamic userAnswer) {
    final isCorrect = switch (question.type) {
      QuestionType.mcq =>
        userAnswer is int &&
            question.correctAnswer is int &&
            userAnswer == question.correctAnswer,
      QuestionType.multipleSelect => _matchesSelection(
        userAnswer,
        question.correctAnswer,
      ),
      QuestionType.numerical => _matchesNumber(question, userAnswer),
      QuestionType.shortAnswer => _matchesText(
        userAnswer,
        question.correctAnswer,
      ),
    };

    return GradingResult(
      isCorrect: isCorrect,
      explanation: question.explanation,
    );
  }

  bool _matchesSelection(dynamic userAnswer, dynamic correctAnswer) {
    if (userAnswer is! List ||
        correctAnswer is! List ||
        !userAnswer.every((entry) => entry is int) ||
        !correctAnswer.every((entry) => entry is int)) {
      return false;
    }
    return userAnswer.toSet().difference(correctAnswer.toSet()).isEmpty &&
        correctAnswer.toSet().difference(userAnswer.toSet()).isEmpty;
  }

  bool _matchesNumber(Question question, dynamic userAnswer) {
    final userValue = switch (userAnswer) {
      num value => value.toDouble(),
      String value => double.tryParse(value.trim()),
      _ => null,
    };
    final answer = question.correctAnswer;
    final targetValue = answer is num ? answer.toDouble() : null;
    if (userValue == null ||
        targetValue == null ||
        !userValue.isFinite ||
        !targetValue.isFinite) {
      return false;
    }

    // The small epsilon keeps boundary answers such as 9.7 for 9.8 ± 0.1
    // from failing because of floating-point rounding.
    return (userValue - targetValue).abs() <=
        (question.numericalTolerance ?? 0.001) + 1e-9;
  }

  bool _matchesText(dynamic userAnswer, dynamic correctAnswer) {
    if (userAnswer is! String || correctAnswer is! List) return false;
    final normalizedAnswer = _normalize(userAnswer);
    return correctAnswer.whereType<String>().any(
      (variation) => _normalize(variation) == normalizedAnswer,
    );
  }

  String _normalize(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
}
