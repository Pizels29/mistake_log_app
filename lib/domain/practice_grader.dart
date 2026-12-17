import '../models/mistake.dart';
import '../models/practice_item.dart';

class PracticeGrader {
  const PracticeGrader._();

  /// Returns `null` when the item needs self-assessment.
  static bool? grade(PracticeItem item, dynamic answer) {
    if (item.isSelfAssessed) return null;
    return switch (item.type) {
      MistakeQuestionType.multipleChoice =>
        answer is int &&
            item.correctOptionIndexes.length == 1 &&
            answer == item.correctOptionIndexes.first,
      MistakeQuestionType.multipleSelect => _matchesSelection(
        answer,
        item.correctOptionIndexes,
      ),
      MistakeQuestionType.shortAnswer =>
        answer is String &&
            item.acceptedAnswers
                .where((entry) => entry.trim().isNotEmpty)
                .any((entry) => _normalize(entry) == _normalize(answer)),
      MistakeQuestionType.numerical => _matchesNumber(item, answer),
      MistakeQuestionType.openEnded || MistakeQuestionType.imageBased => null,
    };
  }

  static bool canSubmit(PracticeItem item, dynamic answer) {
    if (item.isSelfAssessed) return true;
    return switch (item.type) {
      MistakeQuestionType.multipleChoice => answer is int,
      MistakeQuestionType.multipleSelect =>
        answer is List && answer.isNotEmpty,
      MistakeQuestionType.shortAnswer =>
        answer is String && answer.trim().isNotEmpty,
      MistakeQuestionType.numerical =>
        answer is String && answer.trim().isNotEmpty,
      MistakeQuestionType.openEnded || MistakeQuestionType.imageBased => true,
    };
  }

  static String answerLabel(PracticeItem item, dynamic answer) {
    if (answer == null) return 'No answer';
    if (item.type == MistakeQuestionType.multipleChoice && answer is int) {
      if (answer >= 0 && answer < item.options.length) {
        return item.options[answer];
      }
      return 'Option ${answer + 1}';
    }
    if (item.type == MistakeQuestionType.multipleSelect && answer is List) {
      final labels = answer
          .whereType<int>()
          .where((index) => index >= 0 && index < item.options.length)
          .map((index) => item.options[index])
          .toList();
      return labels.isEmpty ? 'No answer' : labels.join(', ');
    }
    if (answer is List) return answer.join(', ');
    final text = answer.toString().trim();
    return text.isEmpty ? 'No answer' : text;
  }

  static bool _matchesSelection(dynamic answer, List<int> correct) {
    if (answer is! List || answer.any((entry) => entry is! int)) return false;
    final selected = answer.cast<int>().toSet();
    final expected = correct.toSet();
    return selected.length == expected.length && selected.containsAll(expected);
  }

  static bool _matchesNumber(PracticeItem item, dynamic answer) {
    final userValue = switch (answer) {
      num value => value.toDouble(),
      String value => double.tryParse(value.trim()),
      _ => null,
    };
    final target = item.numericalAnswer;
    if (userValue == null ||
        target == null ||
        !userValue.isFinite ||
        !target.isFinite) {
      return false;
    }
    // Add a tiny epsilon so values on the boundary are not rejected by
    // floating-point rounding (for example 9.8 - 9.7).
    return (userValue - target).abs() <=
        (item.numericalTolerance ?? 0.001) + 1e-9;
  }

  static String _normalize(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
}
