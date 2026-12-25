import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../models/question.dart';
import 'question_validator.dart';

class QuestionGenerationRequest {
  const QuestionGenerationRequest({
    required this.subject,
    required this.classId,
    required this.topic,
    required this.difficulty,
    required this.questionCount,
    required this.type,
    this.sourceQuestion,
    this.sourceCorrectAnswer,
    this.sourceStudentAnswer,
    this.sourceWhyWrong,
    this.sourceExplanation,
  });

  final String subject;
  final String classId;
  final String topic;
  final String difficulty;
  final int questionCount;
  final QuestionType type;

  /// Optional context when generating questions from a saved mistake.
  final String? sourceQuestion;
  final String? sourceCorrectAnswer;
  final String? sourceStudentAnswer;
  final String? sourceWhyWrong;
  final String? sourceExplanation;

  void validate() {
    if (subject.trim().isEmpty ||
        classId.trim().isEmpty ||
        topic.trim().isEmpty ||
        difficulty.trim().isEmpty) {
      throw ArgumentError('Subject, topic, and difficulty are required.');
    }
    if (questionCount < 1 || questionCount > 10) {
      throw ArgumentError.value(
        questionCount,
        'questionCount',
        'Must be between 1 and 10.',
      );
    }
    if (type == QuestionType.numerical) {
      throw ArgumentError(
        'Numerical questions are not supported for generation.',
      );
    }
  }

  Map<String, Object> toJson() => {
    'subject': subject.trim(),
    'classId': classId.trim(),
    'topic': topic.trim(),
    'difficulty': difficulty.trim(),
    'questionCount': questionCount,
    'questionType': type.name,
    if (_hasText(sourceQuestion)) 'sourceQuestion': sourceQuestion!.trim(),
    if (_hasText(sourceCorrectAnswer))
      'sourceCorrectAnswer': sourceCorrectAnswer!.trim(),
    if (_hasText(sourceStudentAnswer))
      'sourceStudentAnswer': sourceStudentAnswer!.trim(),
    if (_hasText(sourceWhyWrong)) 'sourceWhyWrong': sourceWhyWrong!.trim(),
    if (_hasText(sourceExplanation))
      'sourceExplanation': sourceExplanation!.trim(),
  };

  static bool _hasText(String? value) =>
      value != null && value.trim().isNotEmpty;
}

abstract interface class QuestionGenerator {
  Future<List<Question>> generate(QuestionGenerationRequest request);
}

class QuestionGenerationException implements Exception {
  const QuestionGenerationException(this.message);

  final String message;

  @override
  String toString() => message;
}

class QuestionGenerationService implements QuestionGenerator {
  QuestionGenerationService({
    required this.endpoint,
    http.Client? client,
    this.authorization,
    this.apiKey,
    this.endpointProvider,
    this.authorizationProvider,
    this.authorizationAsyncProvider,
    this.apiKeyProvider,
    this.timeout = const Duration(seconds: 30),
  }) : _client = client ?? http.Client();

  static const configuredEndpoint = String.fromEnvironment('AI_PROXY_URL');
  static const configuredToken = String.fromEnvironment('AI_PROXY_TOKEN');

  factory QuestionGenerationService.fromEnvironment({
    http.Client? client,
    Duration timeout = const Duration(seconds: 30),
  }) => QuestionGenerationService(
    endpoint: Uri.tryParse(configuredEndpoint.trim()),
    client: client,
    authorization: configuredToken,
    timeout: timeout,
  );

  final Uri? endpoint;

  /// Optional bearer token for the proxy, such as a Supabase anon key or user
  /// access token when the Edge Function gateway verifies JWTs.
  final String? authorization;
  final String? apiKey;
  final Uri? Function()? endpointProvider;
  final String? Function()? authorizationProvider;
  final Future<String?> Function()? authorizationAsyncProvider;
  final String? Function()? apiKeyProvider;
  final Duration timeout;
  final http.Client _client;

  /// True only for https URLs, or http URLs on the local machine.
  static bool isAllowedEndpoint(Uri? uri) {
    if (uri == null || !uri.isAbsolute || uri.host.isEmpty) return false;
    if (uri.scheme != 'https' && uri.scheme != 'http') return false;
    if (uri.scheme == 'http' &&
        uri.host != 'localhost' &&
        uri.host != '127.0.0.1') {
      return false;
    }
    return true;
  }

  @override
  Future<List<Question>> generate(QuestionGenerationRequest request) async {
    request.validate();
    final target = endpointProvider != null ? endpointProvider!() : endpoint;
    if (target == null || !isAllowedEndpoint(target)) {
      throw const QuestionGenerationException(
        'Question generation is not configured. Connect your Supabase project or set AI_PROXY_URL in .env.',
      );
    }

    final rawToken = authorizationAsyncProvider != null
        ? await authorizationAsyncProvider!()
        : authorizationProvider != null
        ? authorizationProvider!()
        : authorization;
    final token = rawToken?.trim() ?? '';
    final rawKey = apiKeyProvider != null ? apiKeyProvider!() : apiKey;
    final keyHeader = rawKey?.trim() ?? '';
    late final http.Response response;
    try {
      response = await _client
          .post(
            target,
            headers: {
              'content-type': 'application/json',
              if (token.isNotEmpty) 'authorization': 'Bearer $token',
              if (keyHeader.isNotEmpty) 'apikey': keyHeader,
            },
            body: jsonEncode(request.toJson()),
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const QuestionGenerationException(
        'The question-generation request timed out. Please try again.',
      );
    } on http.ClientException {
      throw const QuestionGenerationException(
        'Could not reach the question-generation proxy. Check your connection and try again.',
      );
    } on Exception {
      throw const QuestionGenerationException(
        'Could not reach the question-generation proxy. Check your connection and try again.',
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      String? upstreamError;
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map &&
            decoded['error'] is String &&
            (decoded['error'] as String).trim().isNotEmpty) {
          upstreamError = (decoded['error'] as String).trim();
        }
      } on FormatException {
        // Use HTTP status fallback below.
      }
      throw QuestionGenerationException(
        upstreamError ??
            'The question-generation proxy returned HTTP ${response.statusCode}. Please try again.',
      );
    }
    if (response.body.trim().isEmpty) {
      throw const QuestionGenerationException(
        'The question-generation proxy returned an empty response.',
      );
    }

    return QuestionGenerationResponseParser.parse(response.body, request);
  }
}

class QuestionGenerationResponseParser {
  const QuestionGenerationResponseParser._();

  static List<Question> parse(String body, QuestionGenerationRequest request) {
    request.validate();
    late final dynamic decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw const QuestionGenerationException(
        'The question-generation proxy returned malformed JSON.',
      );
    }

    if (decoded is! Map || decoded['questions'] is! List) {
      throw const QuestionGenerationException(
        'The proxy response must contain a questions array.',
      );
    }
    final rows = decoded['questions'] as List;
    if (rows.isEmpty) {
      throw const QuestionGenerationException(
        'The question-generation proxy returned no questions.',
      );
    }
    if (rows.length != request.questionCount) {
      throw QuestionGenerationException(
        'Expected ${request.questionCount} questions but received ${rows.length}.',
      );
    }

    final questions = <Question>[];
    final seenPrompts = <String>{};
    final idSuffix =
        '${DateTime.now().microsecondsSinceEpoch}-'
        '${Random.secure().nextInt(1 << 32)}';
    for (var index = 0; index < rows.length; index++) {
      final row = rows[index];
      if (row is! Map) {
        throw QuestionGenerationException(
          'Generated question ${index + 1} must be a JSON object.',
        );
      }

      final typeName = row['type'];
      if (typeName != request.type.name) {
        throw QuestionGenerationException(
          'Generated question ${index + 1} has an unexpected question type.',
        );
      }
      final prompt = row['prompt'];
      final explanation = row['explanation'];
      final difficulty = row['difficulty'];
      if (prompt is! String ||
          explanation is! String ||
          difficulty is! String ||
          difficulty.trim().toLowerCase() !=
              request.difficulty.trim().toLowerCase()) {
        throw QuestionGenerationException(
          'Generated question ${index + 1} is missing prompt, explanation, or the requested difficulty.',
        );
      }
      final rawOptions = row['options'];
      final rawTolerance = row['numericalTolerance'];
      if (rawOptions != null && rawOptions is! List) {
        throw QuestionGenerationException(
          'Generated question ${index + 1} has invalid options.',
        );
      }
      if (rawTolerance != null && rawTolerance is! num) {
        throw QuestionGenerationException(
          'Generated question ${index + 1} has invalid numerical tolerance.',
        );
      }
      if (rawOptions is List && rawOptions.any((entry) => entry is! String)) {
        throw QuestionGenerationException(
          'Generated question ${index + 1} options must be text.',
        );
      }

      final question = Question(
        id: 'generated-$idSuffix-$index',
        classId: request.classId.trim(),
        conceptName: request.topic.trim(),
        type: request.type,
        prompt: prompt,
        options: rawOptions == null ? null : List<String>.from(rawOptions),
        correctAnswer: row['correctAnswer'],
        numericalTolerance: (rawTolerance as num?)?.toDouble(),
        explanation: explanation,
        difficulty: difficulty.trim(),
      );
      try {
        QuestionValidator.validate(question);
      } on FormatException catch (error) {
        throw QuestionGenerationException(
          'Generated question ${index + 1} is invalid: ${error.message}',
        );
      }
      if (!seenPrompts.add(question.prompt.trim().toLowerCase())) {
        throw QuestionGenerationException(
          'Generated question ${index + 1} duplicates another question in the set.',
        );
      }
      questions.add(question);
    }
    return questions;
  }
}

class FakeQuestionGenerator implements QuestionGenerator {
  const FakeQuestionGenerator();

  static int _sequence = 0;

  @override
  Future<List<Question>> generate(QuestionGenerationRequest request) async {
    request.validate();
    final now = DateTime.now().microsecondsSinceEpoch;
    final batch = _sequence++;
    return [
      for (var index = 0; index < request.questionCount; index++)
        _question(request, now, batch, index),
    ];
  }

  Question _question(
    QuestionGenerationRequest request,
    int timestamp,
    int batch,
    int index,
  ) {
    final id = 'mock-$timestamp-$batch-$index';
    final classId = request.classId.trim();
    final conceptName = request.topic.trim();
    final difficulty = request.difficulty.trim();
    final prompt = 'Practice question ${index + 1} about $conceptName.';
    const explanation =
        'This sample explanation is provided by the mock generator.';

    final question = switch (request.type) {
      QuestionType.mcq => Question(
        id: id,
        classId: classId,
        conceptName: conceptName,
        type: request.type,
        prompt: prompt,
        options: const ['Correct answer', 'Distractor A', 'Distractor B'],
        correctAnswer: 0,
        explanation: explanation,
        difficulty: difficulty,
      ),
      QuestionType.multipleSelect => Question(
        id: id,
        classId: classId,
        conceptName: conceptName,
        type: request.type,
        prompt: prompt,
        options: const ['Correct answer A', 'Distractor', 'Correct answer B'],
        correctAnswer: const [0, 2],
        explanation: explanation,
        difficulty: difficulty,
      ),
      QuestionType.shortAnswer => Question(
        id: id,
        classId: classId,
        conceptName: conceptName,
        type: request.type,
        prompt: prompt,
        correctAnswer: const ['sample answer'],
        explanation: explanation,
        difficulty: difficulty,
      ),
      QuestionType.numerical => throw ArgumentError(
        'Numerical questions are not supported for generation.',
      ),
    };
    QuestionValidator.validate(question);
    return question;
  }
}
