import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mistake_log/core/app_config.dart';
import 'package:mistake_log/data/ai_analysis_store.dart';
import 'package:mistake_log/data/mistake_store.dart';
import 'package:mistake_log/data/practice_store.dart';
import 'package:mistake_log/models/ai_models.dart';
import 'package:mistake_log/models/attempt.dart';
import 'package:mistake_log/models/mistake.dart';
import 'package:mistake_log/models/question.dart';
import 'package:mistake_log/services/supabase_sync_service.dart';

void main() {
  late Directory hiveDir;
  var counter = 0;

  setUpAll(() async {
    hiveDir = await Directory.systemTemp.createTemp('supabase-sync-test-');
    Hive.init(hiveDir.path);
  });

  tearDownAll(() async {
    try {
      await hiveDir.delete(recursive: true);
    } catch (_) {}
  });

  test('AppConfig derives AI proxy settings from Supabase settings', () async {
    final settings = await Hive.openBox<dynamic>('settings_${++counter}');
    await settings.put(
      'config.supabaseUrl',
      '"https://example-ref.supabase.co/"',
    );
    await settings.put('config.supabaseAnonKey', "'anon-jwt-token'");

    final config = AppConfig.resolve(settingsBox: settings, readDotEnv: false);
    expect(config.supabaseUrl, 'https://example-ref.supabase.co');
    expect(config.supabaseAnonKey, 'anon-jwt-token');
    expect(
      config.aiProxyUrl,
      'https://example-ref.supabase.co/functions/v1/ai',
    );
    expect(config.aiProxyToken, 'anon-jwt-token');
    expect(config.isSupabaseConfigured, isTrue);
    expect(config.isAiConfigured, isTrue);
  });

  test('AppConfig includes Mistake Log Supabase defaults for every device', () {
    final config = AppConfig.resolve(readDotEnv: false);

    expect(config.supabaseUrl, 'https://wfxlnhojcdolmwijsjnh.supabase.co');
    expect(
      config.supabaseAnonKey,
      'sb_publishable_8f_db2GW1oXR0KxiWp0H2w_euJOZ_z3',
    );
    expect(config.aiProxyUrl, '${config.supabaseUrl}/functions/v1/ai');
    expect(config.isSupabaseConfigured, isTrue);
    expect(config.isAiConfigured, isTrue);
  });

  test('sign-up sends users to the email verification success page', () async {
    final suffix = ++counter;
    final settingsBox = await Hive.openBox<dynamic>('settings_$suffix');
    final mistakeStore = MistakeStore(
      await Hive.openBox<Map>('mistakes_$suffix'),
      await Hive.openBox<Map>('classes_$suffix'),
    );
    final practiceStore = PracticeStore(
      await Hive.openBox<Map>('questions_$suffix'),
      await Hive.openBox<Map>('attempts_$suffix'),
    );
    final analysisStore = AiAnalysisStore(
      await Hive.openBox<Map>('analyses_$suffix'),
    );

    final client = MockClient((request) async {
      expect(request.url.path, '/auth/v1/signup');
      expect(
        request.url.queryParameters['redirect_to'],
        'https://wfxlnhojcdolmwijsjnh.supabase.co/functions/v1/auth-verified',
      );
      return http.Response('{}', 200);
    });
    final service = SupabaseSyncService(
      initialConfig: AppConfig.resolve(readDotEnv: false),
      mistakeStore: mistakeStore,
      practiceStore: practiceStore,
      analysisStore: analysisStore,
      settingsBox: settingsBox,
      client: client,
    );

    final result = await service.signUp(
      email: 'student@example.com',
      password: 'password123',
    );

    expect(result.signedIn, isFalse);
    service.dispose();
    client.close();
  });

  test('SupabaseSyncService signs in, merges remote and local entities, and signs out', () async {
    final suffix = ++counter;
    final mistakesBox = await Hive.openBox<Map>('mistakes_$suffix');
    final classesBox = await Hive.openBox<Map>('classes_$suffix');
    final collectionsBox = await Hive.openBox<Map>('collections_$suffix');
    final questionsBox = await Hive.openBox<Map>('questions_$suffix');
    final attemptsBox = await Hive.openBox<Map>('attempts_$suffix');
    final sessionsBox = await Hive.openBox<Map>('sessions_$suffix');
    final analysesBox = await Hive.openBox<Map>('analyses_$suffix');
    final settingsBox = await Hive.openBox<dynamic>('settings_$suffix');

    final mistakeStore = MistakeStore(
      mistakesBox,
      classesBox,
      collectionsBox: collectionsBox,
    );
    final practiceStore = PracticeStore(
      questionsBox,
      attemptsBox,
      sessionsBox: sessionsBox,
    );
    final analysisStore = AiAnalysisStore(analysesBox);

    await mistakeStore.initialize();
    await practiceStore.initialize();

    // Seed local items before sign-in so sync pushes them upstream.
    await mistakeStore.add(
      Mistake(
        id: 'local-mistake-1',
        classId: 'mathematics',
        description: 'Differentiate x^2.',
        createdAt: DateTime.utc(2026, 12, 20, 12),
        reviewed: false,
        topic: 'Calculus',
      ),
    );
    await practiceStore.saveQuestion(
      const Question(
        id: 'local-q-1',
        classId: 'mathematics',
        conceptName: 'Calculus',
        type: QuestionType.mcq,
        prompt: 'Derivative of 3x?',
        options: ['3', 'x'],
        correctAnswer: 0,
        explanation: 'Power rule.',
        difficulty: 'Easy',
      ),
    );
    await practiceStore.saveAttempt(
      Attempt(
        id: 'local-attempt-1',
        questionId: 'local-mistake-1',
        classId: 'mathematics',
        conceptName: 'Calculus',
        userAnswer: '2x',
        isCorrect: true,
        timeSpentSeconds: 8,
        attemptedAt: DateTime.utc(2026, 12, 20, 12, 5),
        source: 'mistake',
        selfAssessed: true,
      ),
    );
    await analysisStore.saveAnalysis(
      'local-mistake-1',
      MistakeAnalysis(
        concept: 'Power rule',
        confirmedFacts: const ['Prompt asks for derivative of x^2.'],
        reasoningError: 'Forgot exponent multiplier.',
        likelyCauses: const [],
        missingPrerequisites: const [],
        suggestedApproach: const ['Bring exponent down and subtract 1.'],
        reviewTopics: const ['Derivatives'],
        generatedAt: DateTime.utc(2026, 12, 20, 12, 10),
        model: 'gemini-3.5-flash',
      ),
    );

    final tables = <String, List<Map<String, dynamic>>>{
      'subjects': [
        {
          'id': 'uuid-math',
          'user_id': 'user-123',
          'client_id': 'mathematics',
          'name': 'Mathematics',
        },
        {
          'id': 'uuid-physics',
          'user_id': 'user-123',
          'client_id': 'physics',
          'name': 'Physics',
        },
      ],
      'collections': [],
      'mistakes': [
        {
          'id': 'uuid-remote-m1',
          'user_id': 'user-123',
          'client_id': 'remote-mistake-1',
          'subject_id': 'uuid-physics',
          'question': 'State Newton second law.',
          'topic': 'Dynamics',
          'priority': 'normal',
          'question_type': 'openEnded',
          'answer_options': <String>[],
          'correct_option_indexes': <int>[],
          'accepted_answers': <String>[],
          'tags': <String>['laws'],
          'archived': false,
          'created_at': '2026-12-19T10:00:00Z',
        },
      ],
      'mistake_collections': [],
      'questions': [],
      'practice_sessions': [],
      'attempts': [],
      'ai_analyses': [],
    };

    var uuidSeq = 0;

    final mockClient = MockClient((request) async {
      final path = request.url.path;

      if (path == '/auth/v1/token' && request.method == 'POST') {
        expect(request.headers['apikey'], 'anon-key');
        expect(request.headers.containsKey('authorization'), isFalse);
        return http.Response(
          jsonEncode({
            'access_token': 'user-jwt-abc',
            'refresh_token': 'refresh-xyz',
            'expires_in': 3600,
            'user': {'id': 'user-123', 'email': 'student@example.com'},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }

      if (path == '/auth/v1/logout' && request.method == 'POST') {
        return http.Response('', 204);
      }

      if (path.startsWith('/rest/v1/')) {
        final table = path.substring('/rest/v1/'.length);
        final rows = tables.putIfAbsent(table, () => []);

        if (request.method == 'GET') {
          return http.Response(
            jsonEncode(rows),
            200,
            headers: {'content-type': 'application/json'},
          );
        }

        if (request.method == 'POST') {
          final decoded = jsonDecode(request.body);
          if (decoded is List) {
            final inserted = <Map<String, dynamic>>[];
            for (final entry in decoded) {
              final map = Map<String, dynamic>.from(entry as Map);
              map['id'] ??= 'uuid-gen-${++uuidSeq}';
              rows.add(map);
              inserted.add(map);
            }
            return http.Response(
              jsonEncode(inserted),
              201,
              headers: {'content-type': 'application/json'},
            );
          }
          final map = Map<String, dynamic>.from(decoded as Map);
          map['id'] ??= 'uuid-gen-${++uuidSeq}';
          rows.add(map);
          return http.Response(
            jsonEncode([map]),
            201,
            headers: {'content-type': 'application/json'},
          );
        }

        if (request.method == 'PATCH') {
          final decoded = Map<String, dynamic>.from(
            jsonDecode(request.body) as Map,
          );
          final id = request.url.queryParameters['id']?.substring(3);
          final target = rows.where((row) => row['id'] == id);
          if (target.isNotEmpty) target.first.addAll(decoded);
          return http.Response(
            jsonEncode([decoded]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }

        if (request.method == 'DELETE') {
          return http.Response('[]', 200);
        }
      }

      return http.Response('Not found: $path', 404);
    });

    final syncService = SupabaseSyncService(
      initialConfig: const AppConfig(
        supabaseUrl: 'https://test-project.supabase.co',
        supabaseAnonKey: 'anon-key',
        aiProxyUrl: 'https://test-project.supabase.co/functions/v1/ai',
        aiProxyToken: 'anon-key',
        aiGenerationMode: 'proxy',
      ),
      mistakeStore: mistakeStore,
      practiceStore: practiceStore,
      analysisStore: analysisStore,
      settingsBox: settingsBox,
      client: mockClient,
    );

    expect(syncService.isAuthenticated, isFalse);
    expect(syncService.isReadyForApp, isFalse);
    expect(syncService.aiBearerToken, 'anon-key');

    await syncService.signIn(
      email: 'student@example.com',
      password: 'secret-password',
    );

    expect(syncService.isAuthenticated, isTrue);
    expect(syncService.userEmail, 'student@example.com');
    expect(syncService.aiBearerToken, 'user-jwt-abc');
    expect(syncService.isReadyForApp, isTrue);
    expect(syncService.lastSyncedAt, isNotNull);

    // Remote mistake was pulled into local Hive store.
    expect(mistakeStore.all.any((m) => m.id == 'remote-mistake-1'), isTrue);

    // Local mistake, question, attempt, and AI analysis were pushed upstream.
    expect(
      tables['mistakes']!.any((r) => r['client_id'] == 'local-mistake-1'),
      isTrue,
    );
    expect(
      tables['questions']!.any((r) => r['client_id'] == 'local-q-1'),
      isTrue,
    );
    expect(
      tables['attempts']!.any((r) => r['client_id'] == 'local-attempt-1'),
      isTrue,
    );
    expect(tables['ai_analyses'], hasLength(1));

    await syncService.signOut();
    expect(syncService.isAuthenticated, isFalse);
    expect(syncService.isReadyForApp, isFalse);
    expect(syncService.aiBearerToken, 'anon-key');

    await settingsBox.put('supabase.localDataOwner', 'another-account');
    await expectLater(
      syncService.signIn(
        email: 'student@example.com',
        password: 'secret-password',
      ),
      throwsA(isA<SupabaseSyncException>()),
    );
    expect(syncService.isAuthenticated, isFalse);

    syncService.dispose();
  });

  test('deletions sync to the cloud and to other devices instead of being re-pulled', () async {
    final tables = <String, List<Map<String, dynamic>>>{};
    var uuidSeq = 0;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path == '/auth/v1/token') {
        return http.Response(
          jsonEncode({
            'access_token': 'jwt',
            'refresh_token': 'refresh',
            'expires_in': 3600,
            'user': {'id': 'user-1', 'email': 'a@b.co'},
          }),
          200,
        );
      }
      if (path.startsWith('/rest/v1/')) {
        final rows = tables.putIfAbsent(
          path.substring('/rest/v1/'.length),
          () => [],
        );
        switch (request.method) {
          case 'GET':
            return http.Response(jsonEncode(rows), 200);
          case 'POST':
            final decoded = jsonDecode(request.body);
            final inserted = <Map<String, dynamic>>[
              for (final entry in decoded is List ? decoded : [decoded])
                {...Map<String, dynamic>.from(entry as Map)},
            ];
            for (final map in inserted) {
              map['id'] ??= 'uuid-${++uuidSeq}';
              rows.add(map);
            }
            return http.Response(jsonEncode(inserted), 201);
          case 'DELETE':
            final id = request.url.queryParameters['id']?.substring(3);
            rows.removeWhere((row) => row['id'] == id);
            return http.Response('', 204);
          case 'PATCH':
            final id = request.url.queryParameters['id']?.substring(3);
            final patch = Map<String, dynamic>.from(
              jsonDecode(request.body) as Map,
            );
            final target = rows.where((row) => row['id'] == id);
            if (target.isNotEmpty) target.first.addAll(patch);
            return http.Response('[]', 200);
        }
        return http.Response('[]', 200);
      }
      return http.Response('Not found: $path', 404);
    });

    Future<(SupabaseSyncService, MistakeStore, PracticeStore)>
    createDevice() async {
      final suffix = ++counter;
      final mistakeStore = MistakeStore(
        await Hive.openBox<Map>('mistakes_$suffix'),
        await Hive.openBox<Map>('classes_$suffix'),
      );
      final practiceStore = PracticeStore(
        await Hive.openBox<Map>('questions_$suffix'),
        await Hive.openBox<Map>('attempts_$suffix'),
      );
      await mistakeStore.initialize();
      await practiceStore.initialize();
      final service = SupabaseSyncService(
        initialConfig: const AppConfig(
          supabaseUrl: 'https://test-project.supabase.co',
          supabaseAnonKey: 'anon-key',
          aiProxyUrl: '',
          aiProxyToken: '',
          aiGenerationMode: 'proxy',
        ),
        mistakeStore: mistakeStore,
        practiceStore: practiceStore,
        analysisStore: AiAnalysisStore(
          await Hive.openBox<Map>('analyses_$suffix'),
        ),
        settingsBox: await Hive.openBox<dynamic>('settings_$suffix'),
        client: client,
      );
      return (service, mistakeStore, practiceStore);
    }

    final (phone, phoneMistakes, phoneQuestions) = await createDevice();
    final (mac, macMistakes, macQuestions) = await createDevice();

    await phoneQuestions.saveQuestion(
      const Question(
        id: 'q-1',
        classId: 'mathematics',
        conceptName: 'Calculus',
        type: QuestionType.mcq,
        prompt: 'Derivative of 3x?',
        options: ['3', 'x'],
        correctAnswer: 0,
        explanation: 'Power rule.',
        difficulty: 'Easy',
      ),
    );
    await phoneMistakes.add(
      Mistake(
        id: 'm-1',
        classId: 'mathematics',
        description: 'Differentiate x^2.',
        createdAt: DateTime.utc(2026, 12, 20),
        reviewed: false,
      ),
    );

    await phone.signIn(email: 'a@b.co', password: 'secret-password');
    await mac.signIn(email: 'a@b.co', password: 'secret-password');
    expect(macQuestions.questions.map((q) => q.id), contains('q-1'));
    expect(macMistakes.all.map((m) => m.id), contains('m-1'));

    final phoneMistake = phoneMistakes.all.single;
    await phoneMistakes.add(
      Mistake(
        id: phoneMistake.id,
        classId: phoneMistake.classId,
        description: 'Edited on phone',
        createdAt: phoneMistake.createdAt,
        reviewed: phoneMistake.reviewed,
        reviewedAt: phoneMistake.reviewedAt,
        topic: phoneMistake.topic,
      ),
    );
    await phone.syncNow();
    await mac.syncNow();
    expect(macMistakes.all.single.description, 'Edited on phone');

    // Delete on the phone: removed from the cloud, not pulled back.
    await phoneQuestions.deleteQuestion('q-1');
    await phoneMistakes.deleteMistake('m-1');
    await phone.syncNow();
    expect(tables['questions'], isEmpty);
    expect(tables['mistakes'], isEmpty);
    expect(phoneQuestions.questions, isEmpty);

    // The Mac removes its copy instead of re-uploading it.
    await mac.syncNow();
    expect(macQuestions.questions, isEmpty);
    expect(macMistakes.all.where((m) => m.id == 'm-1'), isEmpty);
    expect(tables['questions'], isEmpty);
    expect(tables['mistakes'], isEmpty);

    // And the phone stays clean on subsequent syncs.
    await phone.syncNow();
    expect(phoneQuestions.questions, isEmpty);

    phone.dispose();
    mac.dispose();
  });
}
