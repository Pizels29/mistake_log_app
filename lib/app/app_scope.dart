import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:hive_flutter/hive_flutter.dart';

import '../data/ai_analysis_store.dart';
import '../data/daily_mistake_widget.dart';
import '../data/mistake_store.dart';
import '../data/practice_store.dart';
import '../domain/practice_queue.dart';
import '../models/practice_item.dart';
import '../services/ai_service.dart';
import '../services/question_generation_service.dart';
import '../services/supabase_sync_service.dart';

/// A request from another screen to pre-fill the Practice tab.
class PracticeRequest {
  const PracticeRequest({
    required this.nonce,
    this.mode,
    this.subjectId,
    this.topic,
  });

  final int nonce;
  final PracticeMode? mode;
  final String? subjectId;
  final String? topic;
}

ThemeMode themeModeFromName(dynamic value) => switch (value) {
  'light' => ThemeMode.light,
  'system' => ThemeMode.system,
  _ => ThemeMode.dark,
};

/// Shared dependencies for the whole app. This keeps stores, services and the
/// saved theme in one place without a state-management package.
class AppServices {
  AppServices({
    required this.mistakeStore,
    required this.practiceStore,
    required this.analysisStore,
    required this.aiService,
    required this.questionGenerator,
    this.supabaseSync,
    this.settingsBox,
    ThemeMode initialThemeMode = ThemeMode.dark,
  }) : themeMode = ValueNotifier<ThemeMode>(initialThemeMode);

  final MistakeStore mistakeStore;
  final PracticeStore practiceStore;
  final AiAnalysisStore analysisStore;
  final AiService aiService;
  final QuestionGenerator questionGenerator;
  final SupabaseSyncService? supabaseSync;
  final Box? settingsBox;
  final ValueNotifier<ThemeMode> themeMode;

  /// Every practiceable item: saved mistakes plus generated questions.
  List<PracticeItem> get practiceItems => [
    ...mistakeStore.all.map(PracticeItem.fromMistake),
    ...practiceStore.questions.map(PracticeItem.fromQuestion),
  ];

  Future<void> setThemeMode(ThemeMode mode) async {
    themeMode.value = mode;
    try {
      await settingsBox?.put('themeMode', mode.name);
    } catch (error) {
      debugPrint('Theme preference could not be saved: $error');
    }
  }

  /// Pushes active mistakes to the mobile home-screen widget. This is a no-op
  /// on web, desktop, and in tests.
  Future<void> syncDailyWidget() async {
    if (kIsWeb) return;
    if (defaultTargetPlatform != TargetPlatform.iOS &&
        defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    try {
      await DailyMistakeWidget.sync(mistakeStore.all, {
        for (final entry in mistakeStore.classes) entry.id: entry.name,
      });
    } on MissingPluginException {
      // The home-screen widget plugin is unavailable in this environment.
      return;
    }
  }
}

class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.services, required super.child});

  final AppServices services;

  static AppServices of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'No AppScope found above this widget.');
    return scope!.services;
  }

  static AppServices? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()?.services;

  @override
  bool updateShouldNotify(AppScope oldWidget) => oldWidget.services != services;
}
