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
                        icon: Icons.auto_stories_outlined,
                        title: 'Start your mistake log',
                        message:
                            'Add a mistake from class, a quiz, or homework. '
                            'Then review it in practice sessions and watch weak '
                            'topics fade.',
                        action: FilledButton.icon(
                          key: const ValueKey('dashboard-empty-add-button'),
                          onPressed: widget.onAddMistake,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Add your first mistake'),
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
                          icon: Icons.bookmark_border_rounded,
                        ),
                        StatCard(
                          label: 'Due for review',
                          value: '$dueCount',
                          caption: dueCount == 0
                              ? 'Nothing due right now'
                              : 'Ready to practice now',
                          icon: Icons.event_repeat_rounded,
                          tone: AppColors.of(context).warning,
                        ),
                        StatCard(
                          label: 'Mastered',
                          value: '$masteredCount',
                          caption:
                              'of ${activeItems.length} ${activeItems.length == 1 ? 'question' : 'questions'}',
                          icon: Icons.verified_outlined,
                          tone: AppColors.of(context).success,
                        ),
                        _GoalCard(
                          count: todayAttempts.length,
                          correct: todayCorrect,
                          goal: DashboardAnalytics.dailyGoal,
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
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
                        final aiCard = _AiInsightCard(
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
                                    aiCard,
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
                            aiCard,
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
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    final summary = dueCount == 0
        ? 'Nothing is due right now.'
        : '$dueCount ${dueCount == 1 ? 'question is' : 'questions are'} due for review.';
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
        FilledButton.icon(
          key: const ValueKey('dashboard-start-practice'),
          onPressed: canPractice ? onStartPractice : null,
          icon: Icon(
            dueCount > 0 ? Icons.play_arrow_rounded : Icons.school_outlined,
            size: 18,
          ),
          label: Text(dueCount > 0 ? 'Review $dueCount due' : 'Start practice'),
          style: FilledButton.styleFrom(
            backgroundColor: colors.accent,
            foregroundColor: colors.onAccent,
          ),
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
      final columns = constraints.maxWidth >= 860
          ? 4
          : constraints.maxWidth >= 560
          ? 2
          : 2;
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
              Icon(
                done
                    ? Icons.local_fire_department_rounded
                    : Icons.flag_outlined,
                size: 16,
                color: colors.accent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  "Today's goal",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '$count / $goal',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: -0.6,
            ),
          ),
          const SizedBox(height: 8),
          ProgressBar(value: ratio, height: 5),
          const SizedBox(height: 8),
          Text(
            done
                ? 'Goal reached${count > 0 ? ' · $correct correct' : ''}'
                : '${goal - count} more ${goal - count == 1 ? 'answer' : 'answers'} to reach the goal',
            maxLines: 2,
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
            subtitle: 'Topics with recent errors or no practice yet.',
          ),
          const SizedBox(height: 14),
          if (topics.isEmpty)
            Text(
              'No weak topics yet. Practice a few questions to see patterns here.',
              style: theme.textTheme.bodySmall,
            )
          else
            for (var index = 0; index < topics.length; index++) ...[
              if (index > 0) const SizedBox(height: 12),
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
          if (topics.isEmpty)
            const SizedBox.shrink()
          else
            const SizedBox(height: 4),
          if (topics.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Accuracy comes from your practice history.',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 11,
                  color: colors.textMuted,
                ),
              ),
            ),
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
        ? colors.warning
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
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                foregroundColor: colors.accent,
              ),
              child: const Text('Practice'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ProgressBar(value: accuracy ?? 0.08, color: barColor, height: 5),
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
            title: 'Subject performance',
            subtitle: 'Accuracy from practice attempts.',
          ),
          const SizedBox(height: 14),
          if (rows.isEmpty)
            Text(
              'No subject activity yet. Add a mistake or start a practice session.',
              style: theme.textTheme.bodySmall,
            )
          else
            for (var index = 0; index < rows.length; index++) ...[
              if (index > 0) const SizedBox(height: 12),
              _SubjectRow(
                row: rows[index],
                onPractice: () => onPractice(rows[index].subjectId),
              ),
            ],
          if (rows.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Sorted by lowest accuracy first.',
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 11,
                color: colors.textMuted,
              ),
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
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(detail, style: theme.textTheme.bodySmall),
            const SizedBox(height: 6),
            ProgressBar(value: accuracy ?? 0, color: barColor, height: 5),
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
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: 'Recent mistakes',
            trailing: TextButton(
              onPressed: onViewAll,
              child: const Text('View library'),
            ),
          ),
          const SizedBox(height: 8),
          if (mistakes.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'No mistakes yet. Add the first one to get started.',
                style: theme.textTheme.bodySmall,
              ),
            )
          else
            for (final mistake in mistakes)
              _RecentRow(
                mistake: mistake,
                subjectName: subjectNames[mistake.classId] ?? 'Unassigned',
                status: snapshots[mistake.id]?.status ?? MasteryStatus.fresh,
                onTap: () => onOpen(mistake.id),
              ),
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
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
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
            const SizedBox(width: 10),
            masteryPill(context, status),
          ],
        ),
      ),
    );
  }
}

class _AiInsightCard extends StatelessWidget {
  const _AiInsightCard({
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
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: 'AI study insight',
            subtitle: 'Find repeated weak topics in your saved work.',
            trailing: Icon(
              Icons.auto_awesome_outlined,
              size: 18,
              color: colors.accent,
            ),
          ),
          const SizedBox(height: 14),
          if (!configured)
            const MessageBanner(
              message:
                  'AI is not connected. Set AI_PROXY_URL to your AI proxy '
                  'endpoint and rebuild the app to turn on analysis and '
                  'explanations.',
            )
          else ...[
            if (report == null && !loading && error == null)
              Text(
                'Ask AI to find patterns across your mistakes and practice '
                'history. Treat the result as suggestions, not a diagnosis.',
                style: theme.textTheme.bodySmall,
              ),
            if (loading)
              Row(
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Analyzing your mistakes…',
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
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey('weakness-analyze-button'),
              onPressed: hasMistakes && !loading ? onAnalyze : null,
              icon: Icon(
                report == null
                    ? Icons.auto_awesome_rounded
                    : Icons.refresh_rounded,
                size: 17,
              ),
              label: Text(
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
                'Add a mistake first to turn on analysis.',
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
            'No strong patterns found yet. Keep adding mistakes and practice '
            'attempts, then check again.',
            style: theme.textTheme.bodySmall,
          )
        else
          for (final pattern in report.patterns) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.surfaceRaised,
                borderRadius: BorderRadius.circular(12),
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
                            : pattern.confidence == 'medium'
                            ? colors.accent
                            : colors.textMuted,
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
                  const SizedBox(height: 7),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          Icons.arrow_forward_rounded,
                          size: 14,
                          color: colors.accent,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          pattern.recommendation,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        Text(
          'Possible patterns only. Check them against your own experience.'
          '${report.model == null ? '' : ' · ${report.model}'} · '
          '${formatRelativeDate(report.generatedAt)}',
          style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
        ),
      ],
    );
  }
}
