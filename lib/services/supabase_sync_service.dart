import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;

import '../core/app_config.dart';
import '../data/ai_analysis_store.dart';
import '../data/mistake_store.dart';
import '../data/practice_store.dart';
import '../models/ai_models.dart';
import '../models/attempt.dart';
import '../models/collection.dart';
import '../models/mistake.dart';
import '../models/mistake_class.dart';
import '../models/practice_session.dart';
import '../models/question.dart';

class SupabaseSyncException implements Exception {
  const SupabaseSyncException(this.message);

  final String message;

  @override
  String toString() => message;
}

class SignUpResult {
  const SignUpResult({required this.signedIn, required this.message});

  final bool signedIn;
  final String message;
}

/// Handles Supabase configuration, email/password authentication via GoTrue,
/// and bi-directional synchronization between local Hive boxes and Supabase
/// Postgres + Storage.
class SupabaseSyncService extends ChangeNotifier {
  SupabaseSyncService({
    required AppConfig initialConfig,
    required this.mistakeStore,
    required this.practiceStore,
    required this.analysisStore,
    this.settingsBox,
    http.Client? client,
  }) : _config = initialConfig,
       _client = client ?? http.Client() {
    _restoreSession();
    _attachLocalListeners();
  }

  static const _sessionStorageKey = 'supabase.session';
  static const _lastSyncedStorageKey = 'supabase.lastSyncedAt';
  static const _localDataOwnerKey = 'supabase.localDataOwner';
  static const _knownMistakesKey = 'mistakes';
  static const _knownQuestionsKey = 'questions';

  AppConfig _config;
  final MistakeStore mistakeStore;
  final PracticeStore practiceStore;
  final AiAnalysisStore analysisStore;
  final Box<dynamic>? settingsBox;
  final http.Client _client;

  String? _accessToken;
  String? _refreshToken;
  DateTime? _expiresAt;
  String? _userId;
  String? _userEmail;

  bool _syncing = false;
  bool _applyingRemote = false;
  DateTime? _lastSyncedAt;
  String? _lastError;
  Timer? _autoSyncDebounce;
  Listenable? _mergedLocalChanges;

  AppConfig get config => _config;
  bool get isSupabaseConfigured => _config.isSupabaseConfigured;
  bool get isAiConfigured => _config.isAiConfigured;
  bool get isAuthenticated =>
      isSupabaseConfigured &&
      _accessToken != null &&
      _accessToken!.isNotEmpty &&
      _userId != null &&
      _userId!.isNotEmpty;
  bool get isReadyForApp =>
      isAuthenticated &&
      settingsBox?.get(_initialSyncStorageKey(_userId!)) == true;
  bool get isSyncing => _syncing;
  String? get userId => _userId;
  String? get userEmail => _userEmail;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  String? get lastError => _lastError;

  Uri? get aiEndpoint => _config.validAiProxyUri;

  /// Bearer token for Edge Function requests: prefers the signed-in user's JWT,
  /// falling back to `AI_PROXY_TOKEN` / `SUPABASE_ANON_KEY`.
  String get aiBearerToken {
    final token = _accessToken;
    if (token != null && token.isNotEmpty) {
      final exp = _expiresAt;
      if (exp == null || exp.isAfter(DateTime.now())) {
        return token;
      }
    }
    return _config.aiProxyToken.isNotEmpty
        ? _config.aiProxyToken
        : _config.supabaseAnonKey;
  }

  String get supabaseAnonKey => _config.supabaseAnonKey;

  Future<String> getFreshAiBearerToken() async {
    if (!isAuthenticated) {
      throw const SupabaseSyncException('Sign in to use the AI service.');
    }
    return _ensureFreshAccessToken();
  }

  void _restoreSession() {
    final rawSynced = settingsBox?.get(_lastSyncedStorageKey);
    if (rawSynced is String) {
      _lastSyncedAt = DateTime.tryParse(rawSynced);
    }
    final raw = settingsBox?.get(_sessionStorageKey);
    if (raw is! Map) return;
    final accessToken = raw['accessToken'];
    final refreshToken = raw['refreshToken'];
    final userId = raw['userId'];
    final userEmail = raw['userEmail'];
    final expiresAt = raw['expiresAt'];
    if (accessToken is String &&
        accessToken.isNotEmpty &&
        userId is String &&
        userId.isNotEmpty) {
      _accessToken = accessToken;
      _refreshToken = refreshToken is String ? refreshToken : null;
      _userId = userId;
      _userEmail = userEmail is String ? userEmail : null;
      _expiresAt = expiresAt is String ? DateTime.tryParse(expiresAt) : null;
      if (isSupabaseConfigured) {
        unawaited(_initialBackgroundSync());
      }
    }
  }

  Future<void> _initialBackgroundSync() async {
    try {
      await syncNow();
    } catch (error) {
      debugPrint('Initial Supabase sync skipped: $error');
    }
  }

  void _attachLocalListeners() {
    _mergedLocalChanges = Listenable.merge([
      mistakeStore.changes,
      mistakeStore.classesChanges,
      if (mistakeStore.collectionsChanges != null)
        mistakeStore.collectionsChanges!,
      practiceStore.questionsChanges,
      practiceStore.attemptsChanges,
      if (practiceStore.sessionsChanges != null) practiceStore.sessionsChanges!,
      analysisStore.changes,
    ]);
    _mergedLocalChanges!.addListener(_onLocalDataChanged);
  }

  void _onLocalDataChanged() {
    if (_applyingRemote || !isAuthenticated) return;
    _autoSyncDebounce?.cancel();
    _autoSyncDebounce = Timer(const Duration(seconds: 2), () {
      if (isAuthenticated && !_syncing) {
        unawaited(
          syncNow().catchError((Object error) {
            debugPrint('Background sync failed: $error');
          }),
        );
      }
    });
  }

  @override
  void dispose() {
    _autoSyncDebounce?.cancel();
    _mergedLocalChanges?.removeListener(_onLocalDataChanged);
    super.dispose();
  }

  Future<void> updateConnectionConfig({
    required String supabaseUrl,
    required String supabaseAnonKey,
    String? aiProxyUrl,
  }) async {
    var cleanUrl = supabaseUrl.trim();
    while (cleanUrl.endsWith('/')) {
      cleanUrl = cleanUrl.substring(0, cleanUrl.length - 1);
    }
    final cleanKey = supabaseAnonKey.trim();
    final cleanAi = (aiProxyUrl?.trim().isNotEmpty ?? false)
        ? aiProxyUrl!.trim()
        : (cleanUrl.isNotEmpty ? '$cleanUrl/functions/v1/ai' : '');

    await settingsBox?.put('config.supabaseUrl', cleanUrl);
    await settingsBox?.put('config.supabaseAnonKey', cleanKey);
    await settingsBox?.put('config.aiProxyUrl', cleanAi);
    await settingsBox?.put('config.aiProxyToken', cleanKey);

    _config = AppConfig.resolve(settingsBox: settingsBox);
    _lastError = null;
    notifyListeners();
  }

  Future<void> clearConnectionOverrides() async {
    await settingsBox?.delete('config.supabaseUrl');
    await settingsBox?.delete('config.supabaseAnonKey');
    await settingsBox?.delete('config.aiProxyUrl');
    await settingsBox?.delete('config.aiProxyToken');
    _config = AppConfig.resolve(settingsBox: settingsBox);
    _lastError = null;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Authentication
  // ---------------------------------------------------------------------------

  Future<void> signIn({required String email, required String password}) async {
    final base = _requireSupabaseUri();
    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty || password.isEmpty) {
      throw const SupabaseSyncException('Email and password are required.');
    }

    final uri = base.replace(
      path: '${base.path}/auth/v1/token',
      queryParameters: const {'grant_type': 'password'},
    );
    final response = await _sendJson(
      'POST',
      uri,
      body: {'email': trimmedEmail, 'password': password},
      useAnonAuth: true,
    );
    await _saveSessionFromAuthPayload(response);
    _lastError = null;
    notifyListeners();
    await syncNow();
  }

  Future<SignUpResult> signUp({
    required String email,
    required String password,
  }) async {
    final base = _requireSupabaseUri();
    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty || password.length < 6) {
      throw const SupabaseSyncException(
        'Enter an email and a password of at least 6 characters.',
      );
    }

    final verificationPage = base.replace(
      path: '${base.path}/functions/v1/auth-verified',
    );
    final uri = base.replace(
      path: '${base.path}/auth/v1/signup',
      queryParameters: {'redirect_to': verificationPage.toString()},
    );
    final response = await _sendJson(
      'POST',
      uri,
      body: {'email': trimmedEmail, 'password': password},
      useAnonAuth: true,
    );

    if (response['access_token'] is String &&
        (response['access_token'] as String).isNotEmpty) {
      await _saveSessionFromAuthPayload(response);
      _lastError = null;
      notifyListeners();
      await syncNow();
      return const SignUpResult(
        signedIn: true,
        message: 'Account created and synced.',
      );
    }

    return const SignUpResult(
      signedIn: false,
      message: 'Check your email to confirm your account, then sign in here.',
    );
  }

  /// Emails a one-time recovery code to [email] (Supabase `/auth/v1/recover`).
  Future<void> requestPasswordReset({required String email}) async {
    final base = _requireSupabaseUri();
    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty) {
      throw const SupabaseSyncException('Enter your email address first.');
    }
    final uri = base.replace(path: '${base.path}/auth/v1/recover');
    await _sendJson(
      'POST',
      uri,
      body: {'email': trimmedEmail},
      useAnonAuth: true,
    );
  }

  /// Verifies the emailed recovery [code], sets [newPassword], signs in, and
  /// syncs.
  Future<void> resetPasswordWithCode({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    final base = _requireSupabaseUri();
    final trimmedEmail = email.trim();
    final trimmedCode = code.trim();
    if (trimmedEmail.isEmpty || trimmedCode.isEmpty) {
      throw const SupabaseSyncException(
        'Enter your email and the code from the reset email.',
      );
    }
    if (newPassword.length < 6) {
      throw const SupabaseSyncException(
        'Choose a new password of at least 6 characters.',
      );
    }

    final verified = await _sendJson(
      'POST',
      base.replace(path: '${base.path}/auth/v1/verify'),
      body: {'type': 'recovery', 'email': trimmedEmail, 'token': trimmedCode},
      useAnonAuth: true,
    );
    await _saveSessionFromAuthPayload(verified);

    await _sendJson(
      'PUT',
      base.replace(path: '${base.path}/auth/v1/user'),
      body: {'password': newPassword},
    );
    _lastError = null;
    notifyListeners();
    await syncNow();
  }

  Future<void> signOut() async {
    _autoSyncDebounce?.cancel();
    final base = _config.validSupabaseUri;
    final token = _accessToken;
    if (base != null && token != null && token.isNotEmpty) {
      try {
        await _client
            .post(
              base.replace(path: '${base.path}/auth/v1/logout'),
              headers: {
                'apikey': _config.supabaseAnonKey,
                'authorization': 'Bearer $token',
              },
            )
            .timeout(const Duration(seconds: 10));
      } on Object {
        // Ignore network failure on sign-out; clear local session regardless.
      }
    }
    _accessToken = null;
    _refreshToken = null;
    _expiresAt = null;
    _userId = null;
    _userEmail = null;
    _lastError = null;
    await settingsBox?.delete(_sessionStorageKey);
    notifyListeners();
  }

  String _knownIdsStorageKey(String uid, String kind) =>
      'supabase.known.$uid.$kind';

  String _initialSyncStorageKey(String uid) =>
      'supabase.initialSyncComplete.$uid';

  Set<String> _readKnownIds(String uid, String kind) {
    final raw = settingsBox?.get(_knownIdsStorageKey(uid, kind));
    if (raw is! List) return <String>{};
    return {
      for (final entry in raw)
        if (entry is String) entry,
    };
  }

  Future<void> _writeKnownIds(String uid, String kind, Set<String> ids) async {
    await settingsBox?.put(_knownIdsStorageKey(uid, kind), ids.toList());
  }

  Future<void> _saveSessionFromAuthPayload(Map<String, dynamic> data) async {
    final accessToken = data['access_token'];
    final refreshToken = data['refresh_token'];
    final user = data['user'];
    if (accessToken is! String ||
        accessToken.isEmpty ||
        user is! Map ||
        user['id'] is! String) {
      throw const SupabaseSyncException(
        'Unexpected authentication response from Supabase.',
      );
    }
    final userId = user['id'] as String;
    final localDataOwner = settingsBox?.get(_localDataOwnerKey);
    if (localDataOwner is String &&
        localDataOwner.isNotEmpty &&
        localDataOwner != userId) {
      throw const SupabaseSyncException(
        'This device has local data linked to a different account. Sign in '
        'with that account to keep its data separate.',
      );
    }
    if (localDataOwner == null) {
      await settingsBox?.put(_localDataOwnerKey, userId);
    }
    final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 3600;
    final expiresAt = DateTime.now().add(Duration(seconds: expiresIn));

    _accessToken = accessToken;
    _refreshToken = refreshToken is String ? refreshToken : null;
    _expiresAt = expiresAt;
    _userId = userId;
    _userEmail = user['email'] as String?;

    await settingsBox?.put(_sessionStorageKey, {
      'accessToken': _accessToken,
      'refreshToken': _refreshToken,
      'expiresAt': _expiresAt!.toIso8601String(),
      'userId': _userId,
      'userEmail': _userEmail,
    });
  }

  Future<String> _ensureFreshAccessToken() async {
    final current = _accessToken;
    if (current == null || current.isEmpty) {
      throw const SupabaseSyncException('Sign in to sync with Supabase.');
    }
    final exp = _expiresAt;
    if (exp != null &&
        exp.isAfter(DateTime.now().add(const Duration(seconds: 60)))) {
      return current;
    }
    final refresh = _refreshToken;
    if (refresh == null || refresh.isEmpty) {
      if (exp != null && !exp.isAfter(DateTime.now())) {
        throw const SupabaseSyncException(
          'Your session expired. Sign in again to sync and use AI.',
        );
      }
      return current;
    }

    final base = _requireSupabaseUri();
    final uri = base.replace(
      path: '${base.path}/auth/v1/token',
      queryParameters: const {'grant_type': 'refresh_token'},
    );
    final response = await _sendJson(
      'POST',
      uri,
      body: {'refresh_token': refresh},
      useAnonAuth: true,
    );
    await _saveSessionFromAuthPayload(response);
    return _accessToken!;
  }

  // ---------------------------------------------------------------------------
  // Bi-directional Cloud Sync
  // ---------------------------------------------------------------------------

  Future<void> syncNow() async {
    if (_syncing) return;
    if (!isAuthenticated) {
      throw const SupabaseSyncException('Sign in to sync with Supabase.');
    }
    final base = _requireSupabaseUri();
    _syncing = true;
    _lastError = null;
    notifyListeners();

    try {
      final token = await _ensureFreshAccessToken();
      final uid = _userId!;
      _applyingRemote = true;

      // Items synced previously but no longer present locally were deleted on
      // this device: propagate the deletion upstream instead of pulling them
      // back down.
      final seenMistakeIds = <String>{for (final m in mistakeStore.all) m.id};
      final seenQuestionIds = <String>{
        for (final q in practiceStore.questions) q.id,
      };
      final locallyDeletedMistakeIds = _readKnownIds(
        uid,
        _knownMistakesKey,
      ).difference(seenMistakeIds);
      final locallyDeletedQuestionIds = _readKnownIds(
        uid,
        _knownQuestionsKey,
      ).difference(seenQuestionIds);

      // Tombstones let deletions made on one device (e.g. a phone) remove the
      // record on every other device instead of being re-uploaded by them.
      final tombstones = await _syncTombstones(
        base,
        token,
        uid,
        localMistakeDeletes: locallyDeletedMistakeIds,
        localQuestionDeletes: locallyDeletedQuestionIds,
      );
      final deletedMistakeIds = {
        ...locallyDeletedMistakeIds,
        ...?tombstones[_knownMistakesKey],
      };
      final deletedQuestionIds = {
        ...locallyDeletedQuestionIds,
        ...?tombstones[_knownQuestionsKey],
      };
      for (final id in deletedMistakeIds.intersection(seenMistakeIds)) {
        await mistakeStore.deleteMistake(id);
        await analysisStore.removeAnalysis(id);
      }
      for (final id in deletedQuestionIds.intersection(seenQuestionIds)) {
        await practiceStore.deleteQuestion(id);
      }
      seenMistakeIds.removeAll(deletedMistakeIds);
      seenQuestionIds.removeAll(deletedQuestionIds);

      // 1. Subjects
      final subjectUuidByLocalId = <String, String>{};
      final localSubjectIdByUuid = <String, String>{};
      final remoteSubjects = await _getList(base, token, '/rest/v1/subjects');
      final localSubjectsByName = {
        for (final s in mistakeStore.classes) s.name.trim().toLowerCase(): s,
      };
      final localSubjectsById = {for (final s in mistakeStore.classes) s.id: s};

      for (final row in remoteSubjects) {
        final uuid = row['id'] as String?;
        final name = (row['name'] as String?)?.trim();
        if (uuid == null || name == null || name.isEmpty) continue;
        final clientId = (row['client_id'] as String?)?.trim();
        MistakeClass? matched = (clientId != null && clientId.isNotEmpty)
            ? localSubjectsById[clientId]
            : null;
        matched ??= localSubjectsByName[name.toLowerCase()];

        if (matched != null) {
          final remoteUpdatedAt = _rowUpdatedAt(row);
          final localUpdatedAt =
              matched.updatedAt ??
              DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
          if (remoteUpdatedAt != null &&
              remoteUpdatedAt.isAfter(localUpdatedAt)) {
            matched = MistakeClass(
              id: matched.id,
              name: name,
              updatedAt: remoteUpdatedAt,
            );
            await mistakeStore.saveClassFromCloud(matched);
            localSubjectsById[matched.id] = matched;
            localSubjectsByName[name.toLowerCase()] = matched;
          }
          subjectUuidByLocalId[matched.id] = uuid;
          localSubjectIdByUuid[uuid] = matched.id;
          if (clientId != matched.id || name != matched.name) {
            final savedAt = DateTime.now();
            await _patchRow(
              base,
              token,
              '/rest/v1/subjects',
              query: {'id': 'eq.$uuid'},
              body: {
                'client_id': matched.id,
                'name': matched.name,
                'updated_at': savedAt.toUtc().toIso8601String(),
              },
            );
            final updated = MistakeClass(
              id: matched.id,
              name: matched.name,
              updatedAt: savedAt,
            );
            await mistakeStore.saveClassFromCloud(updated);
            localSubjectsById[updated.id] = updated;
            localSubjectsByName[updated.name.toLowerCase()] = updated;
          }
        } else {
          final localId = (clientId != null && clientId.isNotEmpty)
              ? clientId
              : uuid;
          final created = MistakeClass(
            id: localId,
            name: name,
            updatedAt: _rowUpdatedAt(row),
          );
          await mistakeStore.saveClassFromCloud(created);
          localSubjectsById[created.id] = created;
          localSubjectsByName[name.toLowerCase()] = created;
          subjectUuidByLocalId[created.id] = uuid;
          localSubjectIdByUuid[uuid] = created.id;
        }
      }

      for (final local in mistakeStore.classes) {
        if (subjectUuidByLocalId.containsKey(local.id)) continue;
        final inserted = await _insertRow(
          base,
          token,
          '/rest/v1/subjects',
          body: {'user_id': uid, 'client_id': local.id, 'name': local.name},
        );
        final uuid = inserted['id'] as String?;
        if (uuid != null) {
          subjectUuidByLocalId[local.id] = uuid;
          localSubjectIdByUuid[uuid] = local.id;
        }
      }

      // 2. Collections
      final collectionUuidByLocalId = <String, String>{};
      final localCollectionIdByUuid = <String, String>{};
      if (mistakeStore.collectionsBox != null) {
        final remoteCollections = await _getList(
          base,
          token,
          '/rest/v1/collections',
        );
        final localById = {for (final c in mistakeStore.collections) c.id: c};
        final localByName = {
          for (final c in mistakeStore.collections)
            c.name.trim().toLowerCase(): c,
        };

        for (final row in remoteCollections) {
          final uuid = row['id'] as String?;
          final name = (row['name'] as String?)?.trim();
          if (uuid == null || name == null || name.isEmpty) continue;
          final clientId = (row['client_id'] as String?)?.trim();
          MistakeCollection? matched = (clientId != null && clientId.isNotEmpty)
              ? localById[clientId]
              : null;
          matched ??= localByName[name.toLowerCase()];

          if (matched != null) {
            final remoteUpdatedAt = _rowUpdatedAt(row);
            final localUpdatedAt = matched.updatedAt ?? matched.createdAt;
            if (remoteUpdatedAt != null &&
                remoteUpdatedAt.isAfter(localUpdatedAt)) {
              matched = MistakeCollection(
                id: matched.id,
                name: name,
                createdAt: matched.createdAt,
                updatedAt: remoteUpdatedAt,
              );
              await mistakeStore.saveCollectionFromCloud(matched);
              localById[matched.id] = matched;
              localByName[name.toLowerCase()] = matched;
            }
            collectionUuidByLocalId[matched.id] = uuid;
            localCollectionIdByUuid[uuid] = matched.id;
            if (clientId != matched.id || name != matched.name) {
              final savedAt = DateTime.now();
              await _patchRow(
                base,
                token,
                '/rest/v1/collections',
                query: {'id': 'eq.$uuid'},
                body: {
                  'client_id': matched.id,
                  'name': matched.name,
                  'updated_at': savedAt.toUtc().toIso8601String(),
                },
              );
              final updated = MistakeCollection(
                id: matched.id,
                name: matched.name,
                createdAt: matched.createdAt,
                updatedAt: savedAt,
              );
              await mistakeStore.saveCollectionFromCloud(updated);
              localById[updated.id] = updated;
              localByName[updated.name.toLowerCase()] = updated;
            }
          } else {
            final localId = (clientId != null && clientId.isNotEmpty)
                ? clientId
                : uuid;
            final createdAt =
                DateTime.tryParse(row['created_at'] as String? ?? '') ??
                DateTime.now();
            final created = MistakeCollection(
              id: localId,
              name: name,
              createdAt: createdAt,
              updatedAt: _rowUpdatedAt(row),
            );
            await mistakeStore.saveCollectionFromCloud(created);
            localById[created.id] = created;
            localByName[name.toLowerCase()] = created;
            collectionUuidByLocalId[created.id] = uuid;
            localCollectionIdByUuid[uuid] = created.id;
          }
        }

        for (final local in mistakeStore.collections) {
          if (collectionUuidByLocalId.containsKey(local.id)) continue;
          final inserted = await _insertRow(
            base,
            token,
            '/rest/v1/collections',
            body: {
              'user_id': uid,
              'client_id': local.id,
              'name': local.name,
              'created_at': local.createdAt.toUtc().toIso8601String(),
              'updated_at': (local.updatedAt ?? local.createdAt)
                  .toUtc()
                  .toIso8601String(),
            },
          );
          final uuid = inserted['id'] as String?;
          if (uuid != null) {
            collectionUuidByLocalId[local.id] = uuid;
            localCollectionIdByUuid[uuid] = local.id;
          }
        }
      }

      // 3. Mistakes & mistake_collections
      final mistakeUuidByLocalId = <String, String>{};
      final localMistakeIdByUuid = <String, String>{};
      final remoteMistakes = await _getList(base, token, '/rest/v1/mistakes');
      final remoteJoins = await _getList(
        base,
        token,
        '/rest/v1/mistake_collections',
      );
      final remoteCollectionsByMistakeUuid = <String, List<String>>{};
      for (final join in remoteJoins) {
        final mUuid = join['mistake_id'] as String?;
        final cUuid = join['collection_id'] as String?;
        if (mUuid == null || cUuid == null) continue;
        final localColId = localCollectionIdByUuid[cUuid];
        if (localColId != null) {
          remoteCollectionsByMistakeUuid
              .putIfAbsent(mUuid, () => [])
              .add(localColId);
        }
      }

      final localMistakesById = {for (final m in mistakeStore.all) m.id: m};
      for (final row in remoteMistakes) {
        final uuid = row['id'] as String?;
        if (uuid == null) continue;
        final clientId = (row['client_id'] as String?)?.trim();
        final localId = (clientId != null && clientId.isNotEmpty)
            ? clientId
            : uuid;

        if (deletedMistakeIds.contains(localId)) {
          await _deleteRows(
            base,
            token,
            '/rest/v1/mistakes',
            query: {'id': 'eq.$uuid'},
          );
          continue;
        }

        mistakeUuidByLocalId[localId] = uuid;
        localMistakeIdByUuid[uuid] = localId;

        final existing = localMistakesById[localId];
        final remoteUpdatedAt = _rowUpdatedAt(row);
        final localUpdatedAt =
            existing?.updatedAt ??
            existing?.createdAt ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
        if (existing == null ||
            (remoteUpdatedAt != null &&
                remoteUpdatedAt.isAfter(localUpdatedAt))) {
          Uint8List? photoBytes;
          final imagePath = row['image_path'] as String?;
          if (imagePath != null && imagePath.trim().isNotEmpty) {
            photoBytes = await _downloadPhoto(base, token, imagePath.trim());
          }
          final subjectUuid = row['subject_id'] as String?;
          final classId =
              (subjectUuid == null
                  ? null
                  : localSubjectIdByUuid[subjectUuid]) ??
              MistakeStore.unassignedClassId;
          final pulled = Mistake(
            id: localId,
            classId: classId,
            description: (row['question'] as String?) ?? '',
            createdAt:
                DateTime.tryParse(row['created_at'] as String? ?? '')
                    ?.toLocal() ??
                DateTime.now(),
            updatedAt: remoteUpdatedAt,
            reviewed: row['archived'] as bool? ?? false,
            reviewedAt: row['reviewed_at'] is String
                ? DateTime.tryParse(row['reviewed_at'] as String)?.toLocal()
                : null,
            photoBytes: photoBytes,
            tags: List<String>.from(row['tags'] as List? ?? const []),
            topic: (row['topic'] as String?) ?? '',
            difficulty: MistakeDifficulty.fromName(row['difficulty']),
            priority: MistakePriority.fromName(row['priority']),
            questionType: MistakeQuestionType.fromName(row['question_type']),
            answerOptions: List<String>.from(
              row['answer_options'] as List? ?? const [],
            ),
            correctOptionIndexes: [
              for (final entry
                  in row['correct_option_indexes'] as List? ?? const [])
                if (entry is num) entry.toInt(),
            ],
            acceptedAnswers: List<String>.from(
              row['accepted_answers'] as List? ?? const [],
            ),
            modelAnswer: row['model_answer'] as String?,
            explanation: row['explanation'] as String?,
            originalAnswer: row['original_answer'] as String?,
            whyWrong: row['why_wrong'] as String?,
            notes: row['notes'] as String?,
            source: row['source'] as String?,
            numericalAnswer: (row['numerical_answer'] as num?)?.toDouble(),
            numericalTolerance: (row['numerical_tolerance'] as num?)
                ?.toDouble(),
            collectionIds: remoteCollectionsByMistakeUuid[uuid] ?? const [],
          );
          await mistakeStore.saveFromCloud(pulled);
          localMistakesById[localId] = pulled;
          seenMistakeIds.add(localId);
        }
      }

      for (final local in mistakeStore.all) {
        String? imagePath;
        if (local.photoBytes != null && local.photoBytes!.isNotEmpty) {
          imagePath = await _uploadPhoto(
            base,
            token,
            uid,
            local.id,
            local.photoBytes!,
          );
        }
        final payload = <String, Object?>{
          'user_id': uid,
          'client_id': local.id,
          'subject_id': subjectUuidByLocalId[local.classId],
          'question': local.displayPrompt,
          'topic': local.topic.trim(),
          'difficulty': local.difficulty?.name,
          'priority': local.priority.name,
          'question_type': local.questionType.name,
          'answer_options': local.answerOptions,
          'correct_option_indexes': local.correctOptionIndexes,
          'accepted_answers': local.acceptedAnswers,
          'model_answer': local.modelAnswer,
          'explanation': local.explanation,
          'original_answer': local.originalAnswer,
          'why_wrong': local.whyWrong,
          'notes': local.notes,
          'source': local.source,
          'numerical_answer': local.numericalAnswer,
          'numerical_tolerance': local.numericalTolerance,
          'tags': local.tags,
          'archived': local.reviewed,
          'reviewed_at': local.reviewedAt?.toUtc().toIso8601String(),
          'image_path': ?imagePath,
          'created_at': local.createdAt.toUtc().toIso8601String(),
          'updated_at': (local.updatedAt ?? local.createdAt)
              .toUtc()
              .toIso8601String(),
        };

        String? uuid = mistakeUuidByLocalId[local.id];
        if (uuid != null) {
          await _patchRow(
            base,
            token,
            '/rest/v1/mistakes',
            query: {'id': 'eq.$uuid'},
            body: payload,
          );
        } else {
          final inserted = await _insertRow(
            base,
            token,
            '/rest/v1/mistakes',
            body: payload,
          );
          uuid = inserted['id'] as String?;
          if (uuid != null) {
            mistakeUuidByLocalId[local.id] = uuid;
            localMistakeIdByUuid[uuid] = local.id;
          }
        }

        if (uuid != null && mistakeStore.collectionsBox != null) {
          await _deleteRows(
            base,
            token,
            '/rest/v1/mistake_collections',
            query: {'mistake_id': 'eq.$uuid'},
          );
          final joinRows = [
            for (final colId in local.collectionIds)
              if (collectionUuidByLocalId[colId] != null)
                {
                  'user_id': uid,
                  'mistake_id': uuid,
                  'collection_id': collectionUuidByLocalId[colId],
                },
          ];
          if (joinRows.isNotEmpty) {
            await _insertBatch(
              base,
              token,
              '/rest/v1/mistake_collections',
              joinRows,
            );
          }
        }
      }

      // 4. Generated Questions
      final questionUuidByLocalId = <String, String>{};
      final localQuestionIdByUuid = <String, String>{};
      final remoteQuestions = await _getList(base, token, '/rest/v1/questions');
      final localQuestionsById = {
        for (final q in practiceStore.questions) q.id: q,
      };

      for (final row in remoteQuestions) {
        final uuid = row['id'] as String?;
        if (uuid == null) continue;
        final clientId = (row['client_id'] as String?)?.trim();
        final localId = (clientId != null && clientId.isNotEmpty)
            ? clientId
            : uuid;

        if (deletedQuestionIds.contains(localId)) {
          await _deleteRows(
            base,
            token,
            '/rest/v1/questions',
            query: {'id': 'eq.$uuid'},
          );
          continue;
        }

        questionUuidByLocalId[localId] = uuid;
        localQuestionIdByUuid[uuid] = localId;

        final existing = localQuestionsById[localId];
        final remoteUpdatedAt = _rowUpdatedAt(row);
        final localUpdatedAt =
            existing?.updatedAt ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
        if (existing == null ||
            (remoteUpdatedAt != null &&
                remoteUpdatedAt.isAfter(localUpdatedAt))) {
          final subjectUuid = row['subject_id'] as String?;
          final classId =
              (subjectUuid == null
                  ? null
                  : localSubjectIdByUuid[subjectUuid]) ??
              MistakeStore.unassignedClassId;
          final rawType = row['type'] as String? ?? 'mcq';
          final type = QuestionType.values.firstWhere(
            (e) => e.name == rawType,
            orElse: () => QuestionType.mcq,
          );
          final rawOpts = row['options'];
          final question = Question(
            id: localId,
            classId: classId,
            conceptName: (row['topic'] as String?) ?? 'General',
            type: type,
            prompt: (row['prompt'] as String?) ?? '',
            options: rawOpts is List ? List<String>.from(rawOpts) : null,
            correctAnswer: row['correct_answer'],
            numericalTolerance: (row['numerical_tolerance'] as num?)
                ?.toDouble(),
            explanation: (row['explanation'] as String?) ?? '',
            difficulty: row['difficulty'] as String?,
            updatedAt: remoteUpdatedAt,
          );
          try {
            await practiceStore.saveQuestionFromCloud(question);
            localQuestionsById[localId] = question;
            seenQuestionIds.add(localId);
          } on FormatException {
            // Skip invalid remote rows without breaking sync.
          }
        }
      }

      for (final local in practiceStore.questions) {
        final body = <String, Object?>{
          'user_id': uid,
          'client_id': local.id,
          'subject_id': subjectUuidByLocalId[local.classId],
          'topic': local.conceptName.trim().isEmpty
              ? 'General'
              : local.conceptName.trim(),
          'type': local.type.name,
          'prompt': local.prompt,
          'options': local.options,
          'correct_answer': local.correctAnswer,
          'numerical_tolerance': local.numericalTolerance,
          'explanation': local.explanation,
          'difficulty': local.difficulty,
          'updated_at': (local.updatedAt ?? DateTime.now())
              .toUtc()
              .toIso8601String(),
        };
        var uuid = questionUuidByLocalId[local.id];
        if (uuid != null) {
          await _patchRow(
            base,
            token,
            '/rest/v1/questions',
            query: {'id': 'eq.$uuid'},
            body: body,
          );
        } else {
          final inserted = await _insertRow(
            base,
            token,
            '/rest/v1/questions',
            body: body,
          );
          uuid = inserted['id'] as String?;
        }
        if (uuid != null) {
          questionUuidByLocalId[local.id] = uuid;
          localQuestionIdByUuid[uuid] = local.id;
        }
      }

      // 5. Practice Sessions
      final sessionUuidByLocalId = <String, String>{};
      final localSessionIdByUuid = <String, String>{};
      if (practiceStore.sessionsBox != null) {
        final remoteSessions = await _getList(
          base,
          token,
          '/rest/v1/practice_sessions',
        );
        final localSessionsById = {
          for (final s in practiceStore.sessions) s.id: s,
        };
        for (final row in remoteSessions) {
          final uuid = row['id'] as String?;
          if (uuid == null) continue;
          final clientId = (row['client_id'] as String?)?.trim();
          final localId = (clientId != null && clientId.isNotEmpty)
              ? clientId
              : uuid;
          sessionUuidByLocalId[localId] = uuid;
          localSessionIdByUuid[uuid] = localId;

          final existing = localSessionsById[localId];
          final remoteUpdatedAt = _rowUpdatedAt(row);
          if (existing == null ||
              (remoteUpdatedAt != null &&
                  remoteUpdatedAt.isAfter(
                    existing.updatedAt ?? existing.completedAt,
                  ))) {
            final subjectUuid = row['subject_id'] as String?;
            final startedAt =
                DateTime.tryParse(row['started_at'] as String? ?? '')
                    ?.toLocal() ??
                DateTime.now();
            final completedAt =
                DateTime.tryParse(row['completed_at'] as String? ?? '')
                    ?.toLocal() ??
                startedAt;
            final session = PracticeSession(
              id: localId,
              startedAt: startedAt,
              completedAt: completedAt,
              mode: (row['mode'] as String?) ?? 'due',
              subjectId: subjectUuid == null
                  ? null
                  : localSubjectIdByUuid[subjectUuid],
              questionIds: List<String>.from(
                row['question_ids'] as List? ?? const [],
              ),
              answeredCount: (row['answered_count'] as num?)?.toInt() ?? 0,
              correctCount: (row['correct_count'] as num?)?.toInt() ?? 0,
              updatedAt: remoteUpdatedAt,
            );
            await practiceStore.saveSessionFromCloud(session);
            localSessionsById[localId] = session;
          }
        }

        for (final local in practiceStore.sessions) {
          final mode = const {'due', 'weak', 'all'}.contains(local.mode)
              ? local.mode
              : 'all';
          final body = <String, Object?>{
            'user_id': uid,
            'client_id': local.id,
            'mode': mode,
            'subject_id': local.subjectId == null
                ? null
                : subjectUuidByLocalId[local.subjectId!],
            'question_ids': local.questionIds,
            'answered_count': local.answeredCount,
            'correct_count': local.correctCount > local.answeredCount
                ? local.answeredCount
                : local.correctCount,
            'started_at': local.startedAt.toUtc().toIso8601String(),
            'completed_at': local.completedAt.toUtc().toIso8601String(),
            'updated_at': (local.updatedAt ?? local.completedAt)
                .toUtc()
                .toIso8601String(),
          };
          var uuid = sessionUuidByLocalId[local.id];
          if (uuid != null) {
            await _patchRow(
              base,
              token,
              '/rest/v1/practice_sessions',
              query: {'id': 'eq.$uuid'},
              body: body,
            );
          } else {
            final inserted = await _insertRow(
              base,
              token,
              '/rest/v1/practice_sessions',
              body: body,
            );
            uuid = inserted['id'] as String?;
          }
          if (uuid != null) {
            sessionUuidByLocalId[local.id] = uuid;
            localSessionIdByUuid[uuid] = local.id;
          }
        }
      }

      // 6. Attempts
      final remoteAttempts = await _getList(base, token, '/rest/v1/attempts');
      final syncedAttemptLocalIds = <String>{};
      final localAttemptsById = {
        for (final a in practiceStore.attempts) a.id: a,
      };

      for (final row in remoteAttempts) {
        final uuid = row['id'] as String?;
        if (uuid == null) continue;
        final clientId = (row['client_id'] as String?)?.trim();
        final localId = (clientId != null && clientId.isNotEmpty)
            ? clientId
            : uuid;
        syncedAttemptLocalIds.add(localId);

        if (!localAttemptsById.containsKey(localId)) {
          final mistakeUuid = row['mistake_id'] as String?;
          final questionUuid = row['question_id'] as String?;
          final targetLocalId =
              (mistakeUuid != null
                  ? localMistakeIdByUuid[mistakeUuid]
                  : null) ??
              (questionUuid != null
                  ? localQuestionIdByUuid[questionUuid]
                  : null);
          if (targetLocalId == null) continue;
          final subjectUuid = row['subject_id'] as String?;
          final sessionUuid = row['session_id'] as String?;
          final attempt = Attempt(
            id: localId,
            questionId: targetLocalId,
            classId:
                (subjectUuid == null
                    ? null
                    : localSubjectIdByUuid[subjectUuid]) ??
                MistakeStore.unassignedClassId,
            conceptName: (row['topic'] as String?) ?? 'General',
            userAnswer: row['user_answer'],
            isCorrect: row['is_correct'] as bool? ?? false,
            timeSpentSeconds: (row['time_spent_seconds'] as num?)?.toInt() ?? 0,
            attemptedAt:
                DateTime.tryParse(row['attempted_at'] as String? ?? '')
                    ?.toLocal() ??
                DateTime.now(),
            sessionId: sessionUuid == null
                ? null
                : localSessionIdByUuid[sessionUuid],
            source: (row['source'] as String?) ?? 'question',
            selfAssessed: row['self_assessed'] as bool? ?? false,
          );
          await practiceStore.saveAttempt(attempt);
          localAttemptsById[localId] = attempt;
        }
      }

      for (final local in practiceStore.attempts) {
        if (syncedAttemptLocalIds.contains(local.id)) continue;
        final mistakeUuid = mistakeUuidByLocalId[local.questionId];
        final questionUuid = mistakeUuid == null
            ? questionUuidByLocalId[local.questionId]
            : null;
        final source = mistakeUuid != null ? 'mistake' : 'question';
        await _insertRow(
          base,
          token,
          '/rest/v1/attempts',
          body: {
            'user_id': uid,
            'client_id': local.id,
            'mistake_id': mistakeUuid,
            'question_id': questionUuid,
            'subject_id': subjectUuidByLocalId[local.classId],
            'topic': local.conceptName,
            'user_answer': local.userAnswer,
            'is_correct': local.isCorrect,
            'source': source,
            'self_assessed': local.selfAssessed,
            'time_spent_seconds': local.timeSpentSeconds < 0
                ? 0
                : local.timeSpentSeconds,
            'session_id': local.sessionId == null
                ? null
                : sessionUuidByLocalId[local.sessionId!],
            'attempted_at': local.attemptedAt.toUtc().toIso8601String(),
          },
        );
      }

      // 7. AI Analyses
      final remoteAnalyses = await _getList(
        base,
        token,
        '/rest/v1/ai_analyses',
      );
      final remoteAnalysisMistakeUuids = <String>{};
      final remoteAnalysisGeneratedAt = <String, DateTime>{};
      final localAnalyses = analysisStore.all;

      for (final row in remoteAnalyses) {
        final mUuid = row['mistake_id'] as String?;
        if (mUuid == null) continue;
        remoteAnalysisMistakeUuids.add(mUuid);
        final generatedAt = DateTime.tryParse(
          row['generated_at'] as String? ?? '',
        )?.toLocal();
        if (generatedAt != null) {
          remoteAnalysisGeneratedAt[mUuid] = generatedAt;
        }
        final localMistakeId = localMistakeIdByUuid[mUuid];
        if (localMistakeId == null) continue;
        final localAnalysis = localAnalyses[localMistakeId];
        if (localAnalysis != null &&
            (generatedAt == null ||
                !generatedAt.isAfter(localAnalysis.generatedAt))) {
          continue;
        }
        final analysis = MistakeAnalysis(
          concept: (row['concept'] as String?) ?? '',
          confirmedFacts: List<String>.from(
            row['confirmed_facts'] as List? ?? const [],
          ),
          reasoningError: (row['reasoning_error'] as String?) ?? '',
          likelyCauses: [
            for (final c in row['likely_causes'] as List? ?? const [])
              if (c is Map) LikelyCause.fromMap(c),
          ],
          missingPrerequisites: List<String>.from(
            row['missing_prerequisites'] as List? ?? const [],
          ),
          suggestedApproach: List<String>.from(
            row['suggested_approach'] as List? ?? const [],
          ),
          reviewTopics: List<String>.from(
            row['review_topics'] as List? ?? const [],
          ),
          generatedAt: generatedAt ?? DateTime.now(),
          model: row['model'] as String?,
        );
        await analysisStore.saveAnalysis(localMistakeId, analysis);
      }

      for (final entry in analysisStore.all.entries) {
        final mUuid = mistakeUuidByLocalId[entry.key];
        if (mUuid == null) continue;
        final a = entry.value;
        final remoteGeneratedAt = remoteAnalysisGeneratedAt[mUuid];
        if (remoteAnalysisMistakeUuids.contains(mUuid) &&
            (remoteGeneratedAt == null ||
                !a.generatedAt.isAfter(remoteGeneratedAt))) {
          continue;
        }
        await _upsertRow(
          base,
          token,
          '/rest/v1/ai_analyses',
          onConflict: 'mistake_id',
          body: {
            'user_id': uid,
            'mistake_id': mUuid,
            'concept': a.concept,
            'confirmed_facts': a.confirmedFacts,
            'reasoning_error': a.reasoningError,
            'likely_causes': [for (final c in a.likelyCauses) c.toMap()],
            'missing_prerequisites': a.missingPrerequisites,
            'suggested_approach': a.suggestedApproach,
            'review_topics': a.reviewTopics,
            'model': a.model,
            'generated_at': a.generatedAt.toUtc().toIso8601String(),
          },
        );
      }

      await _writeKnownIds(uid, _knownMistakesKey, seenMistakeIds);
      await _writeKnownIds(uid, _knownQuestionsKey, seenQuestionIds);

      _lastSyncedAt = DateTime.now();
      await settingsBox?.put(
        _lastSyncedStorageKey,
        _lastSyncedAt!.toIso8601String(),
      );
      await settingsBox?.put(_initialSyncStorageKey(uid), true);
      _lastError = null;
    } catch (error) {
      _lastError = error.toString();
      rethrow;
    } finally {
      _applyingRemote = false;
      _syncing = false;
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // HTTP & Storage helpers
  // ---------------------------------------------------------------------------

  DateTime? _rowUpdatedAt(Map<String, dynamic> row) =>
      DateTime.tryParse(row['updated_at'] as String? ?? '')?.toLocal();

  Uri _requireSupabaseUri() {
    final uri = _config.validSupabaseUri;
    if (uri == null || _config.supabaseAnonKey.trim().isEmpty) {
      throw const SupabaseSyncException(
        'Supabase is not configured. Enter the project URL and public key in the app.',
      );
    }
    return uri;
  }

  Map<String, String> _headers(String bearer, {Map<String, String>? extra}) => {
    'apikey': _config.supabaseAnonKey,
    'authorization': 'Bearer $bearer',
    'accept': 'application/json',
    ...?extra,
  };

  Future<List<Map<String, dynamic>>> _getList(
    Uri base,
    String token,
    String path,
  ) async {
    final uri = base.replace(
      path: '${base.path}$path',
      queryParameters: const {'select': '*'},
    );
    final response = await _client
        .get(uri, headers: _headers(token))
        .timeout(const Duration(seconds: 25));
    _checkStatus(response);
    final decoded = jsonDecode(response.body);
    if (decoded is! List) return const [];
    return [
      for (final row in decoded)
        if (row is Map) Map<String, dynamic>.from(row),
    ];
  }

  Future<Map<String, dynamic>> _insertRow(
    Uri base,
    String token,
    String path, {
    required Map<String, Object?> body,
  }) async {
    final uri = base.replace(path: '${base.path}$path');
    final response = await _client
        .post(
          uri,
          headers: _headers(
            token,
            extra: const {
              'content-type': 'application/json',
              'prefer': 'return=representation',
            },
          ),
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 25));
    _checkStatus(response);
    if (response.body.trim().isEmpty) return const {};
    final decoded = jsonDecode(response.body);
    if (decoded is List && decoded.isNotEmpty && decoded.first is Map) {
      return Map<String, dynamic>.from(decoded.first as Map);
    }
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return const {};
  }

  Future<void> _upsertRow(
    Uri base,
    String token,
    String path, {
    required String onConflict,
    required Map<String, Object?> body,
  }) async {
    final uri = base.replace(
      path: '${base.path}$path',
      queryParameters: {'on_conflict': onConflict},
    );
    final response = await _client
        .post(
          uri,
          headers: _headers(
            token,
            extra: const {
              'content-type': 'application/json',
              'prefer': 'resolution=merge-duplicates,return=minimal',
            },
          ),
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 25));
    _checkStatus(response);
  }

  /// Uploads tombstones for [localMistakeDeletes] / [localQuestionDeletes] and
  /// returns every tombstoned client id per entity (`mistakes`, `questions`).
  /// Returns an empty map if the `deleted_records` table is not deployed yet,
  /// in which case only this device's deletions are propagated.
  Future<Map<String, Set<String>>> _syncTombstones(
    Uri base,
    String token,
    String uid, {
    required Set<String> localMistakeDeletes,
    required Set<String> localQuestionDeletes,
  }) async {
    final rows = [
      for (final id in localMistakeDeletes)
        {'user_id': uid, 'entity': _knownMistakesKey, 'client_id': id},
      for (final id in localQuestionDeletes)
        {'user_id': uid, 'entity': _knownQuestionsKey, 'client_id': id},
    ];
    final List<Map<String, dynamic>> remote;
    try {
      if (rows.isNotEmpty) {
        await _upsertBatch(
          base,
          token,
          '/rest/v1/deleted_records',
          onConflict: 'user_id,entity,client_id',
          rows: rows,
        );
      }
      remote = await _getList(base, token, '/rest/v1/deleted_records');
    } on SupabaseSyncException catch (error) {
      debugPrint('Deletion tombstones unavailable: $error');
      return const {};
    }
    final result = <String, Set<String>>{};
    for (final row in remote) {
      final entity = row['entity'];
      final clientId = row['client_id'];
      if (entity is String && clientId is String && clientId.isNotEmpty) {
        result.putIfAbsent(entity, () => <String>{}).add(clientId);
      }
    }
    return result;
  }

  Future<void> _upsertBatch(
    Uri base,
    String token,
    String path, {
    required String onConflict,
    required List<Map<String, Object?>> rows,
  }) async {
    final uri = base.replace(
      path: '${base.path}$path',
      queryParameters: {'on_conflict': onConflict},
    );
    final response = await _client
        .post(
          uri,
          headers: _headers(
            token,
            extra: const {
              'content-type': 'application/json',
              'prefer': 'resolution=ignore-duplicates,return=minimal',
            },
          ),
          body: jsonEncode(rows),
        )
        .timeout(const Duration(seconds: 25));
    _checkStatus(response);
  }

  Future<void> _insertBatch(
    Uri base,
    String token,
    String path,
    List<Map<String, Object?>> rows,
  ) async {
    final uri = base.replace(path: '${base.path}$path');
    final response = await _client
        .post(
          uri,
          headers: _headers(
            token,
            extra: const {
              'content-type': 'application/json',
              'prefer': 'resolution=merge-duplicates,return=minimal',
            },
          ),
          body: jsonEncode(rows),
        )
        .timeout(const Duration(seconds: 25));
    _checkStatus(response);
  }

  Future<void> _patchRow(
    Uri base,
    String token,
    String path, {
    required Map<String, String> query,
    required Map<String, Object?> body,
  }) async {
    final uri = base.replace(path: '${base.path}$path', queryParameters: query);
    final response = await _client
        .patch(
          uri,
          headers: _headers(
            token,
            extra: const {
              'content-type': 'application/json',
              'prefer': 'return=minimal',
            },
          ),
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 25));
    _checkStatus(response);
  }

  Future<void> _deleteRows(
    Uri base,
    String token,
    String path, {
    required Map<String, String> query,
  }) async {
    final uri = base.replace(path: '${base.path}$path', queryParameters: query);
    final response = await _client
        .delete(uri, headers: _headers(token))
        .timeout(const Duration(seconds: 25));
    _checkStatus(response);
  }

  Future<String?> _uploadPhoto(
    Uri base,
    String token,
    String uid,
    String mistakeId,
    Uint8List bytes,
  ) async {
    final safeId = mistakeId.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    final objectPath = '$uid/$safeId.jpg';
    final uri = base.replace(
      path: '${base.path}/storage/v1/object/mistake-images/$objectPath',
    );
    try {
      final response = await _client
          .post(
            uri,
            headers: _headers(
              token,
              extra: const {'content-type': 'image/jpeg', 'x-upsert': 'true'},
            ),
            body: bytes,
          )
          .timeout(const Duration(seconds: 30));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return objectPath;
      }
    } on Object {
      // Non-fatal: sync row without cloud image if upload fails.
    }
    return null;
  }

  Future<Uint8List?> _downloadPhoto(
    Uri base,
    String token,
    String objectPath,
  ) async {
    final uri = base.replace(
      path: '${base.path}/storage/v1/object/mistake-images/$objectPath',
    );
    try {
      final response = await _client
          .get(uri, headers: _headers(token))
          .timeout(const Duration(seconds: 25));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response.bodyBytes;
      }
    } on Object {
      return null;
    }
    return null;
  }

  Future<Map<String, dynamic>> _sendJson(
    String method,
    Uri uri, {
    Map<String, Object?>? body,
    bool useAnonAuth = false,
  }) async {
    final bearer = useAnonAuth ? null : await _ensureFreshAccessToken();
    late final http.Response response;
    try {
      final headers = <String, String>{
        'apikey': _config.supabaseAnonKey,
        'accept': 'application/json',
        'content-type': 'application/json',
        if (bearer != null) 'authorization': 'Bearer $bearer',
      };
      if (method == 'POST') {
        response = await _client
            .post(uri, headers: headers, body: jsonEncode(body ?? const {}))
            .timeout(const Duration(seconds: 20));
      } else if (method == 'PUT') {
        response = await _client
            .put(uri, headers: headers, body: jsonEncode(body ?? const {}))
            .timeout(const Duration(seconds: 20));
      } else {
        response = await _client
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 20));
      }
    } on TimeoutException {
      throw const SupabaseSyncException(
        'Connection to Supabase timed out. Check your network and try again.',
      );
    } on Exception {
      throw const SupabaseSyncException(
        'Could not reach Supabase. Check your network and try again.',
      );
    }
    _checkStatus(response);
    if (response.body.trim().isEmpty) return const {};
    final decoded = jsonDecode(response.body);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return const {};
  }

  void _checkStatus(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    String? detail;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) {
        detail =
            (decoded['msg'] as String?) ??
            (decoded['error_description'] as String?) ??
            (decoded['message'] as String?) ??
            (decoded['error'] as String?);
      }
    } on FormatException {
      // Ignore unparseable body.
    }
    throw SupabaseSyncException(
      (detail != null && detail.trim().isNotEmpty)
          ? detail.trim()
          : 'Supabase returned HTTP ${response.statusCode}.',
    );
  }
}
