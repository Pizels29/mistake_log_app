enum QuestionType { mcq, multipleSelect, numerical, shortAnswer }

class Question {
  const Question({
    required this.id,
    required this.classId,
    required this.conceptName,
    required this.type,
    required this.prompt,
    this.options,
    required this.correctAnswer,
    this.numericalTolerance,
    required this.explanation,
    this.difficulty,
    this.updatedAt,
  });

  final String id;
  final String classId;
  final String conceptName;
  final QuestionType type;
  final String prompt;
  final List<String>? options;
  final dynamic correctAnswer;
  final double? numericalTolerance;
  final String explanation;
  final String? difficulty;
  final DateTime? updatedAt;

  Map<String, Object?> toMap() => {
    'id': id,
    'classId': classId,
    'conceptName': conceptName,
    'type': type.name,
    'prompt': prompt,
    'options': options,
    'correctAnswer': correctAnswer,
    'numericalTolerance': numericalTolerance,
    'explanation': explanation,
    'difficulty': difficulty,
    'updatedAt': updatedAt?.toIso8601String(),
  };

  factory Question.fromMap(Map<dynamic, dynamic> map) {
    final typeName = map['type'] as String;
    final type = QuestionType.values.firstWhere(
      (entry) => entry.name == typeName,
    );
    final storedOptions = map['options'];

    return Question(
      id: map['id'] as String,
      classId: map['classId'] as String,
      conceptName: map['conceptName'] as String,
      type: type,
      prompt: map['prompt'] as String,
      options: storedOptions == null
          ? null
          : List<String>.from(storedOptions as List),
      correctAnswer: map['correctAnswer'],
      numericalTolerance: (map['numericalTolerance'] as num?)?.toDouble(),
      explanation: map['explanation'] as String,
      difficulty: map['difficulty'] as String?,
      updatedAt: map['updatedAt'] is String
          ? DateTime.tryParse(map['updatedAt'] as String)
          : null,
    );
  }

  Question withUpdatedAt(DateTime value) => Question(
    id: id,
    classId: classId,
    conceptName: conceptName,
    type: type,
    prompt: prompt,
    options: options,
    correctAnswer: correctAnswer,
    numericalTolerance: numericalTolerance,
    explanation: explanation,
    difficulty: difficulty,
    updatedAt: value,
  );
}
