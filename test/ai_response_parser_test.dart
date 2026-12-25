import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mistake_log/services/ai_response_parser.dart';
import 'package:mistake_log/services/ai_service.dart';

Map<String, Object?> _analysisFields() => {
  'concept': 'Linear equations',
  'confirmedFacts': ['The question asks to solve 2x + 4 = 8.'],
  'reasoningError': 'The sign may have slipped when moving 4.',
  'likelyCauses': [
    {
      'text': 'Sign error when subtracting.',
      'evidence': 'The saved answer is 4 instead of 2.',
      'confidence': 'low',
    },
  ],
  'missingPrerequisites': ['Solving one-step equations'],
  'suggestedApproach': ['Subtract 4 from both sides.', 'Divide by 2.'],
  'reviewTopics': ['Linear equations'],
  'model': 'gemini-test',
};

String _analysisBody([Map<String, Object?>? fields]) =>
    jsonEncode({'analysis': fields ?? _analysisFields()});

Map<String, Object?> _reportFields() => {
  'summary': 'Algebra needs attention first.',
  'patterns': [
    {
      'topic': 'Algebra',
      'mistakeCount': 3,
      'evidence': 'Three saved mistakes and two misses.',
      'recommendation': 'Practice two linear equations.',
      'confidence': 'medium',
      'accuracy': 0.5,
    },
    {
      'topic': 'Geometry',
      'mistakeCount': 1,
      'evidence': 'One untried mistake.',
      'recommendation': 'Try one geometry question.',
      'confidence': 'low',
      'accuracy': null,
    },
  ],
  'model': 'gemini-test',
};

String _reportBody([Map<String, Object?>? fields]) =>
    jsonEncode({'report': fields ?? _reportFields()});

void main() {
  final now = DateTime(2026, 12, 17, 10);

  group('analysis parsing', () {
    test('parses a valid analysis and keeps the generation time', () {
      final parsed = AiResponseParser.parseAnalysis(_analysisBody(), now: now);

      expect(parsed.concept, 'Linear equations');
      expect(parsed.confirmedFacts, hasLength(1));
      expect(parsed.reasoningError, contains('sign'));
      expect(parsed.likelyCauses, hasLength(1));
      expect(parsed.likelyCauses.single.confidence, 'low');
      expect(parsed.likelyCauses.single.confidenceLabel, 'Less certain');
      expect(parsed.missingPrerequisites, hasLength(1));
      expect(parsed.suggestedApproach, hasLength(2));
      expect(parsed.reviewTopics, ['Linear equations']);
      expect(parsed.generatedAt, now);
      expect(parsed.model, 'gemini-test');
    });

    test('rejects a missing required field', () {
      final fields = _analysisFields()..remove('concept');
      expect(
        () => AiResponseParser.parseAnalysis(_analysisBody(fields)),
        throwsA(
          isA<AiException>().having(
            (error) => error.message,
            'message',
            contains('concept'),
          ),
        ),
      );
    });

    test('rejects a missing analysis envelope', () {
      expect(
        () => AiResponseParser.parseAnalysis(jsonEncode(_analysisFields())),
        throwsA(isA<AiException>()),
      );
    });

    test('rejects non-text confirmed facts and too many causes', () {
      final badFact = _analysisFields()..['confirmedFacts'] = [42];
      expect(
        () => AiResponseParser.parseAnalysis(_analysisBody(badFact)),
        throwsA(isA<AiException>()),
      );

      final manyCauses = _analysisFields()
        ..['likelyCauses'] = List.generate(
          7,
          (index) => {
            'text': 'Cause $index',
            'evidence': 'Evidence',
            'confidence': 'low',
          },
        );
      expect(
        () => AiResponseParser.parseAnalysis(_analysisBody(manyCauses)),
        throwsA(isA<AiException>()),
      );
    });

    test('rejects unknown confidence values', () {
      final fields = _analysisFields()
        ..['likelyCauses'] = [
          {'text': 'Cause', 'evidence': 'Evidence', 'confidence': 'certain'},
        ];
      expect(
        () => AiResponseParser.parseAnalysis(_analysisBody(fields)),
        throwsA(isA<AiException>()),
      );
    });

    test('requires at least one suggested approach step', () {
      final fields = _analysisFields()..['suggestedApproach'] = [];
      expect(
        () => AiResponseParser.parseAnalysis(_analysisBody(fields)),
        throwsA(isA<AiException>()),
      );
    });

    test('rejects malformed JSON and non-object payloads', () {
      expect(
        () => AiResponseParser.parseAnalysis('{not json'),
        throwsA(isA<AiException>()),
      );
      expect(
        () => AiResponseParser.parseAnalysis('[]'),
        throwsA(isA<AiException>()),
      );
    });
  });

  group('explanation parsing', () {
    test('returns trimmed explanation text', () {
      final text = AiResponseParser.parseExplanation(
        jsonEncode({'explanation': '  Step 1. Do this.  '}),
      );
      expect(text, 'Step 1. Do this.');
    });

    test('rejects empty, too long, or malformed explanations', () {
      expect(
        () =>
            AiResponseParser.parseExplanation(jsonEncode({'explanation': ' '})),
        throwsA(isA<AiException>()),
      );
      expect(
        () => AiResponseParser.parseExplanation(
          jsonEncode({'explanation': 'x' * 16001}),
        ),
        throwsA(isA<AiException>()),
      );
      expect(
        () => AiResponseParser.parseExplanation('not json'),
        throwsA(isA<AiException>()),
      );
      expect(
        () => AiResponseParser.parseExplanation(jsonEncode({'text': 'hi'})),
        throwsA(isA<AiException>()),
      );
    });
  });

  group('weakness report parsing', () {
    test('parses a valid report including null accuracy', () {
      final report = AiResponseParser.parseWeaknessReport(
        _reportBody(),
        now: now,
      );

      expect(report.summary, 'Algebra needs attention first.');
      expect(report.patterns, hasLength(2));
      expect(report.patterns.first.topic, 'Algebra');
      expect(report.patterns.first.accuracy, 0.5);
      expect(report.patterns.first.confidenceLabel, 'Likely pattern');
      expect(report.patterns.last.accuracy, isNull);
      expect(report.patterns.last.confidenceLabel, 'Early signal');
      expect(report.generatedAt, now);
      expect(report.model, 'gemini-test');
    });

    test('rejects invalid counts, accuracies, and confidence', () {
      Map<String, Object?> withPattern(Map<String, Object?> change) {
        final fields = _reportFields();
        final patterns = (fields['patterns']! as List)
            .cast<Map<String, Object?>>();
        patterns[0] = {...patterns[0], ...change};
        fields['patterns'] = patterns;
        return fields;
      }

      expect(
        () => AiResponseParser.parseWeaknessReport(
          _reportBody(withPattern({'mistakeCount': -1})),
        ),
        throwsA(isA<AiException>()),
      );
      expect(
        () => AiResponseParser.parseWeaknessReport(
          _reportBody(withPattern({'mistakeCount': 1.5})),
        ),
        throwsA(isA<AiException>()),
      );
      expect(
        () => AiResponseParser.parseWeaknessReport(
          _reportBody(withPattern({'accuracy': 1.5})),
        ),
        throwsA(isA<AiException>()),
      );
      expect(
        () => AiResponseParser.parseWeaknessReport(
          _reportBody(withPattern({'confidence': 'sure'})),
        ),
        throwsA(isA<AiException>()),
      );
      expect(
        () => AiResponseParser.parseWeaknessReport(
          jsonEncode({'summary': 'Missing patterns'}),
        ),
        throwsA(isA<AiException>()),
      );
    });

    test('rejects too many patterns', () {
      final fields = _reportFields()
        ..['patterns'] = List.generate(
          11,
          (index) => {
            'topic': 'Topic $index',
            'mistakeCount': 1,
            'evidence': 'Evidence',
            'recommendation': 'Recommendation',
            'confidence': 'low',
            'accuracy': null,
          },
        );
      expect(
        () => AiResponseParser.parseWeaknessReport(_reportBody(fields)),
        throwsA(isA<AiException>()),
      );
    });
  });
}
