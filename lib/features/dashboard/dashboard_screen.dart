import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/app_theme.dart';
import '../../app/widgets.dart';
import '../../core/formatting.dart';
import '../../domain/analytics.dart';
import '../../domain/mastery.dart';
import '../../domain/practice_queue.dart';
import '../../models/ai_models.dart';
import '../../models/mistake.dart';
import '../../models/practice_item.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.services,
    required this.onAddMistake,
    required this.onOpenMistake,
    required this.onOpenLibrary,
    required this.onStartPractice,
  });

  final AppServices services;
  final VoidCallback onAddMistake;
  final ValueChanged<String> onOpenMistake;
  final VoidCallback onOpenLibrary;
  final void Function(PracticeMode mode, {String? subjectId, String? topic})
  onStartPractice;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  static const _calculator = MasteryCalculator();

  WeaknessReport? _report;
  bool _analyzing = false;
  String? _aiError;

  Future<void> _runWeaknessAnalysis() async {
    if (_analyzing) return;
    final store = widget.services.mistakeStore;
    final practiceStore = widget.services.practiceStore;
    final contextData = DashboardAnalytics.weaknessContext(
      subjects: store.classes,
      mistakes: store.all,
      attempts: practiceStore.attempts,
    );
    setState(() {
      _analyzing = true;
      _aiError = null;
    });
    try {
      final report = await widget.services.aiService.detectWeaknesses(
        context: contextData,
        refresh: true,
      );
      if (!mounted) return;
      setState(() {
        _report = report;
        _analyzing = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _aiError = errorMessage(error);
        _analyzing = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = widget.services;
    final store = services.mistakeStore;
    final practiceStore = services.practiceStore;
    final listenable = Listenable.merge([
      store.changes,
      store.classesChanges,
      practiceStore.attemptsChanges,
      practiceStore.questionsChanges,
      if (services.supabaseSync != null) services.supabaseSync!,
    ]);

    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final now = DateTime.now();
        final mistakes = store.all;
        final subjects = store.classes;
        final attempts = practiceStore.attempts;
        final questions = practiceStore.questions;
        final items = services.practiceItems;
        final subjectNames = {
          for (final subject in subjects) subject.id: subject.name,
        };
        final snapshots = _calculator.snapshotsByQuestion(attempts, now: now);
        final activeItems = items.where((item) => !item.archived).toList();

        MasterySnapshot snapshotFor(PracticeItem item) =>
            snapshots[item.id] ?? _calculator.snapshot(const [], now: now);

        final dueCount = PracticeQueueBuilder.countFor(
          items: items,
          attempts: attempts,
          mode: PracticeMode.due,
          now: now,
        );
        final masteredCount = activeItems
            .where((item) => snapshotFor(item).status == MasteryStatus.mastered)
            .length;
        final todayAttempts = DashboardAnalytics.attemptsOnDay(attempts, now);
        final todayCorrect = todayAttempts
            .where((attempt) => attempt.isCorrect)
            .length;
        final activeMistakes = mistakes.where((m) => !m.reviewed).length;
        final isEmpty =
            mistakes.isEmpty && questions.isEmpty && attempts.isEmpty;

        final weakestTopics = DashboardAnalytics.weakestTopics(
          mistakes: mistakes,
          attempts: attempts,
          limit: 5,
        );
        final subjectRows = DashboardAnalytics.subjectPerformance(
          subjects: subjects,
          mistakes: mistakes,
          attempts: attempts,
        );

        return ListView(
          padding: EdgeInsets.zero,
          children: [
            PageWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Header(
                    now: now,
                    dueCount: dueCount,
                    canPractice: activeItems.isNotEmpty,
                    onStartPractice: () =>
                        widget.onStartPractice(PracticeMode.due),
                  ),
                  const SizedBox(height: 20),
                  if (isEmpty)
                    SurfaceCard(
                      child: EmptyState(
                        icon: Icons.layers_outlined,
                        title: 'Start your mistake log',
                        message:
                            'Capture questions you missed in class, quizzes, or '
                            'problem sets. Review them on schedule until weak '
                            'topics become automatic.',
                        action: FilledButton(
                          key: const ValueKey('dashboard-empty-add-button'),
                          onPressed: widget.onAddMistake,
                          child: const Text('Add your first mistake'),
                        ),
                      ),
                    )
                  else ...[
                    _StatsGrid(
                      children: [
                        StatCard(
                          label: 'Mistakes saved',
                          value: '${mistakes.length}',
                          caption: activeMistakes == mistakes.length
                              ? (activeMistakes == 1
                                    ? '1 active'
                                    : '$activeMistakes active')
                              : '$activeMistakes active · ${mistakes.length - activeMistakes} archived',
                        ),
                        StatCard(
                          label: 'Due for review',
                          value: '$dueCount',
                          caption: dueCount == 0
                              ? 'Nothing due right now'
                              : 'Ready to practice now',
                          tone: dueCount > 0
                              ? AppColors.of(context).warning
                              : null,
                        ),
                        StatCard(
                          label: 'Mastered',
                          value: '$masteredCount',
                          caption:
                              'of ${activeItems.length} ${activeItems.length == 1 ? 'question' : 'questions'}',
                          tone: masteredCount > 0
                              ? AppColors.of(context).success
                              : null,
                        ),
                        _GoalCard(
                          count: todayAttempts.length,
                          correct: todayCorrect,
                          goal: DashboardAnalytics.dailyGoal,
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final topicsCard = _WeakestTopicsCard(
                          topics: weakestTopics,
                          subjectNames: subjectNames,
                          onPractice: (mode, subjectId, topic) =>
                              widget.onStartPractice(
                                mode,
                                subjectId: subjectId,
                                topic: topic,
                              ),
                        );
                        final subjectsCard = _SubjectPerformanceCard(
                          rows: subjectRows,
                          onPractice: (subjectId) => widget.onStartPractice(
                            PracticeMode.all,
                            subjectId: subjectId,
                          ),
                        );
                        final recentCard = _RecentMistakesCard(
                          mistakes: mistakes.take(5).toList(),
                          subjectNames: subjectNames,
                          snapshots: snapshots,
                          now: now,
                          onOpen: widget.onOpenMistake,
                          onViewAll: widget.onOpenLibrary,
                        );
                        final insightCard = _StudyInsightCard(
                          configured: services.aiService.isConfigured,
                          hasMistakes: mistakes.isNotEmpty,
                          loading: _analyzing,
                          report: _report,
                          error: _aiError,
                          onAnalyze: _runWeaknessAnalysis,
                        );
                        if (constraints.maxWidth >= 880) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 3,
                                child: Column(
                                  children: [
                                    topicsCard,
                                    const SizedBox(height: 16),
                                    recentCard,
                                  ],
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                flex: 2,
                                child: Column(
                                  children: [
                                    subjectsCard,
                                    const SizedBox(height: 16),
                                    insightCard,
                                  ],
                                ),
                              ),
                            ],
                          );
                        }
                        return Column(
                          children: [
                            topicsCard,
                            const SizedBox(height: 16),
                            subjectsCard,
                            const SizedBox(height: 16),
                            recentCard,
                            const SizedBox(height: 16),
                            insightCard,
                          ],
                        );
                      },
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

class _Header extends StatelessWidget {
  const _Header({
    required this.now,
    required this.dueCount,
    required this.canPractice,
    required this.onStartPractice,
  });

  final DateTime now;
  final int dueCount;
  final bool canPractice;
  final VoidCallback onStartPractice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final summary = dueCount == 0
        ? 'All caught up'
        : '$dueCount ${dueCount == 1 ? 'item' : 'items'} due for review';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Overview', style: theme.textTheme.headlineMedium),
              const SizedBox(height: 4),
              Text(
                '${formatDate(now)} · $summary',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        FilledButton(
          key: const ValueKey('dashboard-start-practice'),
          onPressed: canPractice ? onStartPractice : null,
          child: Text(dueCount > 0 ? 'Review $dueCount due' : 'Start practice'),
        ),
      ],
    );
  }
}

class _StatsGrid extends StatelessWidget {
  const _StatsGrid({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= 860 ? 4 : 2;
      const spacing = 12.0;
      final width = (constraints.maxWidth - spacing * (columns - 1)) / columns;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
}

class _GoalCard extends StatelessWidget {
  const _GoalCard({
    required this.count,
    required this.correct,
    required this.goal,
  });

  final int count;
  final int correct;
  final int goal;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    final ratio = count >= goal ? 1.0 : count / goal;
    final done = count >= goal;
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  "Today's goal",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium,
                ),
              ),
              if (done)
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: colors.success,
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '$count / $goal',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w600,
              letterSpacing: -0.8,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 10),
          ProgressBar(
            value: ratio,
            height: 4,
            color: done ? colors.success : colors.text,
          ),
          const SizedBox(height: 6),
          Text(
            done
                ? 'Complete${count > 0 ? ' · $correct correct' : ''}'
                : '${goal - count} remaining today',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _WeakestTopicsCard extends StatelessWidget {
  const _WeakestTopicsCard({
    required this.topics,
    required this.subjectNames,
    required this.onPractice,
  });

  final List<TopicPerformance> topics;
  final Map<String, String> subjectNames;
  final void Function(PracticeMode mode, String? subjectId, String? topic)
  onPractice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(
            title: 'Weakest topics',
            subtitle: 'Topics with recent misses or unreviewed items.',
          ),
          const SizedBox(height: 14),
          if (topics.isEmpty)
            Text(
              'No weak topics yet. Practice a few questions to surface patterns.',
              style: theme.textTheme.bodySmall,
            )
          else
            for (var index = 0; index < topics.length; index++) ...[
              if (index > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Divider(height: 1, color: colors.border),
                ),
              _TopicRow(
                topic: topics[index],
                subjectName: topics[index].subjectId == null
                    ? null
                    : subjectNames[topics[index].subjectId],
                onPractice: () => onPractice(
                  topics[index].attempts == 0
                      ? PracticeMode.all
                      : PracticeMode.weak,
                  topics[index].subjectId,
                  topics[index].topic,
                ),
              ),
            ],
        ],
      ),
    );
  }
}

class _TopicRow extends StatelessWidget {
  const _TopicRow({
    required this.topic,
    required this.subjectName,
    required this.onPractice,
  });

  final TopicPerformance topic;
  final String? subjectName;
  final VoidCallback onPractice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final accuracy = topic.accuracy;
    final detail = [
      ?subjectName,
      if (accuracy == null)
        topic.mistakes == 1
            ? '1 mistake · not tried'
            : '${topic.mistakes} mistakes · not tried'
      else
        '${formatPercent(accuracy)} accuracy · ${topic.attempts} ${topic.attempts == 1 ? 'attempt' : 'attempts'}',
    ].join(' · ');
    final barColor = accuracy == null
        ? colors.borderStrong
        : accuracy < 0.5
        ? colors.danger
        : accuracy < 0.8
        ? colors.warning
        : colors.success;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    topic.topic,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 2),
                  Text(detail, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: onPractice,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 30),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              child: const Text('Practice'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ProgressBar(value: accuracy ?? 0.06, color: barColor, height: 3.5),
      ],
    );
  }
}

class _SubjectPerformanceCard extends StatelessWidget {
  const _SubjectPerformanceCard({required this.rows, required this.onPractice});

  final List<SubjectPerformance> rows;
  final ValueChanged<String> onPractice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(
            title: 'Subjects',
            subtitle: 'Accuracy across recorded attempts.',
          ),
          const SizedBox(height: 14),
          if (rows.isEmpty)
            Text('No subject activity yet.', style: theme.textTheme.bodySmall)
          else
            for (var index = 0; index < rows.length; index++) ...[
              if (index > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Divider(height: 1, color: colors.border),
                ),
              _SubjectRow(
                row: rows[index],
                onPractice: () => onPractice(rows[index].subjectId),
              ),
            ],
        ],
      ),
    );
  }
}

class _SubjectRow extends StatelessWidget {
  const _SubjectRow({required this.row, required this.onPractice});

  final SubjectPerformance row;
  final VoidCallback onPractice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final accuracy = row.accuracy;
    final detail =
        '${row.mistakes} ${row.mistakes == 1 ? 'mistake' : 'mistakes'} · '
        '${row.attempts} ${row.attempts == 1 ? 'attempt' : 'attempts'}';
    final barColor = accuracy == null
        ? colors.borderStrong
        : accuracy < 0.5
        ? colors.danger
        : accuracy < 0.8
        ? colors.warning
        : colors.success;
    return InkWell(
      onTap: onPractice,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    row.subjectName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  accuracy == null ? '—' : formatPercent(accuracy),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: accuracy == null ? colors.textMuted : colors.text,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(detail, style: theme.textTheme.bodySmall),
            const SizedBox(height: 7),
            ProgressBar(value: accuracy ?? 0, color: barColor, height: 3.5),
          ],
        ),
      ),
    );
  }
}

class _RecentMistakesCard extends StatelessWidget {
  const _RecentMistakesCard({
    required this.mistakes,
    required this.subjectNames,
    required this.snapshots,
    required this.now,
    required this.onOpen,
    required this.onViewAll,
  });

  final List<Mistake> mistakes;
  final Map<String, String> subjectNames;
  final Map<String, MasterySnapshot> snapshots;
  final DateTime now;
  final ValueChanged<String> onOpen;
  final VoidCallback onViewAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: 'Recent mistakes',
            trailing: TextButton(
              onPressed: onViewAll,
              child: const Text('View all'),
            ),
          ),
          const SizedBox(height: 10),
          if (mistakes.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'No mistakes recorded yet.',
                style: theme.textTheme.bodySmall,
              ),
            )
          else
            for (var index = 0; index < mistakes.length; index++) ...[
              if (index > 0) Divider(height: 1, color: colors.border),
              _RecentRow(
                mistake: mistakes[index],
                subjectName:
                    subjectNames[mistakes[index].classId] ?? 'Unassigned',
                status:
                    snapshots[mistakes[index].id]?.status ??
                    MasteryStatus.fresh,
                onTap: () => onOpen(mistakes[index].id),
              ),
            ],
        ],
      ),
    );
  }
}

class _RecentRow extends StatelessWidget {
  const _RecentRow({
    required this.mistake,
    required this.subjectName,
    required this.status,
    required this.onTap,
  });

  final Mistake mistake;
  final String subjectName;
  final MasteryStatus status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    mistake.displayPrompt,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$subjectName · ${mistake.displayTopic} · ${formatRelativeDate(mistake.createdAt)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            masteryPill(context, status),
          ],
        ),
      ),
    );
  }
}

class _StudyInsightCard extends StatelessWidget {
  const _StudyInsightCard({
    required this.configured,
    required this.hasMistakes,
    required this.loading,
    required this.report,
    required this.error,
    required this.onAnalyze,
  });

  final bool configured;
  final bool hasMistakes;
  final bool loading;
  final WeaknessReport? report;
  final String? error;
  final VoidCallback onAnalyze;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(
            title: 'Study insight',
            subtitle: 'Recurring error patterns across your log.',
          ),
          const SizedBox(height: 14),
          if (!configured)
            const MessageBanner(
              message:
                  'Insight service is not connected. Add SUPABASE_URL and '
                  'SUPABASE_ANON_KEY in .env or open Cloud settings.',
            )
          else ...[
            if (report == null && !loading && error == null)
              Text(
                'Synthesize patterns across your saved mistakes and practice '
                'history to identify what to review next.',
                style: theme.textTheme.bodySmall,
              ),
            if (loading)
              Row(
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 1.8),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Synthesizing error patterns…',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            if (error != null) MessageBanner(message: error!, isError: true),
            if (report != null) ...[
              _WeaknessReportView(report: report!),
              const SizedBox(height: 4),
            ],
            const SizedBox(height: 14),
            OutlinedButton(
              key: const ValueKey('weakness-analyze-button'),
              onPressed: hasMistakes && !loading ? onAnalyze : null,
              child: Text(
                loading
                    ? 'Analyzing…'
                    : report == null
                    ? 'Analyze weak areas'
                    : 'Refresh analysis',
              ),
            ),
            if (!hasMistakes) ...[
              const SizedBox(height: 8),
              Text(
                'Add a mistake first to analyze patterns.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _WeaknessReportView extends StatelessWidget {
  const _WeaknessReportView({required this.report});

  final WeaknessReport report;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(report.summary, style: theme.textTheme.bodyMedium),
        const SizedBox(height: 12),
        if (report.patterns.isEmpty)
          Text(
            'No strong patterns surfaced yet. Record a few more practice '
            'attempts and re-run.',
            style: theme.textTheme.bodySmall,
          )
        else
          for (final pattern in report.patterns) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.surfaceRaised,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          pattern.topic,
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Pill(
                        label: pattern.confidenceLabel,
                        color: pattern.confidence == 'high'
                            ? colors.warning
                            : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${pattern.mistakeCount} '
                    '${pattern.mistakeCount == 1 ? 'mistake' : 'mistakes'}'
                    '${pattern.accuracy == null ? '' : ' · ${formatPercent(pattern.accuracy!)} accuracy'}',
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                  ),
                  const SizedBox(height: 7),
                  Text(pattern.evidence, style: theme.textTheme.bodySmall),
                  const SizedBox(height: 6),
                  Text(
                    pattern.recommendation,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.text,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        Text(
          'Updated ${formatRelativeDate(report.generatedAt)}',
          style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
        ),
      ],
    );
  }
}
