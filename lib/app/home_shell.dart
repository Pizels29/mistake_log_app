import 'dart:async';

import 'package:flutter/material.dart';

import '../data/mistake_store.dart';
import '../domain/practice_queue.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/library/library_screen.dart';
import '../features/library/mistake_detail_screen.dart';
import '../features/library/mistake_editor_screen.dart';
import '../features/practice/practice_screen.dart';
import '../models/mistake.dart';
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
    final compactAction = width < 430;

    final addButton = compactAction
        ? IconButton.filled(
            key: const ValueKey('add-mistake-button'),
            tooltip: 'Add mistake',
            onPressed: _openAddMistake,
            icon: const Icon(Icons.add_rounded, size: 20),
          )
        : FilledButton.icon(
            key: const ValueKey('add-mistake-button'),
            onPressed: _openAddMistake,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add mistake'),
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
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: colors.accent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                Icons.auto_stories_rounded,
                size: 15,
                color: colors.onAccent,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                'Mistake Log',
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontSize: 16, letterSpacing: -0.3),
              ),
            ),
          ],
        ),
        actions: [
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
                  size: 20,
                ),
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.only(left: 2, right: 14),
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
                      icon: Icon(Icons.space_dashboard_outlined),
                      selectedIcon: Icon(Icons.space_dashboard_rounded),
                      label: Text('Dashboard'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.library_books_outlined),
                      selectedIcon: Icon(Icons.library_books_rounded),
                      label: Text('Library'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.school_outlined),
                      selectedIcon: Icon(Icons.school_rounded),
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
          : NavigationBar(
              selectedIndex: _index,
              onDestinationSelected: (value) => setState(() => _index = value),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.space_dashboard_outlined),
                  selectedIcon: Icon(Icons.space_dashboard_rounded),
                  label: 'Dashboard',
                ),
                NavigationDestination(
                  icon: Icon(Icons.library_books_outlined),
                  selectedIcon: Icon(Icons.library_books_rounded),
                  label: 'Library',
                ),
                NavigationDestination(
                  icon: Icon(Icons.school_outlined),
                  selectedIcon: Icon(Icons.school_rounded),
                  label: 'Practice',
                ),
              ],
            ),
    );
  }
}
