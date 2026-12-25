import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/ai_models.dart';
import '../models/attempt.dart';
import '../models/mistake.dart';
import '../models/practice_item.dart';
import 'ai_response_parser.dart';

class AiException implements Exception {
  const AiException(this.message, {this.isConfigurationError = false});

  final String message;
  final bool isConfigurationError;

  @override
  String toString() => message;
}

abstract interface class AiService {
  bool get isConfigured;

  Future<MistakeAnalysis> analyzeMistake({
    required Mistake mistake,
    required String subjectName,
    List<Attempt> attempts = const [],
    bool refresh = false,
  });

  Future<String> explainMistake({
    required Mistake mistake,
    required String subjectName,
    required ExplanationStyle style,
    bool refresh = false,
  });

  Future<WeaknessReport> detectWeaknesses({
    required Map<String, Object?> context,
    bool refresh = false,
  });
}

/// Talks to a server-side proxy at `AI_PROXY_URL`.
///
/// Provider API keys never exist in this client. Prompt version `v1` tells the
/// proxy which versioned prompt set to use.
class ProxyAiService implements AiService {
  ProxyAiService({
    required this.endpoint,
    http.Client? client,
    this.authorization,
    this.apiKey,
    this.endpointProvider,
    this.authorizationProvider,
    this.authorizationAsyncProvider,
    this.apiKeyProvider,
    this.timeout = const Duration(seconds: 45),
    this.cacheTtl = const Duration(hours: 24),
    DateTime Function()? now,
  }) : _client = client ?? http.Client(),
       _now = now ?? DateTime.now;

  static const promptVersion = 'v1';
  static const configuredEndpoint = String.fromEnvironment('AI_PROXY_URL');
  static const configuredToken = String.fromEnvironment('AI_PROXY_TOKEN');

  factory ProxyAiService.fromEnvironment({
    http.Client? client,
    Duration timeout = const Duration(seconds: 45),
  }) => ProxyAiService(
    endpoint: _parseEndpoint(configuredEndpoint),
    client: client,
    authorization: configuredToken,
    timeout: timeout,
  );

  final Uri? endpoint;

  /// Optional bearer token for the proxy. With a Supabase Edge Function this
  /// is either the signed-in user's access token or the public anon key.
  final String? authorization;
  final String? apiKey;
  final Uri? Function()? endpointProvider;
  final String? Function()? authorizationProvider;
  final Future<String?> Function()? authorizationAsyncProvider;
  final String? Function()? apiKeyProvider;
  final Duration timeout;
  final Duration cacheTtl;
  final http.Client _client;
  final DateTime Function() _now;
  final Map<String, _CacheEntry> _cache = {};

  static Uri? _parseEndpoint(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null ||
        !uri.isAbsolute ||
        uri.host.isEmpty ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      return null;
    }
    if (uri.scheme == 'http' &&
        uri.host != 'localhost' &&
        uri.host != '127.0.0.1') {
      return null;
    }
    return uri;
  }

  Uri? get validEndpoint {
    final target = endpointProvider != null ? endpointProvider!() : endpoint;
    if (target == null ||
        !target.isAbsolute ||
        target.host.isEmpty ||
        (target.scheme != 'https' && target.scheme != 'http')) {
      return null;
    }
    if (target.scheme == 'http' &&
        target.host != 'localhost' &&
        target.host != '127.0.0.1') {
      return null;
    }
    return target;
  }

  @override
  bool get isConfigured => validEndpoint != null;

  @override
  Future<MistakeAnalysis> analyzeMistake({
    required Mistake mistake,
    required String subjectName,
    List<Attempt> attempts = const [],
    bool refresh = false,
  }) async {
    final payload = <String, Object?>{
      'action': 'analyze_mistake',
      'promptVersion': promptVersion,
      'context': _mistakeContext(mistake, subjectName, attempts: attempts),
    };
    final cacheKey = _cacheKey('analyze', payload);
    final cached = refresh ? null : _readCache(cacheKey);
    if (cached is MistakeAnalysis) return cached;

    final response = await _post(payload);
    final analysis = AiResponseParser.parseAnalysis(
      jsonEncode(response),
      now: _now(),
    );
    _writeCache(cacheKey, analysis);
    return analysis;
  }

  @override
  Future<String> explainMistake({
    required Mistake mistake,
    required String subjectName,
    required ExplanationStyle style,
    bool refresh = false,
  }) async {
    final payload = <String, Object?>{
      'action': 'explain_mistake',
      'promptVersion': promptVersion,
      'style': style.name,
      'context': _mistakeContext(mistake, subjectName),
    };
    final cacheKey = _cacheKey('explain', payload);
    final cached = refresh ? null : _readCache(cacheKey);
    if (cached is String) return cached;

    final response = await _post(payload);
    final explanation = AiResponseParser.parseExplanation(jsonEncode(response));
    _writeCache(cacheKey, explanation);
    return explanation;
  }

  @override
  Future<WeaknessReport> detectWeaknesses({
    required Map<String, Object?> context,
    bool refresh = false,
  }) async {
    final payload = <String, Object?>{
      'action': 'detect_weaknesses',
      'promptVersion': promptVersion,
      'context': context,
    };
    final cacheKey = _cacheKey('weakness', payload);
    final cached = refresh ? null : _readCache(cacheKey);
    if (cached is WeaknessReport) return cached;

    final response = await _post(payload);
    final report = AiResponseParser.parseWeaknessReport(
      jsonEncode(response),
      now: _now(),
    );
    _writeCache(cacheKey, report);
    return report;
  }

  void clearCache() => _cache.clear();

  Map<String, Object?> _mistakeContext(
    Mistake mistake,
    String subjectName, {
    List<Attempt> attempts = const [],
  }) {
    final attemptsSummary = <String, Object?>{
      'attempts': attempts.length,
      'correct': attempts.where((attempt) => attempt.isCorrect).length,
    };
    if (attempts.isNotEmpty) {
      final sorted = attempts.toList()
        ..sort((a, b) => a.attemptedAt.compareTo(b.attemptedAt));
      attemptsSummary['lastAttemptWasCorrect'] = sorted.last.isCorrect;
      attemptsSummary['lastAttemptedAt'] = sorted.last.attemptedAt
          .toIso8601String();
    }
    return {
      'question': mistake.displayPrompt,
      'subject': subjectName,
      'topic': mistake.displayTopic,
      'tags': mistake.tags,
      'difficulty': mistake.difficulty?.label,
      'questionType': mistake.questionType.label,
      'answerOptions': mistake.answerOptions,
      'correctAnswer': PracticeItem.fromMistake(mistake).expectedAnswerOrNull,
      'solutionExplanation': mistake.explanation,
      'studentOriginalAnswer': mistake.originalAnswer,
      'whyWrong': mistake.whyWrong,
      'notes': mistake.notes,
      'source': mistake.source,
      'attemptsSummary': attemptsSummary,
    };
  }

  String _cacheKey(String action, Map<String, Object?> payload) =>
      '$action::${jsonEncode(payload)}';

  Object? _readCache(String key) {
    final entry = _cache[key];
    if (entry == null) return null;
    if (_now().difference(entry.storedAt) > cacheTtl) {
      _cache.remove(key);
      return null;
    }
    return entry.value;
  }

  void _writeCache(String key, Object value) {
    if (_cache.length >= 100) {
      final oldest = _cache.entries.reduce(
        (a, b) => a.value.storedAt.isBefore(b.value.storedAt) ? a : b,
      );
      _cache.remove(oldest.key);
    }
    _cache[key] = _CacheEntry(value, _now());
  }

  Future<Map<String, dynamic>> _post(Map<String, Object?> payload) async {
    final target = validEndpoint;
    if (target == null) {
      throw const AiException(
        'AI is not configured. Connect your Supabase project in the app settings.',
        isConfigurationError: true,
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
              'accept': 'application/json',
              if (token.isNotEmpty) 'authorization': 'Bearer $token',
              if (keyHeader.isNotEmpty) 'apikey': keyHeader,
            },
            body: jsonEncode(payload),
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const AiException(
        'The AI request timed out. Check your connection and try again.',
      );
    } on http.ClientException {
      throw const AiException(
        'Could not reach the AI service. Check your connection and try again.',
      );
    } on Exception {
      throw const AiException(
        'Could not reach the AI service. Check your connection and try again.',
      );
    }

    final status = response.statusCode;
    String? upstreamError;
    if (status < 200 || status >= 300) {
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map &&
            decoded['error'] is String &&
            (decoded['error'] as String).trim().isNotEmpty) {
          upstreamError = (decoded['error'] as String).trim();
        }
      } on FormatException {
        // Ignore non-JSON error body.
      }
    }
    if (status == 401 || status == 403) {
      throw AiException(
        upstreamError ?? 'The AI service rejected the request. Check the proxy endpoint and its access rules.',
      );
    }
    if (status == 429) {
      throw AiException(
        upstreamError ?? 'The AI service is busy. Wait a moment and try again.',
      );
    }
    if (status < 200 || status >= 300) {
      throw AiException(
        upstreamError ??
            (status >= 500
                ? 'The AI service is unavailable right now. Please try again.'
                : 'The AI service returned HTTP $status. Please try again.'),
      );
    }
    if (response.body.trim().isEmpty) {
      throw const AiException('The AI service returned an empty response.');
    }
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) {
        throw const FormatException('Expected an object.');
      }
      return Map<String, dynamic>.from(decoded);
    } on FormatException {
      throw const AiException(
        'The AI service returned malformed JSON. Please try again.',
      );
    }
  }
}

class _CacheEntry {
  const _CacheEntry(this.value, this.storedAt);

  final Object value;
  final DateTime storedAt;
}
