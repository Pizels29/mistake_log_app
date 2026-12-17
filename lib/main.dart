import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'app/app_scope.dart';
import 'app/app_theme.dart';
import 'app/home_shell.dart';
import 'data/ai_analysis_store.dart';
import 'data/mistake_store.dart';
import 'data/practice_store.dart';
import 'services/ai_service.dart';
import 'services/question_generation_service.dart';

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

  final store = MistakeStore(
    box,
    classesBox,
    collectionsBox: collectionsBox,
  );
  final practiceStore = PracticeStore(
    questionsBox,
    attemptsBox,
    sessionsBox: sessionsBox,
  );
  final analysisStore = AiAnalysisStore(analysesBox);

  await store.initialize();
  await practiceStore.initialize();
  await store.refreshDueReviews();

  final services = AppServices(
    mistakeStore: store,
    practiceStore: practiceStore,
    analysisStore: analysisStore,
    aiService: ProxyAiService.fromEnvironment(),
    questionGenerator: _createQuestionGenerator(),
    settingsBox: settingsBox,
    initialThemeMode: themeModeFromName(settingsBox.get('themeMode')),
  );

  runApp(MistakeLogApp(services: services));
}

QuestionGenerator _createQuestionGenerator() {
  const mode = String.fromEnvironment(
    'AI_GENERATION_MODE',
    defaultValue: 'proxy',
  );
  return switch (mode) {
    'mock' => const FakeQuestionGenerator(),
    'proxy' => QuestionGenerationService.fromEnvironment(),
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
          child: HomeShell(services: services),
        ),
      ),
    );
  }
}
