import 'dart:async';

import 'package:flutter/material.dart';

import '../data/mistake_store.dart';
import '../domain/practice_queue.dart';
import '../features/cloud/cloud_account_sheet.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/library/library_screen.dart';
import '../features/library/mistake_detail_screen.dart';
import '../features/library/mistake_editor_screen.dart';
import '../features/practice/practice_screen.dart';
import '../models/mistake.dart';
import '../services/supabase_sync_service.dart';
import 'app_scope.dart';
import 'app_theme.dart';
import 'widgets.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.services});

  final AppServices services;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _index = 0;
  Timer? _reviewTimer;
  Future<void> _widgetSync = Future<void>.value();
  PracticeRequest? _practiceRequest;
  int _requestNonce = 0;

  AppServices get _services => widget.services;
  MistakeStore get _store => _services.mistakeStore;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleNextReviewRefresh();
    unawaited(_syncWidget());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshDueReviews());
    }
  }

  Future<void> _refreshDueReviews() async {
    await _store.refreshDueReviews();
    if (!mounted) return;
    _scheduleNextReviewRefresh();
  }

  void _scheduleNextReviewRefresh() {
    _reviewTimer?.cancel();
    final now = DateTime.now();
    final dueDates =
        _store.all
            .where((entry) => entry.reviewed && entry.reviewedAt != null)
            .map((entry) => entry.reviewedAt!.add(MistakeStore.reviewInterval))
            .where((date) => date.isAfter(now))
            .toList()
          ..sort();
    if (dueDates.isEmpty) return;
    _reviewTimer = Timer(dueDates.first.difference(now), () {
      if (mounted) unawaited(_refreshDueReviews());
    });
  }

  Future<void> _syncWidget() {
    _widgetSync = _widgetSync.then((_) async {
      try {
        await _services.syncDailyWidget();
      } catch (error) {
        debugPrint('Home-screen widget update failed: $error');
        if (mounted) {
          showSnack(context, 'Home-screen widget could not be updated.');
        }
      }
    });
    return _widgetSync;
  }

  Future<void> _afterDataChanged() async {
    if (!mounted) return;
    _scheduleNextReviewRefresh();
    await _syncWidget();
  }

  Future<void> _openAddMistake() async {
    final saved = await Navigator.of(context).push<Mistake?>(
      MaterialPageRoute<Mistake?>(
        builder: (_) => MistakeEditorScreen(store: _store),
      ),
    );
    if (saved != null) await _afterDataChanged();
  }

  Future<void> _openMistake(String id) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => MistakeDetailScreen(services: _services, mistakeId: id),
      ),
    );
    if (mounted) await _afterDataChanged();
  }

  Future<void> _openCloudSheet(SupabaseSyncService syncService) =>
      showCloudAccountSheet(context, syncService: syncService);

  void _startPractice(PracticeMode mode, {String? subjectId, String? topic}) {
    setState(() {
      _index = 2;
      _practiceRequest = PracticeRequest(
        nonce: ++_requestNonce,
        mode: mode,
        subjectId: subjectId,
        topic: topic,
      );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reviewTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 840;
    final compactAction = width < 460;
    final syncService = _services.supabaseSync;

    final addButton = compactAction
        ? IconButton.filled(
            key: const ValueKey('add-mistake-button'),
            tooltip: 'Add mistake',
            onPressed: _openAddMistake,
            icon: const Icon(Icons.add_rounded, size: 18),
          )
        : FilledButton(
            key: const ValueKey('add-mistake-button'),
            onPressed: _openAddMistake,
            child: const Text('Add mistake'),
          );

    final pages = [
      DashboardScreen(
        services: _services,
        onAddMistake: _openAddMistake,
        onOpenMistake: _openMistake,
        onOpenLibrary: () => setState(() => _index = 1),
        onStartPractice: _startPractice,
      ),
      LibraryScreen(
        services: _services,
        onAddMistake: _openAddMistake,
        onOpenMistake: _openMistake,
      ),
      PracticeScreen(services: _services, request: _practiceRequest),
    ];

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: colors.border),
        ),
        title: Text(
          'Mistake Log',
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.35,
          ),
        ),
        actions: [
          if (syncService != null)
            _CloudStatusButton(
              syncService: syncService,
              compact: compactAction,
              onPressed: () => _openCloudSheet(syncService),
            ),
          ValueListenableBuilder<ThemeMode>(
            valueListenable: _services.themeMode,
            builder: (context, mode, _) {
              final isLight = mode == ThemeMode.light;
              return IconButton(
                key: const ValueKey('theme-toggle-button'),
                tooltip: isLight
                    ? 'Switch to dark mode'
                    : 'Switch to light mode',
                onPressed: () => _services.setThemeMode(
                  isLight ? ThemeMode.dark : ThemeMode.light,
                ),
                icon: Icon(
                  isLight
                      ? Icons.dark_mode_outlined
                      : Icons.light_mode_outlined,
                  size: 18,
                ),
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 16),
            child: addButton,
          ),
        ],
      ),
      body: wide
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: _index,
                  onDestinationSelected: (value) =>
                      setState(() => _index = value),
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.grid_view_outlined),
                      selectedIcon: Icon(Icons.grid_view_rounded),
                      label: Text('Dashboard'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.layers_outlined),
                      selectedIcon: Icon(Icons.layers_rounded),
                      label: Text('Library'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.check_circle_outline_rounded),
                      selectedIcon: Icon(Icons.check_circle_rounded),
                      label: Text('Practice'),
                    ),
                  ],
                ),
                VerticalDivider(width: 1, color: colors.border),
                Expanded(
                  child: IndexedStack(index: _index, children: pages),
                ),
              ],
            )
          : IndexedStack(index: _index, children: pages),
      bottomNavigationBar: wide
          ? null
          : DecoratedBox(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: colors.border)),
              ),
              child: NavigationBar(
                selectedIndex: _index,
                onDestinationSelected: (value) =>
                    setState(() => _index = value),
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.grid_view_outlined),
                    selectedIcon: Icon(Icons.grid_view_rounded),
                    label: 'Dashboard',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.layers_outlined),
                    selectedIcon: Icon(Icons.layers_rounded),
                    label: 'Library',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.check_circle_outline_rounded),
                    selectedIcon: Icon(Icons.check_circle_rounded),
                    label: 'Practice',
                  ),
                ],
              ),
            ),
    );
  }
}

class _CloudStatusButton extends StatelessWidget {
  const _CloudStatusButton({
    required this.syncService,
    required this.compact,
    required this.onPressed,
  });

  final SupabaseSyncService syncService;
  final bool compact;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return AnimatedBuilder(
      animation: syncService,
      builder: (context, _) {
        final dotColor = syncService.lastError != null
            ? colors.danger
            : syncService.isAuthenticated
            ? colors.success
            : syncService.isSupabaseConfigured
            ? colors.textMuted
            : colors.borderStrong;
        final label = syncService.isSyncing
            ? 'Syncing'
            : syncService.isAuthenticated
            ? 'Synced'
            : 'Cloud';

        if (compact) {
          return IconButton(
            key: const ValueKey('cloud-sync-button'),
            tooltip: 'Cloud & AI ($label)',
            onPressed: onPressed,
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.cloud_outlined, size: 19),
                Positioned(
                  right: -1,
                  top: -1,
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.only(right: 4),
          child: TextButton(
            key: const ValueKey('cloud-sync-button'),
            onPressed: onPressed,
            style: TextButton.styleFrom(
              foregroundColor: colors.textMuted,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
