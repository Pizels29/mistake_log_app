import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mistake_log/models/ai_models.dart';
import 'package:mistake_log/models/attempt.dart';
import 'package:mistake_log/models/mistake.dart';
import 'package:mistake_log/models/question.dart';
import 'package:mistake_log/services/ai_service.dart';
import 'package:mistake_log/services/question_generation_service.dart';

Mistake _mistake({int? correctIndex = 0}) => Mistake(
  id: 'mistake-1',
  classId: 'mathematics',
  description: 'Solve 2x + 4 = 8.',
  createdAt: DateTime(2026, 12, 1),
  reviewed: false,
  topic: 'Algebra',
  questionType: MistakeQuestionType.multipleChoice,
  answerOptions: const ['2', '4', '6'],
  correctOptionIndexes: [?correctIndex],
  explanation: 'Subtract 4, then divide by 2.',
  originalAnswer: '4',
  whyWrong: 'I divided before subtracting.',
  tags: const ['procedural'],
);

String _header(http.BaseRequest request, String name) {
  for (final entry in request.headers.entries) {
    if (entry.key.toLowerCase() == name.toLowerCase()) return entry.value;
  }
  return '';
}

Map<String, Object?> _analysisResponse() => {
  'analysis': {
    'concept': 'Linear equations',
    'confirmedFacts': ['The question asks to solve 2x + 4 = 8.'],
    'reasoningError': 'The order of operations slipped.',
    'likelyCauses': [
      {
        'text': 'Divided before subtracting.',
        'evidence': 'The original answer is 4.',
        'confidence': 'medium',
      },
    ],
    'missingPrerequisites': ['Inverse operations'],
    'suggestedApproach': ['Subtract 4 from both sides.', 'Divide by 2.'],
    'reviewTopics': ['Linear equations'],
    'model': 'test-model',
  },
};

void main() {
  final endpoint = Uri.parse('https://example.supabase.co/functions/v1/ai');

  test('unconfigured service rejects requests with a clear message', () async {
    final service = ProxyAiService(endpoint: null);
    expect(service.isConfigured, isFalse);
    await expectLater(
      service.analyzeMistake(mistake: _mistake(), subjectName: 'Mathematics'),
      throwsA(
        isA<AiException>().having(
          (error) => error.isConfigurationError,
          'isConfigurationError',
          isTrue,
        ),
      ),
    );
  });

  test('rejects insecure non-local proxy endpoints', () {
    final service = ProxyAiService(
      endpoint: Uri.parse('http://example.com/ai'),
      client: MockClient((_) async => http.Response('{}', 200)),
    );
    expect(service.isConfigured, isFalse);
  });

  test(
    'analyze sends the action, prompt version, context, and auth header',
    () async {
      late Map<String, dynamic> body;
      var calls = 0;
      final now = DateTime(2026, 12, 17, 10);
      final service = ProxyAiService(
        endpoint: endpoint,
        authorization: 'anon-key',
        authorizationAsyncProvider: () async => 'fresh-session-token',
        now: () => now,
        client: MockClient((request) async {
          calls++;
          expect(request.method, 'POST');
          expect(
            _header(request, 'authorization'),
            'Bearer fresh-session-token',
          );
          expect(
            _header(request, 'content-type'),
            contains('application/json'),
          );
          body = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(jsonEncode(_analysisResponse()), 200);
        }),
      );

      final attempts = [
        Attempt(
          id: 'a1',
          questionId: 'mistake-1',
          classId: 'mathematics',
          conceptName: 'Algebra',
          userAnswer: '4',
          isCorrect: false,
          timeSpentSeconds: 20,
          attemptedAt: DateTime(2026, 12, 16),
        ),
      ];
      final analysis = await service.analyzeMistake(
        mistake: _mistake(),
        subjectName: 'Mathematics',
        attempts: attempts,
      );

      expect(calls, 1);
      expect(body['action'], 'analyze_mistake');
      expect(body['promptVersion'], 'v1');
      final context = body['context'] as Map<String, dynamic>;
      expect(context['question'], 'Solve 2x + 4 = 8.');
      expect(context['subject'], 'Mathematics');
      expect(context['topic'], 'Algebra');
      expect(context['correctAnswer'], '2');
      expect(context['studentOriginalAnswer'], '4');
      expect(context['whyWrong'], 'I divided before subtracting.');
      expect(context['answerOptions'], ['2', '4', '6']);
      final summary = context['attemptsSummary'] as Map<String, dynamic>;
      expect(summary['attempts'], 1);
      expect(summary['correct'], 0);
      expect(summary['lastAttemptWasCorrect'], isFalse);
      expect(analysis.concept, 'Linear equations');
      expect(analysis.likelyCauses.single.confidence, 'medium');
      expect(analysis.generatedAt, now);

      // The second call is served from the in-memory cache.
      await service.analyzeMistake(
        mistake: _mistake(),
        subjectName: 'Mathematics',
        attempts: attempts,
      );
      expect(calls, 1);

      service.clearCache();
      await service.analyzeMistake(
        mistake: _mistake(),
        subjectName: 'Mathematics',
        attempts: attempts,
      );
      expect(calls, 2);

      // Explicit refresh skips the cached response.
      await service.analyzeMistake(
        mistake: _mistake(),
        subjectName: 'Mathematics',
        attempts: attempts,
        refresh: true,
      );
      expect(calls, 3);
    },
  );

  test('sends a null correct answer when the mistake has none saved', () async {
    late Map<String, dynamic> body;
    final service = ProxyAiService(
      endpoint: endpoint,
      client: MockClient((request) async {
        body = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({'explanation': 'Start by moving the constant.'}),
          200,
        );
      }),
    );

    await service.explainMistake(
      mistake: _mistake(correctIndex: null),
      subjectName: 'Mathematics',
      style: ExplanationStyle.simple,
    );

    final context = body['context'] as Map<String, dynamic>;
    expect(context.containsKey('correctAnswer'), isTrue);
    expect(context['correctAnswer'], isNull);
  });

  test('explain sends the style and parses plain text', () async {
    late Map<String, dynamic> body;
    final service = ProxyAiService(
      endpoint: endpoint,
      client: MockClient((request) async {
        body = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({'explanation': '1. Subtract 4.\n2. Divide by 2.'}),
          200,
        );
      }),
    );

    final text = await service.explainMistake(
      mistake: _mistake(),
      subjectName: 'Mathematics',
      style: ExplanationStyle.stepByStep,
    );

    expect(body['action'], 'explain_mistake');
    expect(body['promptVersion'], 'v1');
    expect(body['style'], 'stepByStep');
    expect((body['context'] as Map)['question'], 'Solve 2x + 4 = 8.');
    expect(text, startsWith('1. Subtract 4.'));
  });

  test('detect weaknesses sends the context and parses patterns', () async {
    late Map<String, dynamic> body;
    final service = ProxyAiService(
      endpoint: endpoint,
      client: MockClient((request) async {
        body = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'report': {
              'summary': 'Algebra needs attention.',
              'patterns': [
                {
                  'topic': 'Algebra',
                  'mistakeCount': 2,
                  'evidence': 'Two saved mistakes.',
                  'recommendation': 'Practice linear equations.',
                  'confidence': 'low',
                  'accuracy': null,
                },
              ],
              'model': 'test-model',
            },
          }),
          200,
        );
      }),
    );

    final report = await service.detectWeaknesses(
      context: {
        'totalMistakes': 2,
        'weakestTopics': ['Algebra'],
      },
    );

    expect(body['action'], 'detect_weaknesses');
    expect(body['context'], {
      'totalMistakes': 2,
      'weakestTopics': ['Algebra'],
    });
    expect(report.summary, 'Algebra needs attention.');
    expect(report.patterns.single.topic, 'Algebra');
    expect(report.patterns.single.accuracy, isNull);
  });

  test('maps HTTP failures to clear errors', () async {
    Future<AiException> failWith(int status, String body) async {
      final service = ProxyAiService(
        endpoint: endpoint,
        client: MockClient((_) async => http.Response(body, status)),
      );
      try {
        await service.explainMistake(
          mistake: _mistake(),
          subjectName: 'Mathematics',
          style: ExplanationStyle.simple,
        );
      } on AiException catch (error) {
        return error;
      }
      fail('Expected an AiException for status $status');
    }

    expect((await failWith(401, '{}')).message, contains('rejected'));
    expect((await failWith(429, '{}')).message, contains('busy'));
    expect((await failWith(500, '{}')).message, contains('unavailable'));
    expect((await failWith(404, '{}')).message, contains('HTTP 404'));
    expect(
      (await failWith(200, 'not json')).message,
      contains('malformed JSON'),
    );
    expect(
      (await failWith(200, jsonEncode({'explanation': ''}))).message,
      contains('invalid explanation'),
    );
  });

  test('times out slow requests', () async {
    final service = ProxyAiService(
      endpoint: endpoint,
      timeout: const Duration(milliseconds: 20),
      client: MockClient((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return http.Response('{}', 200);
      }),
    );

    await expectLater(
      service.explainMistake(
        mistake: _mistake(),
        subjectName: 'Mathematics',
        style: ExplanationStyle.simple,
      ),
      throwsA(
        isA<AiException>().having(
          (error) => error.message,
          'message',
          contains('timed out'),
        ),
      ),
    );
  });

  test(
    'question generation sends source context and optional bearer token',
    () async {
      late Map<String, dynamic> body;
      late String authorization;
      final service = QuestionGenerationService(
        endpoint: endpoint,
        authorization: 'anon-key',
        client: MockClient((request) async {
          authorization = _header(request, 'authorization');
          body = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'questions': [
                {
                  'type': 'shortAnswer',
                  'prompt': 'What is the first step to solve 3x + 2 = 11?',
                  'correctAnswer': ['subtract 2 from both sides', 'subtract 2'],
                  'explanation': 'Undo the addition first.',
                  'difficulty': 'Medium',
                },
              ],
            }),
            200,
          );
        }),
      );

      final questions = await service.generate(
        const QuestionGenerationRequest(
          subject: 'Mathematics',
          classId: 'mathematics',
          topic: 'Linear equations',
          difficulty: 'Medium',
          questionCount: 1,
          type: QuestionType.shortAnswer,
          sourceQuestion: 'Solve 2x + 4 = 8.',
          sourceCorrectAnswer: '2',
          sourceStudentAnswer: '4',
          sourceWhyWrong: 'Divided first.',
          sourceExplanation: 'Subtract, then divide.',
        ),
      );

      expect(authorization, 'Bearer anon-key');
      expect(body['subject'], 'Mathematics');
      expect(body['classId'], 'mathematics');
      expect(body['topic'], 'Linear equations');
      expect(body['difficulty'], 'Medium');
      expect(body['questionCount'], 1);
      expect(body['questionType'], 'shortAnswer');
      expect(body['sourceQuestion'], 'Solve 2x + 4 = 8.');
      expect(body['sourceCorrectAnswer'], '2');
      expect(body['sourceStudentAnswer'], '4');
      expect(body['sourceWhyWrong'], 'Divided first.');
      expect(body['sourceExplanation'], 'Subtract, then divide.');
      expect(questions.single.prompt, startsWith('What is the first step'));
      expect(questions.single.correctAnswer, [
        'subtract 2 from both sides',
        'subtract 2',
      ]);
      expect(questions.single.difficulty, 'Medium');
    },
  );

  test('question generation rejects insecure non-local endpoints', () async {
    final service = QuestionGenerationService(
      endpoint: Uri.parse('http://example.com/ai'),
      client: MockClient((_) async => http.Response('{}', 200)),
    );

    await expectLater(
      service.generate(
        const QuestionGenerationRequest(
          subject: 'Mathematics',
          classId: 'mathematics',
          topic: 'Algebra',
          difficulty: 'Medium',
          questionCount: 1,
          type: QuestionType.mcq,
        ),
      ),
      throwsA(isA<QuestionGenerationException>()),
    );
  });
}
