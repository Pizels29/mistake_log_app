enum ExplanationStyle {
  simple,
  stepByStep,
  underlyingConcept,
  alternativeSolution,
  whyWrong;

  String get label => switch (this) {
    simple => 'Explain simply',
    stepByStep => 'Step by step',
    underlyingConcept => 'Underlying concept',
    alternativeSolution => 'Alternative solution',
    whyWrong => 'Why my answer was wrong',
  };

  String get shortLabel => switch (this) {
    simple => 'Simple',
    stepByStep => 'Steps',
    underlyingConcept => 'Concept',
    alternativeSolution => 'Another way',
    whyWrong => 'My mistake',
  };
}

class LikelyCause {
  const LikelyCause({
    required this.text,
    required this.evidence,
    required this.confidence,
  });

  final String text;
  final String evidence;

  /// One of `low`, `medium`, or `high`. This is always a possible explanation,
  /// never a confirmed diagnosis.
  final String confidence;

  String get confidenceLabel => switch (confidence) {
    'high' => 'More likely',
    'medium' => 'Possible',
    _ => 'Less certain',
  };

  Map<String, Object?> toMap() => {
    'text': text,
    'evidence': evidence,
    'confidence': confidence,
  };

  factory LikelyCause.fromMap(Map<dynamic, dynamic> map) => LikelyCause(
    text: map['text'] as String? ?? '',
    evidence: map['evidence'] as String? ?? '',
    confidence: map['confidence'] as String? ?? 'low',
  );
}

class MistakeAnalysis {
  const MistakeAnalysis({
    required this.concept,
    required this.confirmedFacts,
    required this.reasoningError,
    required this.likelyCauses,
    required this.missingPrerequisites,
    required this.suggestedApproach,
    required this.reviewTopics,
    required this.generatedAt,
    this.model,
  });

  final String concept;
  final List<String> confirmedFacts;
  final String reasoningError;
  final List<LikelyCause> likelyCauses;
  final List<String> missingPrerequisites;
  final List<String> suggestedApproach;
  final List<String> reviewTopics;
  final DateTime generatedAt;
  final String? model;

  Map<String, Object?> toMap() => {
    'concept': concept,
    'confirmedFacts': confirmedFacts,
    'reasoningError': reasoningError,
    'likelyCauses': [for (final cause in likelyCauses) cause.toMap()],
    'missingPrerequisites': missingPrerequisites,
    'suggestedApproach': suggestedApproach,
    'reviewTopics': reviewTopics,
    'generatedAt': generatedAt.toIso8601String(),
    'model': model,
  };

  factory MistakeAnalysis.fromMap(Map<dynamic, dynamic> map) => MistakeAnalysis(
    concept: map['concept'] as String? ?? '',
    confirmedFacts: List<String>.from(
      map['confirmedFacts'] as List? ?? const [],
    ),
    reasoningError: map['reasoningError'] as String? ?? '',
    likelyCauses: [
      for (final row in map['likelyCauses'] as List? ?? const [])
        if (row is Map) LikelyCause.fromMap(row),
    ],
    missingPrerequisites: List<String>.from(
      map['missingPrerequisites'] as List? ?? const [],
    ),
    suggestedApproach: List<String>.from(
      map['suggestedApproach'] as List? ?? const [],
    ),
    reviewTopics: List<String>.from(map['reviewTopics'] as List? ?? const []),
    generatedAt:
        DateTime.tryParse(map['generatedAt'] as String? ?? '') ??
        DateTime.now(),
    model: map['model'] as String?,
  );
}

class WeaknessPattern {
  const WeaknessPattern({
    required this.topic,
    required this.mistakeCount,
    required this.evidence,
    required this.recommendation,
    required this.confidence,
    this.accuracy,
  });

  final String topic;
  final int mistakeCount;
  final String evidence;
  final String recommendation;
  final String confidence;
  final double? accuracy;

  String get confidenceLabel => switch (confidence) {
    'high' => 'Strong pattern',
    'medium' => 'Likely pattern',
    _ => 'Early signal',
  };

  Map<String, Object?> toMap() => {
    'topic': topic,
    'mistakeCount': mistakeCount,
    'evidence': evidence,
    'recommendation': recommendation,
    'confidence': confidence,
    'accuracy': accuracy,
  };

  factory WeaknessPattern.fromMap(Map<dynamic, dynamic> map) => WeaknessPattern(
    topic: map['topic'] as String? ?? '',
    mistakeCount: (map['mistakeCount'] as num?)?.toInt() ?? 0,
    evidence: map['evidence'] as String? ?? '',
    recommendation: map['recommendation'] as String? ?? '',
    confidence: map['confidence'] as String? ?? 'low',
    accuracy: (map['accuracy'] as num?)?.toDouble(),
  );
}

class WeaknessReport {
  const WeaknessReport({
    required this.summary,
    required this.patterns,
    required this.generatedAt,
    this.model,
  });

  final String summary;
  final List<WeaknessPattern> patterns;
  final DateTime generatedAt;
  final String? model;

  Map<String, Object?> toMap() => {
    'summary': summary,
    'patterns': [for (final pattern in patterns) pattern.toMap()],
    'generatedAt': generatedAt.toIso8601String(),
    'model': model,
  };

  factory WeaknessReport.fromMap(Map<dynamic, dynamic> map) => WeaknessReport(
    summary: map['summary'] as String? ?? '',
    patterns: [
      for (final row in map['patterns'] as List? ?? const [])
        if (row is Map) WeaknessPattern.fromMap(row),
    ],
    generatedAt:
        DateTime.tryParse(map['generatedAt'] as String? ?? '') ??
        DateTime.now(),
    model: map['model'] as String?,
  );
}
