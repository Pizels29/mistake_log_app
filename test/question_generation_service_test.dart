import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mistake_log/models/question.dart';
import 'package:mistake_log/services/question_generation_service.dart';

void main() {
  test('parses valid responses for all generated question types', () {
    for (final type in [
      QuestionType.mcq,
      QuestionType.multipleSelect,
      QuestionType.shortAnswer,
    ]) {
      final request = _request(type: type);
      final parsed = QuestionGenerationResponseParser.parse(
        jsonEncode({
          'questions': [_responseQuestion(type)],
        }),
        request,
      );

      expect(parsed, hasLength(1));
      expect(parsed.single.classId, 'physics');
      expect(parsed.single.conceptName, 'Kinematics');
      expect(parsed.single.type, type);
      expect(parsed.single.difficulty, 'Medium');
    }
  });

  test('rejects malformed, empty, mismatched, and invalid questions', () {
    final request = _request();
    for (final body in [
      '{invalid',
      '{}',
      '{"questions":[]}',
      jsonEncode({
        'questions': [
          _responseQuestion(QuestionType.mcq)..['correctAnswer'] = 9,
        ],
      }),
      jsonEncode({
        'questions': [_responseQuestion(QuestionType.shortAnswer)],
      }),
      jsonEncode({
        'questions': [
          _responseQuestion(QuestionType.mcq)..['difficulty'] = 'Hard',
        ],
      }),
      jsonEncode({
        'questions': [
          _responseQuestion(QuestionType.mcq)..['numericalTolerance'] = 0.1,
        ],
      }),
    ]) {
      expect(
        () => QuestionGenerationResponseParser.parse(body, request),
        throwsA(isA<QuestionGenerationException>()),
      );
    }

    expect(
      () => QuestionGenerationResponseParser.parse(
        jsonEncode({
          'questions': [_responseQuestion(QuestionType.mcq)],
        }),
        _request(questionCount: 2),
      ),
      throwsA(isA<QuestionGenerationException>()),
    );

    expect(
      () => QuestionGenerationResponseParser.parse(
        jsonEncode({
          'questions': [
            _responseQuestion(QuestionType.mcq),
            _responseQuestion(QuestionType.mcq),
          ],
        }),
        _request(questionCount: 2),
      ),
      throwsA(isA<QuestionGenerationException>()),
    );
  });

  test(
    'posts configuration to proxy and returns validated questions',
    () async {
      var requestedUri = Uri();
      var requestBody = <String, dynamic>{};
      String? requestAuthorization;
      final client = MockClient((request) async {
        requestedUri = request.url;
        requestAuthorization = request.headers['authorization'];
        requestBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'questions': [_responseQuestion(QuestionType.mcq)],
          }),
          200,
        );
      });
      final service = QuestionGenerationService(
        endpoint: Uri.parse('https://proxy.example/generate'),
        authorizationAsyncProvider: () async => 'fresh-session-token',
        client: client,
      );

      final questions = await service.generate(_request());

      expect(requestedUri.path, '/generate');
      expect(requestAuthorization, 'Bearer fresh-session-token');
      expect(requestBody['subject'], 'Physics');
      expect(requestBody['classId'], 'physics');
      expect(requestBody['topic'], 'Kinematics');
      expect(requestBody['questionCount'], 1);
      expect(questions.single.prompt, 'A sample prompt.');
      client.close();
    },
  );

  test(
    'reports missing proxy configuration, HTTP errors, and timeouts',
    () async {
      final request = _request();
      await expectLater(
        QuestionGenerationService(endpoint: null).generate(request),
        throwsA(isA<QuestionGenerationException>()),
      );

      final failedClient = MockClient(
        (_) async => http.Response('service unavailable', 503),
      );
      await expectLater(
        QuestionGenerationService(
          endpoint: Uri.parse('https://proxy.example/generate'),
          client: failedClient,
        ).generate(request),
        throwsA(isA<QuestionGenerationException>()),
      );
      failedClient.close();

      final pending = Completer<http.Response>();
      final delayedClient = MockClient((_) => pending.future);
      await expectLater(
        QuestionGenerationService(
          endpoint: Uri.parse('https://proxy.example/generate'),
          client: delayedClient,
          timeout: const Duration(milliseconds: 1),
        ).generate(request),
        throwsA(
          isA<QuestionGenerationException>().having(
            (error) => error.message,
            'message',
            contains('timed out'),
          ),
        ),
      );
      delayedClient.close();
      expect(
        () => QuestionGenerationService(
          endpoint: Uri.parse('https://proxy.example/generate'),
          client: MockClient(
            (_) async => throw const SocketException('offline'),
          ),
        ).generate(request),
        throwsA(isA<QuestionGenerationException>()),
      );
      expect(
        () => QuestionGenerationService(
          endpoint: Uri.parse('https://proxy.example/generate'),
          client: MockClient((_) async => http.Response('   ', 200)),
        ).generate(request),
        throwsA(isA<QuestionGenerationException>()),
      );
    },
  );

  test(
    'fake generator supports all requested formats with unique IDs',
    () async {
      const generator = FakeQuestionGenerator();
      for (final type in [
        QuestionType.mcq,
        QuestionType.multipleSelect,
        QuestionType.shortAnswer,
      ]) {
        final firstBatch = await generator.generate(
          _request(type: type, questionCount: 2),
        );
        final secondBatch = await generator.generate(
          _request(type: type, questionCount: 2),
        );
        expect(firstBatch, hasLength(2));
        expect(firstBatch.map((question) => question.type), everyElement(type));
        final allIds = {
          ...firstBatch.map((question) => question.id),
          ...secondBatch.map((question) => question.id),
        };
        expect(allIds, hasLength(4));
      }

      expect(
        () => generator.generate(_request(type: QuestionType.numerical)),
        throwsArgumentError,
      );
      expect(
        () => generator.generate(_request(questionCount: 0)),
        throwsArgumentError,
      );
    },
  );
}

QuestionGenerationRequest _request({
  QuestionType type = QuestionType.mcq,
  int questionCount = 1,
}) => QuestionGenerationRequest(
  subject: 'Physics',
  classId: 'physics',
  topic: 'Kinematics',
  difficulty: 'Medium',
  questionCount: questionCount,
  type: type,
);

Map<String, Object?> _responseQuestion(QuestionType type) => {
  'type': type.name,
  'prompt': 'A sample prompt.',
  'options': switch (type) {
    QuestionType.mcq => ['A', 'B'],
    QuestionType.multipleSelect => ['A', 'B', 'C'],
    QuestionType.shortAnswer || QuestionType.numerical => null,
  },
  'correctAnswer': switch (type) {
    QuestionType.mcq => 0,
    QuestionType.multipleSelect => [0, 2],
    QuestionType.shortAnswer => ['sample answer'],
    QuestionType.numerical => 0,
  },
  'explanation': 'A sample explanation.',
  'difficulty': 'Medium',
};
