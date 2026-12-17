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
    this.sessionId,
    this.source = 'question',
    this.selfAssessed = false,
  });

  final String id;
  final String questionId;
  final String classId;
  final String conceptName;
  final dynamic userAnswer;
  final bool isCorrect;
  final int timeSpentSeconds;
  final DateTime attemptedAt;
  final String? sessionId;

  /// `mistake` for library entries, `question` for the generated bank.
  final String source;
  final bool selfAssessed;

  Map<String, Object?> toMap() => {
    'id': id,
    'questionId': questionId,
    'classId': classId,
    'conceptName': conceptName,
    'userAnswer': userAnswer,
    'isCorrect': isCorrect,
    'timeSpentSeconds': timeSpentSeconds,
    'attemptedAt': attemptedAt.toIso8601String(),
    'sessionId': sessionId,
    'source': source,
    'selfAssessed': selfAssessed,
  };

  factory Attempt.fromMap(Map<dynamic, dynamic> map) => Attempt(
    id: map['id'] as String,
    questionId: map['questionId'] as String,
    classId: map['classId'] as String? ?? 'unassigned',
    conceptName: map['conceptName'] as String? ?? 'General',
    userAnswer: map['userAnswer'],
    isCorrect: map['isCorrect'] as bool,
    timeSpentSeconds: (map['timeSpentSeconds'] as num?)?.toInt() ?? 0,
    attemptedAt: DateTime.parse(map['attemptedAt'] as String),
    sessionId: map['sessionId'] as String?,
    source: map['source'] as String? ?? 'question',
    selfAssessed: map['selfAssessed'] as bool? ?? false,
  );
}
