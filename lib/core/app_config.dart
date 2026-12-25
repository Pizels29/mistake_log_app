import 'package:hive_flutter/hive_flutter.dart';

import 'env_file_stub.dart' if (dart.library.io) 'env_file_io.dart';

/// Resolves Supabase and AI proxy settings from `--dart-define` /
/// `--dart-define-from-file=.env`, optional local `.env` on desktop IO, and
/// optional runtime overrides stored in Hive settings.
class AppConfig {
  const AppConfig({
    required this.supabaseUrl,
    required this.supabaseAnonKey,
    required this.aiProxyUrl,
    required this.aiProxyToken,
    required this.aiGenerationMode,
  });

  static const _envSupabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://wfxlnhojcdolmwijsjnh.supabase.co',
  );
  static const _envSupabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_8f_db2GW1oXR0KxiWp0H2w_euJOZ_z3',
  );
  static const _envAiProxyUrl = String.fromEnvironment('AI_PROXY_URL');
  static const _envAiProxyToken = String.fromEnvironment('AI_PROXY_TOKEN');
  static const _envAiMode = String.fromEnvironment(
    'AI_GENERATION_MODE',
    defaultValue: '',
  );

  final String supabaseUrl;
  final String supabaseAnonKey;
  final String aiProxyUrl;
  final String aiProxyToken;
  final String aiGenerationMode;

  Uri? get validSupabaseUri => _parseAllowedUri(supabaseUrl);
  Uri? get validAiProxyUri => _parseAllowedUri(aiProxyUrl);

  bool get isSupabaseConfigured =>
      validSupabaseUri != null && supabaseAnonKey.trim().isNotEmpty;

  bool get isAiConfigured => validAiProxyUri != null;

  static AppConfig resolve({
    Box<dynamic>? settingsBox,
    bool readDotEnv = true,
  }) {
    final dotEnv = readDotEnv ? loadLocalDotEnv() : const <String, String>{};

    String pick(String settingKey, String compiled, String envName) {
      final override = settingsBox?.get(settingKey);
      if (override is String && override.trim().isNotEmpty) {
        return _clean(override);
      }
      if (compiled.trim().isNotEmpty) {
        return _clean(compiled);
      }
      final fromFile = dotEnv[envName];
      if (fromFile != null && fromFile.trim().isNotEmpty) {
        return _clean(fromFile);
      }
      return '';
    }

    var supabaseUrl = pick(
      'config.supabaseUrl',
      _envSupabaseUrl,
      'SUPABASE_URL',
    );
    while (supabaseUrl.endsWith('/')) {
      supabaseUrl = supabaseUrl.substring(0, supabaseUrl.length - 1);
    }
    final supabaseAnonKey = pick(
      'config.supabaseAnonKey',
      _envSupabaseAnonKey,
      'SUPABASE_ANON_KEY',
    );
    var aiProxyUrl = pick('config.aiProxyUrl', _envAiProxyUrl, 'AI_PROXY_URL');
    if (aiProxyUrl.isEmpty && supabaseUrl.isNotEmpty) {
      aiProxyUrl = '$supabaseUrl/functions/v1/ai';
    }
    var aiProxyToken = pick(
      'config.aiProxyToken',
      _envAiProxyToken,
      'AI_PROXY_TOKEN',
    );
    if (aiProxyToken.isEmpty && supabaseAnonKey.isNotEmpty) {
      aiProxyToken = supabaseAnonKey;
    }

    final rawMode = _envAiMode.trim().isNotEmpty
        ? _clean(_envAiMode)
        : (dotEnv['AI_GENERATION_MODE']?.trim().isNotEmpty == true
              ? _clean(dotEnv['AI_GENERATION_MODE']!)
              : 'proxy');

    return AppConfig(
      supabaseUrl: supabaseUrl,
      supabaseAnonKey: supabaseAnonKey,
      aiProxyUrl: aiProxyUrl,
      aiProxyToken: aiProxyToken,
      aiGenerationMode: rawMode,
    );
  }

  static String _clean(String raw) {
    var value = raw.trim();
    if (value.length >= 2 &&
        ((value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'")))) {
      value = value.substring(1, value.length - 1).trim();
    }
    return value;
  }

  static Uri? _parseAllowedUri(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.isAbsolute || uri.host.isEmpty) return null;
    if (uri.scheme != 'https' && uri.scheme != 'http') return null;
    if (uri.scheme == 'http' &&
        uri.host != 'localhost' &&
        uri.host != '127.0.0.1') {
      return null;
    }
    return uri;
  }
}
