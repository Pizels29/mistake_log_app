import 'dart:typed_data';

enum MistakeDifficulty {
  easy,
  medium,
  hard;

  String get label => switch (this) {
    easy => 'Easy',
    medium => 'Medium',
    hard => 'Hard',
  };

  static MistakeDifficulty? fromName(dynamic value) {
    if (value is! String) return null;
    for (final entry in values) {
      if (entry.name == value ||
          entry.label.toLowerCase() == value.toLowerCase()) {
        return entry;
      }
    }
    return null;
  }
}

enum MistakePriority {
  low,
  normal,
  high;

  String get label => switch (this) {
    low => 'Low',
    normal => 'Normal',
    high => 'High',
  };

  static MistakePriority fromName(dynamic value) {
    if (value is String) {
      for (final entry in values) {
        if (entry.name == value ||
            entry.label.toLowerCase() == value.toLowerCase()) {
          return entry;
        }
      }
    }
    return normal;
  }
}

enum MistakeQuestionType {
  multipleChoice,
  multipleSelect,
  shortAnswer,
  openEnded,
  numerical,
  imageBased;

  String get label => switch (this) {
    multipleChoice => 'Multiple choice',
    multipleSelect => 'Multiple select',
    shortAnswer => 'Short answer',
    openEnded => 'Open-ended',
    numerical => 'Numerical',
    imageBased => 'Image-based',
  };

  static MistakeQuestionType fromName(dynamic value) {
    if (value is String) {
      for (final entry in values) {
        if (entry.name == value) return entry;
      }
    }
    return openEnded;
  }
}

class Mistake {
  const Mistake({
    required this.id,
    required this.classId,
    required this.description,
    required this.createdAt,
    required this.reviewed,
    this.updatedAt,
    this.reviewedAt,
    this.photoBytes,
    this.tags = const [],
    this.topic = '',
    this.difficulty,
    this.priority = MistakePriority.normal,
    this.questionType = MistakeQuestionType.openEnded,
    this.answerOptions = const [],
    this.correctOptionIndexes = const [],
    this.acceptedAnswers = const [],
    this.modelAnswer,
    this.explanation,
    this.originalAnswer,
    this.whyWrong,
    this.notes,
    this.source,
    this.numericalAnswer,
    this.numericalTolerance,
    this.collectionIds = const [],
  });

  final String id;
  final String classId;

  /// The question text. Named `description` for backwards compatibility with
  /// the original Hive schema.
  final String description;
  final DateTime createdAt;
  final DateTime? updatedAt;

  /// Legacy seven-day archive flag. A reviewed mistake returns automatically.
  final bool reviewed;
  final DateTime? reviewedAt;
  final Uint8List? photoBytes;
  final List<String> tags;

  final String topic;
  final MistakeDifficulty? difficulty;
  final MistakePriority priority;
  final MistakeQuestionType questionType;
  final List<String> answerOptions;
  final List<int> correctOptionIndexes;
  final List<String> acceptedAnswers;
  final String? modelAnswer;
  final String? explanation;
  final String? originalAnswer;
  final String? whyWrong;
  final String? notes;
  final String? source;
  final double? numericalAnswer;
  final double? numericalTolerance;
  final List<String> collectionIds;

  String get displayPrompt => description.trim().isNotEmpty
      ? description.trim()
      : 'Question from image';

  String get displayTopic => topic.trim().isEmpty ? 'General' : topic.trim();

  Mistake withReview(bool value, {DateTime? at}) => Mistake(
    id: id,
    classId: classId,
    description: description,
    createdAt: createdAt,
    reviewed: value,
    updatedAt: updatedAt,
    reviewedAt: value ? at : null,
    photoBytes: photoBytes,
    tags: tags,
    topic: topic,
    difficulty: difficulty,
    priority: priority,
    questionType: questionType,
    answerOptions: answerOptions,
    correctOptionIndexes: correctOptionIndexes,
    acceptedAnswers: acceptedAnswers,
    modelAnswer: modelAnswer,
    explanation: explanation,
    originalAnswer: originalAnswer,
    whyWrong: whyWrong,
    notes: notes,
    source: source,
    numericalAnswer: numericalAnswer,
    numericalTolerance: numericalTolerance,
    collectionIds: collectionIds,
  );

  Mistake withCollectionIds(Iterable<String> ids) => Mistake(
    id: id,
    classId: classId,
    description: description,
    createdAt: createdAt,
    reviewed: reviewed,
    updatedAt: updatedAt,
    reviewedAt: reviewedAt,
    photoBytes: photoBytes,
    tags: tags,
    topic: topic,
    difficulty: difficulty,
    priority: priority,
    questionType: questionType,
    answerOptions: answerOptions,
    correctOptionIndexes: correctOptionIndexes,
    acceptedAnswers: acceptedAnswers,
    modelAnswer: modelAnswer,
    explanation: explanation,
    originalAnswer: originalAnswer,
    whyWrong: whyWrong,
    notes: notes,
    source: source,
    numericalAnswer: numericalAnswer,
    numericalTolerance: numericalTolerance,
    collectionIds: List.unmodifiable(ids.toSet()),
  );

  Mistake withUpdatedAt(DateTime value) => Mistake(
    id: id,
    classId: classId,
    description: description,
    createdAt: createdAt,
    reviewed: reviewed,
    updatedAt: value,
    reviewedAt: reviewedAt,
    photoBytes: photoBytes,
    tags: tags,
    topic: topic,
    difficulty: difficulty,
    priority: priority,
    questionType: questionType,
    answerOptions: answerOptions,
    correctOptionIndexes: correctOptionIndexes,
    acceptedAnswers: acceptedAnswers,
    modelAnswer: modelAnswer,
    explanation: explanation,
    originalAnswer: originalAnswer,
    whyWrong: whyWrong,
    notes: notes,
    source: source,
    numericalAnswer: numericalAnswer,
    numericalTolerance: numericalTolerance,
    collectionIds: collectionIds,
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'classId': classId,
    'description': description,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt?.toIso8601String(),
    'reviewed': reviewed,
    'reviewedAt': reviewedAt?.toIso8601String(),
    'photoBytes': photoBytes,
    'tags': tags,
    'topic': topic,
    'difficulty': difficulty?.name,
    'priority': priority.name,
    'questionType': questionType.name,
    'answerOptions': answerOptions,
    'correctOptionIndexes': correctOptionIndexes,
    'acceptedAnswers': acceptedAnswers,
    'modelAnswer': modelAnswer,
    'explanation': explanation,
    'originalAnswer': originalAnswer,
    'whyWrong': whyWrong,
    'notes': notes,
    'source': source,
    'numericalAnswer': numericalAnswer,
    'numericalTolerance': numericalTolerance,
    'collectionIds': collectionIds,
  };

  factory Mistake.fromMap(Map<dynamic, dynamic> map) {
    final classId =
        map['classId'] as String? ?? map['subject'] as String? ?? 'unassigned';
    final storedPhoto = map['photoBytes'];
    final storedTags = map['tags'];
    final storedOptions = map['answerOptions'];
    final storedIndexes = map['correctOptionIndexes'];
    final storedAnswers = map['acceptedAnswers'];
    final storedCollections = map['collectionIds'];
    final reviewed = map['reviewed'] as bool? ?? false;
    final reviewedAt = map['reviewedAt'] is String
        ? DateTime.tryParse(map['reviewedAt'] as String)
        : null;

    return Mistake(
      id: map['id'] as String,
      classId: classId,
      description: map['description'] as String? ?? '',
      createdAt: DateTime.parse(map['createdAt'] as String),
      updatedAt: map['updatedAt'] is String
          ? DateTime.tryParse(map['updatedAt'] as String)
          : null,
      reviewed: reviewed,
      reviewedAt: reviewedAt,
      photoBytes: storedPhoto == null
          ? null
          : storedPhoto is Uint8List
          ? storedPhoto
          : Uint8List.fromList(List<int>.from(storedPhoto as List)),
      tags: storedTags == null ? const [] : List<String>.from(storedTags),
      topic: map['topic'] as String? ?? '',
      difficulty: MistakeDifficulty.fromName(map['difficulty']),
      priority: MistakePriority.fromName(map['priority']),
      questionType: MistakeQuestionType.fromName(map['questionType']),
      answerOptions: storedOptions == null
          ? const []
          : List<String>.from(storedOptions as List),
      correctOptionIndexes: storedIndexes == null
          ? const []
          : List<int>.from(
              (storedIndexes as List).whereType<num>().map(
                (value) => value.toInt(),
              ),
            ),
      acceptedAnswers: storedAnswers == null
          ? const []
          : List<String>.from(storedAnswers as List),
      modelAnswer: map['modelAnswer'] as String?,
      explanation: map['explanation'] as String?,
      originalAnswer: map['originalAnswer'] as String?,
      whyWrong: map['whyWrong'] as String?,
      notes: map['notes'] as String?,
      source: map['source'] as String?,
      numericalAnswer: (map['numericalAnswer'] as num?)?.toDouble(),
      numericalTolerance: (map['numericalTolerance'] as num?)?.toDouble(),
      collectionIds: storedCollections == null
          ? const []
          : List<String>.from(storedCollections as List),
    );
  }
}
