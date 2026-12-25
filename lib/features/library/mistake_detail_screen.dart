import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/app_theme.dart';
import '../../app/widgets.dart';
import '../../core/formatting.dart';
import '../../domain/mastery.dart';
import '../../domain/practice_queue.dart';
import '../../models/ai_models.dart';
import '../../models/mistake.dart';
import '../../models/practice_item.dart';
import '../practice/practice_session_screen.dart';
import '../practice/question_generation_screen.dart';
import 'collections_sheet.dart';
import 'mistake_editor_screen.dart';

enum _DetailAction { archive, delete }

class MistakeDetailScreen extends StatefulWidget {
  const MistakeDetailScreen({
    super.key,
    required this.services,
    required this.mistakeId,
  });

  final AppServices services;
  final String mistakeId;

  @override
  State<MistakeDetailScreen> createState() => _MistakeDetailScreenState();
}

class _MistakeDetailScreenState extends State<MistakeDetailScreen> {
  static const _calculator = MasteryCalculator();

  bool _analyzing = false;
  bool _explaining = false;
  String? _analysisError;
  String? _explainError;
  String? _explanation;
  ExplanationStyle _style = ExplanationStyle.simple;
  ExplanationStyle? _explanationStyle;

  AppServices get _services => widget.services;

  Future<void> _syncWidgetSilently() async {
    try {
      await _services.syncDailyWidget();
    } catch (error) {
      debugPrint('Home-screen widget update failed: $error');
    }
  }

  Future<void> _edit(Mistake mistake) async {
    final saved = await Navigator.of(context).push<Mistake?>(
      MaterialPageRoute<Mistake?>(
        builder: (_) => MistakeEditorScreen(
          store: _services.mistakeStore,
          mistake: mistake,
        ),
      ),
    );
    if (saved != null) await _syncWidgetSilently();
  }

  Future<void> _toggleArchive(Mistake mistake) async {
    await _services.mistakeStore.setReviewed(mistake, !mistake.reviewed);
    await _syncWidgetSilently();
    if (mounted) {
      showSnack(
        context,
        mistake.reviewed ? 'Mistake restored.' : 'Mistake archived.',
      );
    }
  }

  Future<void> _delete(Mistake mistake) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete this mistake?',
      message:
          'The question, notes, and saved analysis will be removed. Practice '
          'attempts stay in your history. This cannot be undone.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    try {
      await _services.mistakeStore.deleteMistake(mistake.id);
      await _services.analysisStore.removeAnalysis(mistake.id);
      await _syncWidgetSilently();
      if (mounted) {
        Navigator.of(context).pop();
        showSnack(context, 'Mistake deleted.');
      }
    } catch (error) {
      if (mounted) showSnack(context, 'Mistake could not be deleted.');
    }
  }

  Future<void> _pickCollections(Mistake mistake) async {
    if (_services.mistakeStore.collectionsBox == null) return;
    final selected = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => CollectionsSheet(
        store: _services.mistakeStore,
        selected: mistake.collectionIds.toSet(),
      ),
    );
    if (selected == null) return;
    try {
      await _services.mistakeStore.setMistakeCollections(mistake, selected);
    } catch (error) {
      if (mounted) showSnack(context, errorMessage(error));
    }
  }

  void _practiceThis(Mistake mistake) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PracticeSessionScreen(
          services: _services,
          items: [PracticeItem.fromMistake(mistake)],
          mode: PracticeMode.all,
        ),
      ),
    );
  }

  void _generateSimilar(Mistake mistake) {
    Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => QuestionGenerationScreen(
          classes: _services.mistakeStore.classes,
          store: _services.practiceStore,
          generator: _services.questionGenerator,
          initialClassId: mistake.classId,
          sourceMistake: mistake,
        ),
      ),
    );
  }

  Future<void> _analyze(Mistake mistake, String subjectName) async {
    if (_analyzing) return;
    setState(() {
      _analyzing = true;
      _analysisError = null;
    });
    try {
      final attempts = _services.practiceStore.attemptsFor(mistake.id);
      final analysis = await _services.aiService.analyzeMistake(
        mistake: mistake,
        subjectName: subjectName,
        attempts: attempts,
        refresh: true,
      );
      await _services.analysisStore.saveAnalysis(mistake.id, analysis);
      if (!mounted) return;
      setState(() => _analyzing = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _analyzing = false;
        _analysisError = errorMessage(error);
      });
    }
  }

  Future<void> _explain(Mistake mistake, String subjectName) async {
    if (_explaining) return;
    final style = _style;
    setState(() {
      _explaining = true;
      _explainError = null;
    });
    try {
      final text = await _services.aiService.explainMistake(
        mistake: mistake,
        subjectName: subjectName,
        style: style,
        refresh: true,
      );
      if (!mounted) return;
      setState(() {
        _explanation = text;
        _explanationStyle = style;
        _explaining = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _explaining = false;
        _explainError = errorMessage(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = _services.mistakeStore;
    final practiceStore = _services.practiceStore;
    final listenable = Listenable.merge([
      store.changes,
      store.classesChanges,
      if (store.collectionsChanges != null) store.collectionsChanges!,
      practiceStore.attemptsChanges,
      _services.analysisStore.changes,
      if (_services.supabaseSync != null) _services.supabaseSync!,
    ]);

    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final colors = AppColors.of(context);
        final mistake = store.all
            .where((entry) => entry.id == widget.mistakeId)
            .firstOrNull;
        if (mistake == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Mistake')),
            body: const EmptyState(
              icon: Icons.delete_outline_rounded,
              title: 'This mistake no longer exists',
              message: 'It may have been deleted from another screen.',
            ),
          );
        }
        final subjectName = store.classNameFor(mistake.classId);
        final attempts = practiceStore.attemptsFor(mistake.id);
        final now = DateTime.now();
        final snapshot = _calculator.snapshot(attempts, now: now);
        final analysis = _services.analysisStore.analysisFor(mistake.id);
        final collections = {
          for (final collection in store.collections)
            collection.id: collection.name,
        };
        final collectionNames = [
          for (final id in mistake.collectionIds)
            if (collections[id] != null) collections[id]!,
        ];
        final configured = _services.aiService.isConfigured;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Mistake'),
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Divider(height: 1, color: colors.border),
            ),
            actions: [
              IconButton(
                key: const ValueKey('detail-edit-button'),
                tooltip: 'Edit mistake',
                onPressed: () => _edit(mistake),
                icon: const Icon(Icons.edit_outlined, size: 18),
              ),
              PopupMenuButton<_DetailAction>(
                key: const ValueKey('detail-menu-button'),
                tooltip: 'More actions',
                onSelected: (action) {
                  switch (action) {
                    case _DetailAction.archive:
                      _toggleArchive(mistake);
                    case _DetailAction.delete:
                      _delete(mistake);
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: _DetailAction.archive,
                    child: Text(mistake.reviewed ? 'Restore' : 'Archive'),
                  ),
                  PopupMenuItem(
                    value: _DetailAction.delete,
                    child: Text(
                      'Delete',
                      style: TextStyle(color: colors.danger),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: SafeArea(
            top: false,
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                PageWidth(
                  maxWidth: 840,
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 40),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildOverviewCard(
                        context,
                        mistake,
                        subjectName,
                        snapshot,
                        now,
                        collectionNames,
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton(
                            key: const ValueKey('detail-practice-button'),
                            onPressed: () => _practiceThis(mistake),
                            child: const Text('Practice this'),
                          ),
                          OutlinedButton(
                            key: const ValueKey('detail-generate-button'),
                            onPressed: () => _generateSimilar(mistake),
                            child: const Text('Generate similar'),
                          ),
                          OutlinedButton(
                            key: const ValueKey('detail-collections-button'),
                            onPressed: () => _pickCollections(mistake),
                            child: Text(
                              collectionNames.isEmpty
                                  ? 'Add to collection'
                                  : 'Collections (${collectionNames.length})',
                            ),
                          ),
                          OutlinedButton(
                            key: const ValueKey('detail-archive-button'),
                            onPressed: () => _toggleArchive(mistake),
                            child: Text(
                              mistake.reviewed ? 'Restore' : 'Archive',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _buildAnswerCard(context, mistake),
                      const SizedBox(height: 14),
                      _buildReviewCard(context, snapshot, now),
                      const SizedBox(height: 14),
                      _buildAnalysisCard(
                        context,
                        mistake,
                        subjectName,
                        analysis,
                        configured,
                      ),
                      const SizedBox(height: 14),
                      _buildExplainCard(
                        context,
                        mistake,
                        subjectName,
                        configured,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildOverviewCard(
    BuildContext context,
    Mistake mistake,
    String subjectName,
    MasterySnapshot snapshot,
    DateTime now,
    List<String> collectionNames,
  ) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    final photo = mistake.photoBytes;
    final dueLine = snapshot.attempts == 0
        ? 'Not practiced yet'
        : snapshot.isDueAt(now)
        ? 'Due now'
        : 'Next review ${formatShortDate(snapshot.dueAt!)}';
    return SurfaceCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Pill(label: subjectName),
              masteryPill(context, snapshot.status),
              Pill(label: mistake.questionType.label),
              if (mistake.difficulty != null)
                Pill(label: mistake.difficulty!.label),
              if (mistake.priority != MistakePriority.normal)
                Pill(
                  label: '${mistake.priority.label} priority',
                  color: mistake.priority == MistakePriority.high
                      ? colors.warning
                      : null,
                ),
              if (mistake.reviewed) const Pill(label: 'Archived'),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            mistake.displayPrompt,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontSize: 20,
              height: 1.38,
            ),
          ),
          if (photo != null) ...[
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              height: 220,
              decoration: BoxDecoration(
                color: colors.surfaceRaised,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: colors.border),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.memory(photo, fit: BoxFit.contain),
              ),
            ),
          ],
          if (mistake.topic.trim().isNotEmpty ||
              mistake.tags.isNotEmpty ||
              collectionNames.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (mistake.topic.trim().isNotEmpty)
                  Pill(label: mistake.topic.trim()),
                for (final tag in mistake.tags) TagPill(label: tag),
                for (final name in collectionNames) Pill(label: name),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Text(
            'Added ${formatDate(mistake.createdAt)}'
            '${mistake.source == null ? '' : ' · ${mistake.source}'}'
            ' · $dueLine',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _infoSection(
    BuildContext context,
    String label,
    String? value, {
    int maxLines = 30,
  }) {
    if (value == null || value.trim().isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelMedium),
          const SizedBox(height: 4),
          Text(
            value.trim(),
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }

  Widget _buildAnswerCard(BuildContext context, Mistake mistake) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    final item = PracticeItem.fromMistake(mistake);
    final hasOptions = mistake.answerOptions.isNotEmpty;
    final expected = item.expectedAnswerText;
    final hasAnswerContent =
        hasOptions ||
        mistake.originalAnswer != null ||
        mistake.whyWrong != null ||
        mistake.explanation != null ||
        mistake.notes != null ||
        mistake.modelAnswer != null ||
        expected != 'No expected answer saved yet.';
    return SurfaceCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(
            title: 'Answer and review notes',
            subtitle:
                'Expected solution, your original attempt, and takeaways.',
          ),
          const SizedBox(height: 16),
          if (!hasAnswerContent)
            Text(
              'No answer details saved yet. Edit this mistake to add the '
              'expected answer, your original attempt, or an explanation.',
              style: theme.textTheme.bodySmall,
            )
          else ...[
            if (hasOptions) ...[
              Text('Answer options', style: theme.textTheme.labelMedium),
              const SizedBox(height: 8),
              for (var index = 0; index < mistake.answerOptions.length; index++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 18,
                        height: 18,
                        margin: const EdgeInsets.only(top: 1),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: mistake.correctOptionIndexes.contains(index)
                              ? colors.success.withValues(alpha: 0.14)
                              : colors.surfaceRaised,
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: mistake.correctOptionIndexes.contains(index)
                                ? colors.success
                                : colors.border,
                          ),
                        ),
                        child: Text(
                          String.fromCharCode(65 + index),
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: mistake.correctOptionIndexes.contains(index)
                                ? colors.success
                                : colors.textMuted,
                          ),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          mistake.answerOptions[index],
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight:
                                mistake.correctOptionIndexes.contains(index)
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
            ],
            _infoSection(context, 'Expected answer', expected),
            _infoSection(
              context,
              'Your original answer',
              mistake.originalAnswer,
            ),
            _infoSection(context, 'Why it went wrong', mistake.whyWrong),
            _infoSection(
              context,
              'Solution or explanation',
              mistake.explanation,
            ),
            _infoSection(context, 'Notes', mistake.notes),
          ],
        ],
      ),
    );
  }

  Widget _buildReviewCard(
    BuildContext context,
    MasterySnapshot snapshot,
    DateTime now,
  ) {
    final theme = Theme.of(context);
    final dueText = snapshot.attempts == 0
        ? 'Not scheduled'
        : snapshot.isDueAt(now)
        ? 'Due now'
        : formatDate(snapshot.dueAt!);
    final tiles = [
      ('Attempts', '${snapshot.attempts}'),
      (
        'Accuracy',
        snapshot.attempts == 0 ? '—' : formatPercent(snapshot.accuracy),
      ),
      ('Current streak', '${snapshot.currentStreak}'),
      ('Best streak', '${snapshot.bestStreak}'),
      ('Next review', dueText),
      ('Interval', snapshot.attempts == 0 ? '—' : '${snapshot.intervalDays}d'),
    ];
    return SurfaceCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(
            title: 'Mastery and review',
            subtitle:
                'Intervals expand with consecutive correct answers and reset '
                'after a miss.',
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 24,
            runSpacing: 14,
            children: [
              for (final tile in tiles)
                SizedBox(
                  width: 112,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tile.$1, style: theme.textTheme.labelMedium),
                      const SizedBox(height: 4),
                      Text(
                        tile.$2,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAnalysisCard(
    BuildContext context,
    Mistake mistake,
    String subjectName,
    MistakeAnalysis? analysis,
    bool configured,
  ) {
    final theme = Theme.of(context);
    return SurfaceCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(
            title: 'Diagnostic breakdown',
            subtitle:
                'Separates confirmed facts from your work and probable root '
                'causes.',
          ),
          const SizedBox(height: 14),
          if (analysis != null) ...[
            _AnalysisView(analysis: analysis),
            const SizedBox(height: 14),
          ],
          if (!configured)
            const MessageBanner(
              message:
                  'Diagnostic service is not connected. Configure Supabase in '
                  '.env or open Cloud settings.',
            )
          else ...[
            if (_analyzing)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 1.8),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Analyzing mistake…',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            if (_analysisError != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: MessageBanner(message: _analysisError!, isError: true),
              ),
            OutlinedButton(
              key: const ValueKey('detail-analyze-button'),
              onPressed: _analyzing
                  ? null
                  : () => _analyze(mistake, subjectName),
              child: Text(
                _analyzing
                    ? 'Analyzing…'
                    : analysis == null
                    ? 'Run analysis'
                    : 'Refresh analysis',
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildExplainCard(
    BuildContext context,
    Mistake mistake,
    String subjectName,
    bool configured,
  ) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    return SurfaceCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(
            title: 'Explanation',
            subtitle:
                'Generate a targeted walkthrough in the format you prefer.',
          ),
          const SizedBox(height: 14),
          if (!configured)
            Text(
              'Connect Supabase to generate step-by-step explanations.',
              style: theme.textTheme.bodySmall,
            )
          else ...[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final style in ExplanationStyle.values)
                  ChoiceChip(
                    key: ValueKey('explain-style-${style.name}'),
                    label: Text(style.shortLabel),
                    selected: _style == style,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _style = style),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            OutlinedButton(
              key: const ValueKey('detail-explain-button'),
              onPressed: _explaining
                  ? null
                  : () => _explain(mistake, subjectName),
              child: Text(
                _explaining
                    ? 'Writing explanation…'
                    : _explanation == null
                    ? 'Explain this'
                    : 'Explain again',
              ),
            ),
            if (_explainError != null) ...[
              const SizedBox(height: 12),
              MessageBanner(message: _explainError!, isError: true),
            ],
            if (_explanation != null) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colors.surfaceRaised,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Pill(label: _explanationStyle?.label ?? _style.label),
                    const SizedBox(height: 10),
                    Text(
                      _explanation!,
                      style: theme.textTheme.bodyMedium?.copyWith(height: 1.55),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _AnalysisView extends StatelessWidget {
  const _AnalysisView({required this.analysis});

  final MistakeAnalysis analysis;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceRaised,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(analysis.concept, style: theme.textTheme.titleMedium),
          const SizedBox(height: 3),
          Text(
            'Saved ${formatRelativeDate(analysis.generatedAt)}',
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
          ),
          const SizedBox(height: 16),
          _Block(
            title: 'Confirmed from your mistake',
            child: analysis.confirmedFacts.isEmpty
                ? Text(
                    'No confirmed facts were listed.',
                    style: theme.textTheme.bodySmall,
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final fact in analysis.confirmedFacts)
                        _Bullet(text: fact, dotColor: colors.success),
                    ],
                  ),
          ),
          _Block(
            title: 'Where the reasoning went wrong',
            child: Text(
              analysis.reasoningError,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.text,
                height: 1.5,
              ),
            ),
          ),
          _Block(
            title: 'Possible causes (not confirmed)',
            subtitle: 'Hypotheses to verify against your work.',
            child: analysis.likelyCauses.isEmpty
                ? Text(
                    'No likely causes were listed.',
                    style: theme.textTheme.bodySmall,
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final cause in analysis.likelyCauses)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: colors.surface,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: colors.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Pill(
                                label: cause.confidenceLabel,
                                color: cause.confidence == 'high'
                                    ? colors.warning
                                    : null,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                cause.text,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.text,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Evidence: ${cause.evidence}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
          if (analysis.missingPrerequisites.isNotEmpty)
            _Block(
              title: 'Missing prerequisites',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final item in analysis.missingPrerequisites)
                    _Bullet(text: item, dotColor: colors.warning),
                ],
              ),
            ),
          _Block(
            title: 'Suggested approach',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (
                  var index = 0;
                  index < analysis.suggestedApproach.length;
                  index++
                )
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 20,
                          child: Text(
                            '${index + 1}.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: colors.textMuted,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            analysis.suggestedApproach[index],
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.text,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (analysis.reviewTopics.isNotEmpty)
            _Block(
              title: 'Review next',
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final topic in analysis.reviewTopics) Pill(label: topic),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Block extends StatelessWidget {
  const _Block({required this.title, required this.child, this.subtitle});

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.labelLarge),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
            ),
          ],
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.text, this.dotColor});

  final String text;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 5,
            height: 5,
            margin: const EdgeInsets.only(top: 6),
            decoration: BoxDecoration(
              color: dotColor ?? colors.textMuted,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.text,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
