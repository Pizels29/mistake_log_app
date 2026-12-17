import 'dart:typed_data';

import 'mistake.dart';
import 'question.dart';

enum PracticeItemSource { mistake, question }

class PracticeItem {
  const PracticeItem({
    required this.id,
    required this.subjectId,
    required this.topic,
    required this.prompt,
    required this.type,
    this.options = const [],
    this.correctOptionIndexes = const [],
    this.acceptedAnswers = const [],
    this.numericalAnswer,
    this.numericalTolerance,
    this.modelAnswer,
    this.explanation = '',
    this.difficulty,
    this.userPriority,
    this.imageBytes,
    this.source = PracticeItemSource.mistake,
    this.archived = false,
  });

  final String id;
  final String subjectId;
  final String topic;
  final String prompt;
  final MistakeQuestionType type;
  final List<String> options;
  final List<int> correctOptionIndexes;
  final List<String> acceptedAnswers;
  final double? numericalAnswer;
  final double? numericalTolerance;
  final String? modelAnswer;
  final String explanation;
  final MistakeDifficulty? difficulty;
  final MistakePriority? userPriority;
  final Uint8List? imageBytes;
  final PracticeItemSource source;
  final bool archived;

  bool get isImageBased =>
      imageBytes != null || type == MistakeQuestionType.imageBased;

  /// True when no reliable automatic answer exists and the student must compare
  /// their response with the model answer.
  bool get isSelfAssessed {
    return switch (type) {
      MistakeQuestionType.openEnded || MistakeQuestionType.imageBased => true,
      MistakeQuestionType.multipleChoice =>
        options.length < 2 ||
            correctOptionIndexes.length != 1 ||
            correctOptionIndexes.first < 0 ||
            correctOptionIndexes.first >= options.length ||
            options[correctOptionIndexes.first].trim().isEmpty,
      MistakeQuestionType.multipleSelect =>
        options.length < 2 ||
            correctOptionIndexes.isEmpty ||
            correctOptionIndexes.any(
              (index) => index < 0 || index >= options.length,
            ) ||
            correctOptionIndexes.any((index) => options[index].trim().isEmpty),
      MistakeQuestionType.shortAnswer =>
        acceptedAnswers.where((answer) => answer.trim().isNotEmpty).isEmpty,
      MistakeQuestionType.numerical =>
        numericalAnswer == null || !numericalAnswer!.isFinite,
    };
  }

  String get displayTopic => topic.trim().isEmpty ? 'General' : topic.trim();

  String get displayPrompt =>
      prompt.trim().isNotEmpty ? prompt.trim() : 'Question from image';

  List<int> get sortedCorrectIndexes {
    final valid =
        correctOptionIndexes
            .where((index) => index >= 0 && index < options.length)
            .toSet()
            .toList()
          ..sort();
    return valid;
  }

  /// The saved expected answer, or null when the mistake has none yet.
  String? get expectedAnswerOrNull {
    final custom = modelAnswer?.trim();
    if (type == MistakeQuestionType.openEnded ||
        type == MistakeQuestionType.imageBased) {
      return custom != null && custom.isNotEmpty ? custom : null;
    }
    if (type == MistakeQuestionType.shortAnswer) {
      final answers = acceptedAnswers
          .map((answer) => answer.trim())
          .where((answer) => answer.isNotEmpty)
          .toList();
      if (answers.isNotEmpty) return answers.join(' or ');
    }
    if (type == MistakeQuestionType.numerical && numericalAnswer != null) {
      return _formatNumber(numericalAnswer!);
    }
    final indexes = sortedCorrectIndexes;
    if (indexes.isNotEmpty) {
      final values = indexes
          .where((index) => options[index].trim().isNotEmpty)
          .map((index) => options[index].trim())
          .toList();
      if (values.isNotEmpty) return values.join('; ');
    }
    return custom != null && custom.isNotEmpty ? custom : null;
  }

  String get expectedAnswerText {
    final answer = expectedAnswerOrNull;
    if (answer != null) return answer;
    if (type == MistakeQuestionType.openEnded ||
        type == MistakeQuestionType.imageBased) {
      return 'No model answer saved yet.';
    }
    return 'No expected answer saved yet.';
  }

  factory PracticeItem.fromMistake(Mistake mistake) => PracticeItem(
    id: mistake.id,
    subjectId: mistake.classId,
    topic: mistake.displayTopic,
    prompt: mistake.displayPrompt,
    type: mistake.questionType,
    options: List.unmodifiable(mistake.answerOptions),
    correctOptionIndexes: List.unmodifiable(mistake.correctOptionIndexes),
    acceptedAnswers: List.unmodifiable(mistake.acceptedAnswers),
    numericalAnswer: mistake.numericalAnswer,
    numericalTolerance: mistake.numericalTolerance,
    modelAnswer: mistake.modelAnswer,
    explanation: mistake.explanation?.trim() ?? '',
    difficulty: mistake.difficulty,
    userPriority: mistake.priority,
    imageBytes: mistake.photoBytes,
    source: PracticeItemSource.mistake,
    archived: mistake.reviewed,
  );

  factory PracticeItem.fromQuestion(Question question) {
    final type = switch (question.type) {
      QuestionType.mcq => MistakeQuestionType.multipleChoice,
      QuestionType.multipleSelect => MistakeQuestionType.multipleSelect,
      QuestionType.shortAnswer => MistakeQuestionType.shortAnswer,
      QuestionType.numerical => MistakeQuestionType.numerical,
    };
    final answer = question.correctAnswer;
    final indexes = <int>[];
    if (question.type == QuestionType.mcq && answer is int) {
      indexes.add(answer);
    } else if (question.type == QuestionType.multipleSelect && answer is List) {
      indexes.addAll(answer.whereType<int>());
    }
    final accepted = question.type == QuestionType.shortAnswer && answer is List
        ? answer.whereType<String>().toList()
        : const <String>[];

    return PracticeItem(
      id: question.id,
      subjectId: question.classId,
      topic: question.conceptName,
      prompt: question.prompt,
      type: type,
      options: List.unmodifiable(question.options ?? const []),
      correctOptionIndexes: List.unmodifiable(indexes),
      acceptedAnswers: List.unmodifiable(accepted),
      numericalAnswer: question.type == QuestionType.numerical && answer is num
          ? answer.toDouble()
          : null,
      numericalTolerance: question.numericalTolerance,
      explanation: question.explanation,
      difficulty: MistakeDifficulty.fromName(question.difficulty),
      source: PracticeItemSource.question,
    );
  }

  static String _formatNumber(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toString();
  }
}
