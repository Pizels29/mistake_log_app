import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/app_theme.dart';
import '../../app/widgets.dart';
import '../../core/formatting.dart';
import '../../data/mistake_store.dart';
import '../../domain/mastery.dart';
import '../../models/mistake.dart';
import '../../models/mistake_class.dart';
import 'collections_sheet.dart';
import 'mistake_editor_screen.dart';

enum _LibrarySort {
  newest,
  oldest,
  priority,
  nextReview,
  mastery;

  String get label => switch (this) {
    newest => 'Newest',
    oldest => 'Oldest',
    priority => 'Priority',
    nextReview => 'Next review',
    mastery => 'Mastery',
  };
}

enum _CardAction { edit, collections, toggleArchived, delete }

class _LibraryFilters {
  const _LibraryFilters({
    this.topic,
    this.tag,
    this.difficulty,
    this.mastery,
    this.showArchived = false,
  });

  final String? topic;
  final String? tag;
  final MistakeDifficulty? difficulty;
  final MasteryStatus? mastery;
  final bool showArchived;

  bool get isActive =>
      topic != null ||
      tag != null ||
      difficulty != null ||
      mastery != null ||
      showArchived;

  int get activeCount =>
      (topic != null ? 1 : 0) +
      (tag != null ? 1 : 0) +
      (difficulty != null ? 1 : 0) +
      (mastery != null ? 1 : 0) +
      (showArchived ? 1 : 0);
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    required this.services,
    required this.onAddMistake,
    required this.onOpenMistake,
  });

  final AppServices services;
  final VoidCallback onAddMistake;
  final ValueChanged<String> onOpenMistake;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  static const _pageSize = 30;
  static const _calculator = MasteryCalculator();

  final _searchController = TextEditingController();
  String _query = '';
  String? _subjectId;
  _LibraryFilters _filters = const _LibraryFilters();
  _LibrarySort _sort = _LibrarySort.newest;
  int _visibleCount = _pageSize;

  MistakeStore get _store => widget.services.mistakeStore;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _updateFilters(VoidCallback change) {
    setState(() {
      change();
      _visibleCount = _pageSize;
    });
  }

  void _clearFilters() {
    _updateFilters(() {
      _filters = _LibraryFilters(showArchived: _filters.showArchived);
    });
  }

  Future<void> _syncWidgetSilently() async {
    try {
      await widget.services.syncDailyWidget();
    } catch (error) {
      debugPrint('Home-screen widget update failed: $error');
    }
  }

  Future<void> _openFilters() async {
    final all = _store.all;
    final topics = _subjectId != null
        ? _store.topicsFor(_subjectId!)
        : {
            for (final mistake in all)
              if (mistake.topic.trim().isNotEmpty) mistake.topic.trim(),
          }.toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final result = await showModalBottomSheet<_LibraryFilters>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _FilterSheet(
        topics: topics,
        tags: _store.allTags,
        initial: _filters,
      ),
    );
    if (result != null && mounted) {
      _updateFilters(() => _filters = result);
    }
  }

  Future<void> _openCollections() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => CollectionsSheet(store: _store),
    );
  }

  Future<void> _pickCollections(Mistake mistake) async {
    final selected = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => CollectionsSheet(
        store: _store,
        selected: mistake.collectionIds.toSet(),
      ),
    );
    if (selected == null) return;
    try {
      await _store.setMistakeCollections(mistake, selected);
    } catch (error) {
      if (mounted) showSnack(context, errorMessage(error));
    }
  }

  Future<void> _editMistake(Mistake mistake) async {
    final saved = await Navigator.of(context).push<Mistake?>(
      MaterialPageRoute<Mistake?>(
        builder: (_) => MistakeEditorScreen(store: _store, mistake: mistake),
      ),
    );
    if (saved != null) await _syncWidgetSilently();
  }

  Future<void> _toggleArchived(Mistake mistake) async {
    await _store.setReviewed(mistake, !mistake.reviewed);
    await _syncWidgetSilently();
    if (mounted) {
      showSnack(
        context,
        mistake.reviewed ? 'Mistake restored.' : 'Mistake archived.',
      );
    }
  }

  Future<void> _deleteMistake(Mistake mistake) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete this mistake?',
      message:
          'The question, notes, and saved analysis for this mistake will be '
          'removed. Practice attempts stay in your history. This cannot be '
          'undone.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    try {
      await _store.deleteMistake(mistake.id);
      await widget.services.analysisStore.removeAnalysis(mistake.id);
      await _syncWidgetSilently();
      if (mounted) showSnack(context, 'Mistake deleted.');
    } catch (error) {
      if (mounted) showSnack(context, 'Mistake could not be deleted.');
    }
  }

  void _handleAction(_CardAction action, Mistake mistake) {
    switch (action) {
      case _CardAction.edit:
        _editMistake(mistake);
      case _CardAction.collections:
        _pickCollections(mistake);
      case _CardAction.toggleArchived:
        _toggleArchived(mistake);
      case _CardAction.delete:
        _deleteMistake(mistake);
    }
  }

  int _priorityWeight(MistakePriority priority) => switch (priority) {
    MistakePriority.high => 3,
    MistakePriority.normal => 2,
    MistakePriority.low => 1,
  };

  int _masteryRank(MasteryStatus status) => switch (status) {
    MasteryStatus.learning => 0,
    MasteryStatus.fresh => 1,
    MasteryStatus.reviewing => 2,
    MasteryStatus.mastered => 3,
  };

  @override
  Widget build(BuildContext context) {
    final services = widget.services;
    final store = services.mistakeStore;
    final practiceStore = services.practiceStore;
    final listenable = Listenable.merge([
      store.changes,
      store.classesChanges,
      if (store.collectionsChanges != null) store.collectionsChanges!,
      practiceStore.attemptsChanges,
    ]);

    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final colors = AppColors.of(context);
        final theme = Theme.of(context);
        final all = store.all;
        final classes = store.classes;
        final subjectNames = {
          for (final subject in classes) subject.id: subject.name,
        };
        final attempts = practiceStore.attempts;
        final now = DateTime.now();
        final snapshots = _calculator.snapshotsByQuestion(attempts, now: now);

        MasteryStatus statusFor(Mistake mistake) =>
            snapshots[mistake.id]?.status ?? MasteryStatus.fresh;

        final query = _query.trim().toLowerCase();
        final filtered = all.where((mistake) {
          if (!_filters.showArchived && mistake.reviewed) return false;
          if (_subjectId != null && mistake.classId != _subjectId) return false;
          if (_filters.topic != null &&
              mistake.topic.trim().toLowerCase() !=
                  _filters.topic!.trim().toLowerCase()) {
            return false;
          }
          if (_filters.tag != null &&
              !mistake.tags.any(
                (tag) =>
                    tag.trim().toLowerCase() == _filters.tag!.toLowerCase(),
              )) {
            return false;
          }
          if (_filters.difficulty != null &&
              mistake.difficulty != _filters.difficulty) {
            return false;
          }
          if (_filters.mastery != null && statusFor(mistake) != _filters.mastery) {
            return false;
          }
          if (query.isNotEmpty) {
            final haystack = [
              mistake.description,
              mistake.topic,
              mistake.originalAnswer ?? '',
              mistake.whyWrong ?? '',
              mistake.notes ?? '',
              subjectNames[mistake.classId] ?? 'Unassigned',
              ...mistake.tags,
            ].join(' ').toLowerCase();
            if (!haystack.contains(query)) return false;
          }
          return true;
        }).toList();

        filtered.sort((a, b) {
          switch (_sort) {
            case _LibrarySort.newest:
              return b.createdAt.compareTo(a.createdAt);
            case _LibrarySort.oldest:
              return a.createdAt.compareTo(b.createdAt);
            case _LibrarySort.priority:
              final byPriority = _priorityWeight(
                b.priority,
              ).compareTo(_priorityWeight(a.priority));
              if (byPriority != 0) return byPriority;
              return b.createdAt.compareTo(a.createdAt);
            case _LibrarySort.nextReview:
              final aDue = snapshots[a.id]?.dueAt ?? DateTime(2000);
              final bDue = snapshots[b.id]?.dueAt ?? DateTime(2000);
              return aDue.compareTo(bDue);
            case _LibrarySort.mastery:
              final byRank = _masteryRank(
                statusFor(a),
              ).compareTo(_masteryRank(statusFor(b)));
              if (byRank != 0) return byRank;
              final aAccuracy = snapshots[a.id]?.accuracy ?? 0;
              final bAccuracy = snapshots[b.id]?.accuracy ?? 0;
              return aAccuracy.compareTo(bAccuracy);
          }
        });

        final visible = filtered.take(_visibleCount).toList();
        final remaining = filtered.length - visible.length;
        final activeCount = all.where((mistake) => !mistake.reviewed).length;
        final archivedCount = all.length - activeCount;
        final hasAnyMistakes = all.isNotEmpty;

        return ListView(
          padding: EdgeInsets.zero,
          children: [
            PageWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Library',
                              style: theme.textTheme.headlineMedium,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '$activeCount active · $archivedCount archived',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        key: const ValueKey('library-collections-button'),
                        onPressed: _openCollections,
                        icon: const Icon(Icons.folder_outlined, size: 17),
                        label: const Text('Collections'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final search = TextField(
                        key: const ValueKey('library-search-field'),
                        controller: _searchController,
                        onChanged: (value) =>
                            _updateFilters(() => _query = value),
                        decoration: InputDecoration(
                          hintText: 'Search questions, topics, tags…',
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            size: 19,
                          ),
                          suffixIcon: _query.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear search',
                                  onPressed: () {
                                    _searchController.clear();
                                    _updateFilters(() => _query = '');
                                  },
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                  ),
                                ),
                        ),
                      );
                      final filterButton = OutlinedButton.icon(
                        key: const ValueKey('library-filter-button'),
                        onPressed: _openFilters,
                        icon: const Icon(Icons.tune_rounded, size: 17),
                        label: Text(
                          _filters.activeCount == 0
                              ? 'Filters'
                              : 'Filters (${_filters.activeCount})',
                        ),
                      );
                      final sortButton = PopupMenuButton<_LibrarySort>(
                        key: const ValueKey('library-sort-button'),
                        tooltip: 'Sort',
                        onSelected: (value) => setState(() => _sort = value),
                        itemBuilder: (context) => [
                          for (final value in _LibrarySort.values)
                            PopupMenuItem<_LibrarySort>(
                              value: value,
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 18,
                                    child: value == _sort
                                        ? Icon(
                                            Icons.check_rounded,
                                            size: 16,
                                            color: colors.accent,
                                          )
                                        : null,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(value.label),
                                ],
                              ),
                            ),
                        ],
                        child: Container(
                          height: 44,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: colors.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: colors.borderStrong),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.swap_vert_rounded,
                                size: 17,
                                color: colors.textMuted,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                _sort.label,
                                style: theme.textTheme.labelLarge,
                              ),
                              const SizedBox(width: 2),
                              Icon(
                                Icons.arrow_drop_down_rounded,
                                size: 18,
                                color: colors.textMuted,
                              ),
                            ],
                          ),
                        ),
                      );
                      if (constraints.maxWidth < 620) {
                        return Column(
                          children: [
                            search,
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(child: filterButton),
                                const SizedBox(width: 8),
                                sortButton,
                              ],
                            ),
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: search),
                          const SizedBox(width: 10),
                          filterButton,
                          const SizedBox(width: 8),
                          sortButton,
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _SubjectChip(
                          label: 'All subjects',
                          selected: _subjectId == null,
                          onTap: () => _updateFilters(() => _subjectId = null),
                        ),
                        for (final MistakeClass subject in classes)
                          _SubjectChip(
                            label: subject.name,
                            selected: _subjectId == subject.id,
                            onTap: () => _updateFilters(() {
                              _subjectId = _subjectId == subject.id
                                  ? null
                                  : subject.id;
                              _filters = _LibraryFilters(
                                tag: _filters.tag,
                                difficulty: _filters.difficulty,
                                mastery: _filters.mastery,
                                showArchived: _filters.showArchived,
                              );
                            }),
                          ),
                      ],
                    ),
                  ),
                  if (_filters.isActive) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (_filters.topic != null)
                          _ActiveFilterChip(
                            label: 'Topic: ${_filters.topic}',
                            onRemoved: () => _updateFilters(
                              () => _filters = _LibraryFilters(
                                tag: _filters.tag,
                                difficulty: _filters.difficulty,
                                mastery: _filters.mastery,
                                showArchived: _filters.showArchived,
                              ),
                            ),
                          ),
                        if (_filters.tag != null)
                          _ActiveFilterChip(
                            label: 'Tag: ${_filters.tag}',
                            onRemoved: () => _updateFilters(
                              () => _filters = _LibraryFilters(
                                topic: _filters.topic,
                                difficulty: _filters.difficulty,
                                mastery: _filters.mastery,
                                showArchived: _filters.showArchived,
                              ),
                            ),
                          ),
                        if (_filters.difficulty != null)
                          _ActiveFilterChip(
                            label: 'Difficulty: ${_filters.difficulty!.label}',
                            onRemoved: () => _updateFilters(
                              () => _filters = _LibraryFilters(
                                topic: _filters.topic,
                                tag: _filters.tag,
                                mastery: _filters.mastery,
                                showArchived: _filters.showArchived,
                              ),
                            ),
                          ),
                        if (_filters.mastery != null)
                          _ActiveFilterChip(
                            label: 'Mastery: ${_filters.mastery!.label}',
                            onRemoved: () => _updateFilters(
                              () => _filters = _LibraryFilters(
                                topic: _filters.topic,
                                tag: _filters.tag,
                                difficulty: _filters.difficulty,
                                showArchived: _filters.showArchived,
                              ),
                            ),
                          ),
                        if (_filters.showArchived)
                          _ActiveFilterChip(
                            label: 'Archived shown',
                            onRemoved: () => _updateFilters(
                              () => _filters = _LibraryFilters(
                                topic: _filters.topic,
                                tag: _filters.tag,
                                difficulty: _filters.difficulty,
                                mastery: _filters.mastery,
                              ),
                            ),
                          ),
                        TextButton(
                          onPressed: _clearFilters,
                          child: const Text('Clear filters'),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    filtered.isEmpty
                        ? (hasAnyMistakes
                              ? 'No mistakes match these filters.'
                              : 'No mistakes yet.')
                        : '${filtered.length} '
                              '${filtered.length == 1 ? 'mistake' : 'mistakes'}',
                    style: theme.textTheme.labelMedium,
                  ),
                  const SizedBox(height: 10),
                  if (!hasAnyMistakes)
                    SurfaceCard(
                      child: EmptyState(
                        icon: Icons.library_books_outlined,
                        title: 'Your library is empty',
                        message:
                            'Add a mistake from class or homework to start '
                            'building your review library.',
                        action: FilledButton.icon(
                          key: const ValueKey('library-empty-add-button'),
                          onPressed: widget.onAddMistake,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Add mistake'),
                        ),
                      ),
                    )
                  else if (filtered.isEmpty)
                    SurfaceCard(
                      child: EmptyState(
                        icon: Icons.search_off_rounded,
                        title: 'No matching mistakes',
                        message:
                            'Try another search, subject, or filter. Archived '
                            'mistakes stay hidden until you turn on '
                            '“Show archived”.',
                        action: OutlinedButton(
                          onPressed: () {
                            _searchController.clear();
                            _updateFilters(() {
                              _query = '';
                              _subjectId = null;
                              _filters = const _LibraryFilters();
                            });
                          },
                          child: const Text('Clear search and filters'),
                        ),
                      ),
                    )
                  else ...[
                    for (final mistake in visible)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _MistakeCard(
                          mistake: mistake,
                          subjectName:
                              subjectNames[mistake.classId] ?? 'Unassigned',
                          status: statusFor(mistake),
                          snapshot: snapshots[mistake.id],
                          now: now,
                          onOpen: () => widget.onOpenMistake(mistake.id),
                          onAction: (action) => _handleAction(action, mistake),
                        ),
                      ),
                    if (remaining > 0)
                      Center(
                        child: OutlinedButton(
                          key: const ValueKey('library-show-more-button'),
                          onPressed: () => setState(
                            () => _visibleCount += _pageSize,
                          ),
                          child: Text(
                            'Show more ($remaining remaining)',
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SubjectChip extends StatelessWidget {
  const _SubjectChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 7),
    child: ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
    ),
  );
}

class _ActiveFilterChip extends StatelessWidget {
  const _ActiveFilterChip({required this.label, required this.onRemoved});

  final String label;
  final VoidCallback onRemoved;

  @override
  Widget build(BuildContext context) => InputChip(
    label: Text(label),
    onDeleted: onRemoved,
    deleteButtonTooltipMessage: 'Remove filter',
    visualDensity: VisualDensity.compact,
  );
}

class _MistakeCard extends StatelessWidget {
  const _MistakeCard({
    required this.mistake,
    required this.subjectName,
    required this.status,
    required this.snapshot,
    required this.now,
    required this.onOpen,
    required this.onAction,
  });

  final Mistake mistake;
  final String subjectName;
  final MasteryStatus status;
  final MasterySnapshot? snapshot;
  final DateTime now;
  final VoidCallback onOpen;
  final ValueChanged<_CardAction> onAction;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    final attempts = snapshot?.attempts ?? 0;
    final dueAt = snapshot?.dueAt;
    final statusLine = attempts == 0
        ? 'Not practiced yet'
        : snapshot!.isDueAt(now)
        ? '$attempts ${attempts == 1 ? 'review' : 'reviews'} · Due now'
        : '$attempts ${attempts == 1 ? 'review' : 'reviews'} · Next ${formatShortDate(dueAt!)}';
    final photo = mistake.photoBytes;
    return SurfaceCard(
      onTap: onOpen,
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (photo != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.memory(
                photo,
                width: 54,
                height: 54,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 5,
                          children: [
                            Pill(label: subjectName, color: colors.accent),
                            masteryPill(context, status),
                            if (mistake.reviewed)
                              const Pill(
                                label: 'Archived',
                                icon: Icons.archive_outlined,
                              ),
                            if (mistake.difficulty != null)
                              Pill(label: mistake.difficulty!.label),
                            if (mistake.priority == MistakePriority.high)
                              Pill(
                                label: 'High priority',
                                color: colors.warning,
                              ),
                          ],
                        ),
                      ),
                    ),
                    PopupMenuButton<_CardAction>(
                      key: ValueKey('mistake-menu-${mistake.id}'),
                      tooltip: 'More actions',
                      icon: Icon(
                        Icons.more_horiz_rounded,
                        size: 20,
                        color: colors.textMuted,
                      ),
                      padding: EdgeInsets.zero,
                      onSelected: onAction,
                      itemBuilder: (context) => [
                        const PopupMenuItem(
                          value: _CardAction.edit,
                          child: _MenuRow(
                            icon: Icons.edit_outlined,
                            label: 'Edit',
                          ),
                        ),
                        const PopupMenuItem(
                          value: _CardAction.collections,
                          child: _MenuRow(
                            icon: Icons.folder_outlined,
                            label: 'Collections',
                          ),
                        ),
                        PopupMenuItem(
                          value: _CardAction.toggleArchived,
                          child: _MenuRow(
                            icon: mistake.reviewed
                                ? Icons.unarchive_outlined
                                : Icons.archive_outlined,
                            label: mistake.reviewed ? 'Restore' : 'Archive',
                          ),
                        ),
                        const PopupMenuItem(
                          value: _CardAction.delete,
                          child: _MenuRow(
                            icon: Icons.delete_outline_rounded,
                            label: 'Delete',
                            destructive: true,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text(
                    mistake.displayPrompt,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(height: 1.4),
                  ),
                ),
                if (mistake.topic.trim().isNotEmpty ||
                    mistake.tags.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 5,
                    children: [
                      if (mistake.topic.trim().isNotEmpty)
                        Pill(
                          label: mistake.topic.trim(),
                          icon: Icons.sell_outlined,
                        ),
                      for (final tag in mistake.tags.take(4)) TagPill(label: tag),
                      if (mistake.tags.length > 4)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            '+${mistake.tags.length - 4}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 11,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  '${formatRelativeDate(mistake.createdAt)} · $statusLine',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.label,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final tint = destructive ? colors.danger : colors.textMuted;
    return Row(
      children: [
        Icon(icon, size: 17, color: tint),
        const SizedBox(width: 9),
        Text(
          label,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: destructive ? colors.danger : colors.text,
          ),
        ),
      ],
    );
  }
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({
    required this.topics,
    required this.tags,
    required this.initial,
  });

  final List<String> topics;
  final List<String> tags;
  final _LibraryFilters initial;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late String _topic;
  late String? _tag;
  late MistakeDifficulty? _difficulty;
  late MasteryStatus? _mastery;
  late bool _showArchived;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    final topicValue = initial.topic ?? '';
    _topic = widget.topics.any((topic) => topic == topicValue)
        ? topicValue
        : '';
    _tag = widget.tags.contains(initial.tag) ? initial.tag : null;
    _difficulty = initial.difficulty;
    _mastery = initial.mastery;
    _showArchived = initial.showArchived;
  }

  void _reset() {
    setState(() {
      _topic = '';
      _tag = null;
      _difficulty = null;
      _mastery = null;
      _showArchived = false;
    });
  }

  void _apply() {
    Navigator.of(context).pop(
      _LibraryFilters(
        topic: _topic.isEmpty ? null : _topic,
        tag: _tag,
        difficulty: _difficulty,
        mastery: _mastery,
        showArchived: _showArchived,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.borderStrong,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text('Filters', style: theme.textTheme.titleLarge),
                  ),
                  TextButton(onPressed: _reset, child: const Text('Reset')),
                ],
              ),
              const SizedBox(height: 8),
              Text('Topic', style: theme.textTheme.labelMedium),
              const SizedBox(height: 6),
              if (widget.topics.isEmpty)
                Text(
                  'No topics saved for this subject yet.',
                  style: theme.textTheme.bodySmall,
                )
              else
                DropdownButtonFormField<String>(
                  key: const ValueKey('filter-topic-field'),
                  initialValue: _topic,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Topic'),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Any topic')),
                    for (final topic in widget.topics)
                      DropdownMenuItem(value: topic, child: Text(topic)),
                  ],
                  onChanged: (value) => setState(() => _topic = value ?? ''),
                ),
              if (widget.tags.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text('Tag', style: theme.textTheme.labelMedium),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 7,
                  runSpacing: 6,
                  children: [
                    for (final tag in widget.tags)
                      ChoiceChip(
                        label: Text(tag),
                        selected: _tag == tag,
                        showCheckmark: false,
                        onSelected: (_) =>
                            setState(() => _tag = _tag == tag ? null : tag),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              Text('Difficulty', style: theme.textTheme.labelMedium),
              const SizedBox(height: 6),
              Wrap(
                spacing: 7,
                runSpacing: 6,
                children: [
                  for (final difficulty in MistakeDifficulty.values)
                    ChoiceChip(
                      label: Text(difficulty.label),
                      selected: _difficulty == difficulty,
                      showCheckmark: false,
                      onSelected: (_) => setState(
                        () => _difficulty = _difficulty == difficulty
                            ? null
                            : difficulty,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text('Mastery', style: theme.textTheme.labelMedium),
              const SizedBox(height: 6),
              Wrap(
                spacing: 7,
                runSpacing: 6,
                children: [
                  for (final status in MasteryStatus.values)
                    ChoiceChip(
                      label: Text(status.label),
                      selected: _mastery == status,
                      showCheckmark: false,
                      onSelected: (_) => setState(
                        () => _mastery = _mastery == status ? null : status,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                key: const ValueKey('filter-show-archived-switch'),
                contentPadding: EdgeInsets.zero,
                title: Text('Show archived', style: theme.textTheme.titleSmall),
                subtitle: Text(
                  'Include archived mistakes in this list.',
                  style: theme.textTheme.bodySmall,
                ),
                value: _showArchived,
                onChanged: (value) => setState(() => _showArchived = value),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('apply-filters-button'),
                  onPressed: _apply,
                  child: const Text('Apply filters'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
