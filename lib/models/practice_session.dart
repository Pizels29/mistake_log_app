class PracticeSession {
  const PracticeSession({
    required this.id,
    required this.startedAt,
    required this.completedAt,
    required this.mode,
    required this.questionIds,
    required this.answeredCount,
    required this.correctCount,
    this.subjectId,
    this.updatedAt,
  });

  final String id;
  final DateTime startedAt;
  final DateTime completedAt;
  final String mode;
  final String? subjectId;
  final List<String> questionIds;
  final int answeredCount;
  final int correctCount;
  final DateTime? updatedAt;

  Map<String, Object?> toMap() => {
    'id': id,
    'startedAt': startedAt.toIso8601String(),
    'completedAt': completedAt.toIso8601String(),
    'mode': mode,
    'subjectId': subjectId,
    'questionIds': questionIds,
    'answeredCount': answeredCount,
    'correctCount': correctCount,
    'updatedAt': updatedAt?.toIso8601String(),
  };

  factory PracticeSession.fromMap(Map<dynamic, dynamic> map) => PracticeSession(
    id: map['id'] as String,
    startedAt: DateTime.parse(map['startedAt'] as String),
    completedAt: DateTime.parse(map['completedAt'] as String),
    mode: map['mode'] as String? ?? 'due',
    subjectId: map['subjectId'] as String?,
    questionIds: List<String>.from(map['questionIds'] as List? ?? const []),
    answeredCount: (map['answeredCount'] as num?)?.toInt() ?? 0,
    correctCount: (map['correctCount'] as num?)?.toInt() ?? 0,
    updatedAt: map['updatedAt'] is String
        ? DateTime.tryParse(map['updatedAt'] as String)
        : null,
  );
}
