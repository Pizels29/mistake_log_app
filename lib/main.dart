import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'app/app_scope.dart';
import 'app/app_theme.dart';
import 'app/home_shell.dart';
import 'core/app_config.dart';
import 'data/ai_analysis_store.dart';
import 'data/mistake_store.dart';
import 'data/practice_store.dart';
import 'features/cloud/cloud_account_sheet.dart';
import 'services/ai_service.dart';
import 'services/question_generation_service.dart';
import 'services/supabase_sync_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();

  final box = await Hive.openBox<Map>('mistakes');
  final classesBox = await Hive.openBox<Map>('classes');
  final collectionsBox = await Hive.openBox<Map>('collections');
  final questionsBox = await Hive.openBox<Map>('questions');
  final attemptsBox = await Hive.openBox<Map>('attempts');
  final sessionsBox = await Hive.openBox<Map>('sessions');
  final analysesBox = await Hive.openBox<Map>('ai_analyses');
  final settingsBox = await Hive.openBox<dynamic>('settings');

  final store = MistakeStore(box, classesBox, collectionsBox: collectionsBox);
  final practiceStore = PracticeStore(
    questionsBox,
    attemptsBox,
    sessionsBox: sessionsBox,
  );
  final analysisStore = AiAnalysisStore(analysesBox);

  await store.initialize();
  await practiceStore.initialize();
  await store.refreshDueReviews();

  final config = AppConfig.resolve(settingsBox: settingsBox);
  final supabaseSync = SupabaseSyncService(
    initialConfig: config,
    mistakeStore: store,
    practiceStore: practiceStore,
    analysisStore: analysisStore,
    settingsBox: settingsBox,
  );

  final aiService = ProxyAiService(
    endpoint: supabaseSync.aiEndpoint,
    authorization: supabaseSync.aiBearerToken,
    apiKey: supabaseSync.supabaseAnonKey,
    endpointProvider: () => supabaseSync.aiEndpoint,
    authorizationProvider: () => supabaseSync.aiBearerToken,
    authorizationAsyncProvider: supabaseSync.getFreshAiBearerToken,
    apiKeyProvider: () => supabaseSync.supabaseAnonKey,
  );

  final services = AppServices(
    mistakeStore: store,
    practiceStore: practiceStore,
    analysisStore: analysisStore,
    aiService: aiService,
    questionGenerator: _createQuestionGenerator(config, supabaseSync),
    supabaseSync: supabaseSync,
    settingsBox: settingsBox,
    initialThemeMode: themeModeFromName(settingsBox.get('themeMode')),
  );

  runApp(MistakeLogApp(services: services));
}

QuestionGenerator _createQuestionGenerator(
  AppConfig config,
  SupabaseSyncService supabaseSync,
) {
  return switch (config.aiGenerationMode) {
    'mock' => const FakeQuestionGenerator(),
    'proxy' => QuestionGenerationService(
      endpoint: supabaseSync.aiEndpoint,
      authorization: supabaseSync.aiBearerToken,
      apiKey: supabaseSync.supabaseAnonKey,
      endpointProvider: () => supabaseSync.aiEndpoint,
      authorizationProvider: () => supabaseSync.aiBearerToken,
      authorizationAsyncProvider: supabaseSync.getFreshAiBearerToken,
      apiKeyProvider: () => supabaseSync.supabaseAnonKey,
    ),
    _ => throw StateError(
      'AI_GENERATION_MODE must be either "proxy" or "mock".',
    ),
  };
}

class MistakeLogApp extends StatelessWidget {
  const MistakeLogApp({super.key, required this.services});

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: services.themeMode,
      builder: (context, mode, _) => MaterialApp(
        title: 'Mistake Log',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: mode,
        home: AppScope(
          services: services,
          child: _AppHome(services: services),
        ),
      ),
    );
  }
}

class _AppHome extends StatelessWidget {
  const _AppHome({required this.services});

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    final syncService = services.supabaseSync;
    if (syncService == null) return HomeShell(services: services);
    return AnimatedBuilder(
      animation: syncService,
      builder: (context, _) => syncService.isReadyForApp
          ? HomeShell(services: services)
          : CloudAccountSheet(syncService: syncService, requireSignIn: true),
    );
  }
}
