class Attempt {
  const Attempt({
    required this.id,
    required this.questionId,
    required this.classId,
    required this.conceptName,
    required this.userAnswer,
    required this.isCorrect,
    required this.timeSpentSeconds,
    required this.attemptedAt,
  });

  final String id;
  final String questionId;
  final String classId;
  final String conceptName;
  final dynamic userAnswer;
  final bool isCorrect;
  final int timeSpentSeconds;
  final DateTime attemptedAt;

  Map<String, Object?> toMap() => {
    'id': id,
    'questionId': questionId,
    'classId': classId,
    'conceptName': conceptName,
    'userAnswer': userAnswer,
    'isCorrect': isCorrect,
    'timeSpentSeconds': timeSpentSeconds,
    'attemptedAt': attemptedAt.toIso8601String(),
  };

  factory Attempt.fromMap(Map<dynamic, dynamic> map) => Attempt(
    id: map['id'] as String,
    questionId: map['questionId'] as String,
    classId: map['classId'] as String,
    conceptName: map['conceptName'] as String,
    userAnswer: map['userAnswer'],
    isCorrect: map['isCorrect'] as bool,
    timeSpentSeconds: map['timeSpentSeconds'] as int,
    attemptedAt: DateTime.parse(map['attemptedAt'] as String),
  );
}
