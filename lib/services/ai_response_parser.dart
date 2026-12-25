import 'dart:convert';

import '../models/ai_models.dart';
import 'ai_service.dart';

class AiResponseParser {
  const AiResponseParser._();

  static MistakeAnalysis parseAnalysis(String body, {DateTime? now}) {
    final raw = _decodeObject(body, 'analysis');
    final concept = _requiredText(raw, 'concept', maxLength: 240);
    final reasoningError = _requiredText(
      raw,
      'reasoningError',
      maxLength: 2000,
    );
    final confirmedFacts = _textList(
      raw['confirmedFacts'],
      'confirmedFacts',
      minItems: 0,
      maxItems: 10,
    );
    final likelyCauses = _parseCauses(raw['likelyCauses']);
    final prerequisites = _textList(
      raw['missingPrerequisites'],
      'missingPrerequisites',
      minItems: 0,
      maxItems: 10,
    );
    final approach = _textList(
      raw['suggestedApproach'],
      'suggestedApproach',
      minItems: 1,
      maxItems: 10,
    );
    final reviewTopics = _textList(
      raw['reviewTopics'],
      'reviewTopics',
      minItems: 0,
      maxItems: 10,
    );
    final model = raw['model'];
    return MistakeAnalysis(
      concept: concept,
      confirmedFacts: confirmedFacts,
      reasoningError: reasoningError,
      likelyCauses: likelyCauses,
      missingPrerequisites: prerequisites,
      suggestedApproach: approach,
      reviewTopics: reviewTopics,
      generatedAt: now ?? DateTime.now(),
      model: model is String && model.trim().isNotEmpty ? model.trim() : null,
    );
  }

  static String parseExplanation(String body) {
    final decoded = _decode(body);
    final raw = decoded['explanation'];
    if (raw is! String || raw.trim().isEmpty) {
      throw const AiException(
        'The AI returned an invalid explanation. Please try again.',
      );
    }
    final text = raw.trim();
    if (text.length > 16000) {
      throw const AiException(
        'The AI explanation was too long to display. Please try again.',
      );
    }
    return text;
  }

  static WeaknessReport parseWeaknessReport(String body, {DateTime? now}) {
    final raw = _decodeObject(body, 'report');
    final summary = _requiredText(raw, 'summary', maxLength: 2000);
    final patternRows = raw['patterns'];
    if (patternRows is! List || patternRows.length > 10) {
      throw const AiException(
        'The AI returned an invalid weakness report. Please try again.',
      );
    }
    final patterns = <WeaknessPattern>[];
    for (var index = 0; index < patternRows.length; index++) {
      final row = patternRows[index];
      if (row is! Map) {
        throw AiException('The AI weakness pattern ${index + 1} is not valid.');
      }
      final topic = _requiredText(row, 'topic', maxLength: 200);
      final evidence = _requiredText(row, 'evidence', maxLength: 1200);
      final recommendation = _requiredText(
        row,
        'recommendation',
        maxLength: 1200,
      );
      final count = row['mistakeCount'];
      if (count is! num || count < 0 || count != count.roundToDouble()) {
        throw AiException(
          'The AI weakness pattern ${index + 1} has an invalid mistake count.',
        );
      }
      final confidence = _confidence(
        row['confidence'],
        'weakness pattern ${index + 1}',
      );
      final accuracyValue = row['accuracy'];
      double? accuracy;
      if (accuracyValue != null) {
        if (accuracyValue is! num ||
            !accuracyValue.isFinite ||
            accuracyValue < 0 ||
            accuracyValue > 1) {
          throw AiException(
            'The AI weakness pattern ${index + 1} has an invalid accuracy.',
          );
        }
        accuracy = accuracyValue.toDouble();
      }
      patterns.add(
        WeaknessPattern(
          topic: topic,
          mistakeCount: count.toInt(),
          evidence: evidence,
          recommendation: recommendation,
          confidence: confidence,
          accuracy: accuracy,
        ),
      );
    }
    final model = raw['model'];
    return WeaknessReport(
      summary: summary,
      patterns: List.unmodifiable(patterns),
      generatedAt: now ?? DateTime.now(),
      model: model is String && model.trim().isNotEmpty ? model.trim() : null,
    );
  }

  static List<LikelyCause> _parseCauses(dynamic value) {
    if (value is! List || value.length > 6) {
      throw const AiException(
        'The AI returned invalid possible explanations. Please try again.',
      );
    }
    final causes = <LikelyCause>[];
    for (var index = 0; index < value.length; index++) {
      final row = value[index];
      if (row is! Map) {
        throw AiException(
          'The AI possible explanation ${index + 1} is not valid.',
        );
      }
      causes.add(
        LikelyCause(
          text: _requiredText(row, 'text', maxLength: 1200),
          evidence: _requiredText(row, 'evidence', maxLength: 1200),
          confidence: _confidence(
            row['confidence'],
            'possible explanation ${index + 1}',
          ),
        ),
      );
    }
    return List.unmodifiable(causes);
  }

  static String _confidence(dynamic value, String field) {
    if (value is! String) {
      throw AiException('The AI returned an invalid confidence for $field.');
    }
    final normalized = value.trim().toLowerCase();
    if (normalized != 'low' && normalized != 'medium' && normalized != 'high') {
      throw AiException('The AI returned an invalid confidence for $field.');
    }
    return normalized;
  }

  static String _requiredText(
    Map<dynamic, dynamic> map,
    String field, {
    required int maxLength,
  }) {
    final value = map[field];
    if (value is! String || value.trim().isEmpty) {
      throw AiException('The AI response is missing required field "$field".');
    }
    final text = value.trim();
    if (text.length > maxLength) {
      throw AiException('The AI response field "$field" is too long.');
    }
    return text;
  }

  static List<String> _textList(
    dynamic value,
    String field, {
    required int minItems,
    required int maxItems,
  }) {
    if (value is! List || value.length < minItems || value.length > maxItems) {
      throw AiException('The AI response has an invalid "$field" list.');
    }
    final result = <String>[];
    for (final entry in value) {
      if (entry is! String ||
          entry.trim().isEmpty ||
          entry.trim().length > 1200) {
        throw AiException('The AI response has an invalid item in "$field".');
      }
      result.add(entry.trim());
    }
    return List.unmodifiable(result);
  }

  static Map<String, dynamic> _decodeObject(String body, String key) {
    final decoded = _decode(body);
    final raw = decoded[key];
    if (raw is! Map) {
      throw AiException('The AI response is missing the "$key" object.');
    }
    return Map<String, dynamic>.from(raw);
  }

  static Map<String, dynamic> _decode(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) {
        throw const FormatException('Expected a JSON object.');
      }
      return Map<String, dynamic>.from(decoded);
    } on FormatException {
      throw const AiException(
        'The AI service returned malformed JSON. Please try again.',
      );
    }
  }
}
