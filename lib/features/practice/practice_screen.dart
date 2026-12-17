import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/app_theme.dart';
import '../../app/widgets.dart';
import '../../core/formatting.dart';
import '../../domain/mastery.dart';
import '../../domain/practice_queue.dart';
import '../../models/practice_session.dart';
import '../../models/question.dart';
import 'practice_session_screen.dart';
import 'question_generation_screen.dart';

class PracticeScreen extends StatefulWidget {
  const PracticeScreen({super.key, required this.services, this.request});

  final AppServices services;
  final PracticeRequest? request;

  @override
  State<PracticeScreen> createState() => _PracticeScreenState();
}

class _PracticeScreenState extends State<PracticeScreen> {
  static const _calculator = MasteryCalculator();

  PracticeMode _mode = PracticeMode.due;
  String? _subjectId;
  String? _topic;
  int _limit = 10;

  AppServices get _services => widget.services;

  @override
  void initState() {
    super.initState();
    _applyRequest(widget.request);
  }

  @override
  void didUpdateWidget(covariant PracticeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final request = widget.request;
    if (request != null && request.nonce != oldWidget.request?.nonce) {
      setState(() {
        _mode = request.mode ?? _mode;
        _subjectId = request.subjectId;
        _topic = request.topic;
      });
    }
  }

  void _applyRequest(PracticeRequest? request) {
    if (request == null) return;
    _mode = request.mode ?? _mode;
    _subjectId = request.subjectId;
    _topic = request.topic;
  }

  Future<void> _openGeneration() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => QuestionGenerationScreen(
          classes: _services.mistakeStore.classes,
          store: _services.practiceStore,
          generator: _services.questionGenerator,
          initialClassId: _subjectId,
        ),
      ),
    );
    if (mounted && saved == true) {
      showSnack(context, 'Generated questions saved to your bank.');
    }
  }

  Future<void> _startSession(List<dynamic> queue) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PracticeSessionScreen(
          services: _services,
          items: queue.cast(),
          mode: _mode,
          subjectId: _subjectId,
        ),
      ),
    );
  }

  Future<void> _openQuestionBank() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _QuestionBankSheet(services: _services),
    );
  }

  String _sessionModeLabel(String mode) => switch (mode) {
    'due' => 'Due review',
    'weak' => 'Weak areas',
    'all' => 'All questions',
    _ => mode,
  };

  @override
  Widget build(BuildContext context) {
    final services = _services;
    final store = services.mistakeStore;
    final practiceStore = services.practiceStore;
    final listenable = Listenable.merge([
      store.changes,
      store.classesChanges,
      practiceStore.questionsChanges,
      practiceStore.attemptsChanges,
      if (practiceStore.sessionsChanges != null) practiceStore.sessionsChanges!,
    ]);

    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final theme = Theme.of(context);
        final colors = AppColors.of(context);
        final classes = store.classes;
        final subjectNames = {
          for (final subject in classes) subject.id: subject.name,
        };
        final subjectId =
            _subjectId != null &&
                classes.any((subject) => subject.id == _subjectId)
            ? _subjectId
            : null;
        final items = services.practiceItems;
        final attempts = practiceStore.attempts;
        final now = DateTime.now();
        final snapshots = _calculator.snapshotsByQuestion(attempts, now: now);
        final topic = (_topic?.trim().isEmpty ?? true) ? null : _topic!.trim();

        int countFor(PracticeMode mode) => PracticeQueueBuilder.countFor(
          items: items,
          attempts: attempts,
          mode: mode,
          subjectId: subjectId,
          topic: topic,
          now: now,
        );

        final totalForMode = countFor(_mode);
        final queue = PracticeQueueBuilder.build(
          items: items,
          attempts: attempts,
          mode: _mode,
          subjectId: subjectId,
          topic: topic,
          limit: _limit == 0 ? null : _limit,
          now: now,
        );
        final hasAnyItems = items.any((item) => !item.archived);
        final sessions = practiceStore.sessions.take(3).toList();
        final questions = practiceStore.questions;

        return ListView(
          padding: EdgeInsets.zero,
          children: [
            PageWidth(
              maxWidth: 1000,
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
                              'Practice',
                              style: theme.textTheme.headlineMedium,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Review due questions, weak areas, or everything.',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        key: const ValueKey('practice-generate-button'),
                        onPressed: _openGeneration,
                        icon: const Icon(Icons.auto_awesome_outlined, size: 17),
                        label: const Text('Generate'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text('Study mode', style: theme.textTheme.labelMedium),
                  const SizedBox(height: 8),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cards = [
                        for (final mode in PracticeMode.values)
                          _ModeCard(
                            mode: mode,
                            count: countFor(mode),
                            selected: _mode == mode,
                            onTap: () => setState(() => _mode = mode),
                          ),
                      ];
                      if (constraints.maxWidth >= 760) {
                        return IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var i = 0; i < cards.length; i++) ...[
                                if (i > 0) const SizedBox(width: 10),
                                Expanded(child: cards[i]),
                              ],
                            ],
                          ),
                        );
                      }
                      return Column(
                        children: [
                          for (var i = 0; i < cards.length; i++) ...[
                            if (i > 0) const SizedBox(height: 8),
                            cards[i],
                          ],
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  SurfaceCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final subjectField =
                                DropdownButtonFormField<String>(
                                  key: ValueKey(
                                    'practice-subject-${subjectId ?? 'all'}',
                                  ),
                                  initialValue: subjectId ?? '',
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Subject',
                                  ),
                                  items: [
                                    const DropdownMenuItem(
                                      value: '',
                                      child: Text('All subjects'),
                                    ),
                                    for (final subject in classes)
                                      DropdownMenuItem(
                                        value: subject.id,
                                        child: Text(subject.name),
                                      ),
                                  ],
                                  onChanged: (value) => setState(
                                    () => _subjectId =
                                        value == null || value.isEmpty
                                        ? null
                                        : value,
                                  ),
                                );
                            final sizeField = Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Session size',
                                  style: theme.textTheme.labelMedium,
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 7,
                                  runSpacing: 6,
                                  children: [
                                    for (final option in const [
                                      (10, '10'),
                                      (20, '20'),
                                      (0, 'All'),
                                    ])
                                      ChoiceChip(
                                        key: ValueKey(
                                          'practice-limit-${option.$1}',
                                        ),
                                        label: Text(option.$2),
                                        selected: _limit == option.$1,
                                        showCheckmark: false,
                                        onSelected: (_) =>
                                            setState(() => _limit = option.$1),
                                      ),
                                  ],
                                ),
                              ],
                            );
                            if (constraints.maxWidth < 560) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  subjectField,
                                  const SizedBox(height: 14),
                                  sizeField,
                                ],
                              );
                            }
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Expanded(child: subjectField),
                                const SizedBox(width: 18),
                                sizeField,
                              ],
                            );
                          },
                        ),
                        if (topic != null) ...[
                          const SizedBox(height: 12),
                          InputChip(
                            key: const ValueKey('practice-topic-chip'),
                            label: Text('Topic: $topic'),
                            onDeleted: () => setState(() => _topic = null),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SurfaceCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SectionHeader(
                          title: 'Session preview',
                          subtitle: _mode.description,
                          trailing: totalForMode > 0
                              ? Pill(
                                  label: '$totalForMode available',
                                  color: colors.accent,
                                )
                              : null,
                        ),
                        const SizedBox(height: 12),
                        if (queue.isEmpty)
                          hasAnyItems
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _emptyQueueMessage(),
                                      style: theme.textTheme.bodySmall,
                                    ),
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        if (_mode != PracticeMode.all)
                                          OutlinedButton(
                                            key: const ValueKey(
                                              'practice-review-all-button',
                                            ),
                                            onPressed: () => setState(
                                              () => _mode = PracticeMode.all,
                                            ),
                                            child: const Text(
                                              'Review all questions instead',
                                            ),
                                          ),
                                        if (subjectId != null)
                                          OutlinedButton(
                                            onPressed: () => setState(
                                              () => _subjectId = null,
                                            ),
                                            child: const Text(
                                              'Show all subjects',
                                            ),
                                          ),
                                        if (topic != null)
                                          OutlinedButton(
                                            onPressed: () =>
                                                setState(() => _topic = null),
                                            child: const Text(
                                              'Show all topics',
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                )
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Nothing to practice yet. Add a mistake to '
                                      'the library or generate practice questions.',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                    const SizedBox(height: 10),
                                    OutlinedButton.icon(
                                      key: const ValueKey(
                                        'practice-empty-generate-button',
                                      ),
                                      onPressed: _openGeneration,
                                      icon: const Icon(
                                        Icons.auto_awesome_outlined,
                                        size: 17,
                                      ),
                                      label: const Text('Generate questions'),
                                    ),
                                  ],
                                )
                        else ...[
                          for (var i = 0; i < queue.length && i < 6; i++)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _QueueRow(
                                number: i + 1,
                                topic: queue[i].displayTopic,
                                subjectName:
                                    subjectNames[queue[i].subjectId] ??
                                    'Unassigned',
                                typeLabel: queue[i].isSelfAssessed
                                    ? 'Self-check'
                                    : queue[i].type.label,
                                status:
                                    snapshots[queue[i].id]?.status ??
                                    MasteryStatus.fresh,
                              ),
                            ),
                          if (queue.length > 6)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                '+ ${queue.length - 6} more in this session',
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                          if (totalForMode > queue.length)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                'Top ${queue.length} of $totalForMode by review '
                                'priority. Choose a larger session size to '
                                'include more.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          const SizedBox(height: 4),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              key: const ValueKey('start-session-button'),
                              onPressed: () => _startSession(queue),
                              icon: const Icon(
                                Icons.play_arrow_rounded,
                                size: 19,
                              ),
                              label: Text('Start session (${queue.length})'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (sessions.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    SurfaceCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SectionHeader(
                            title: 'Recent sessions',
                            subtitle: 'Your last few practice rounds.',
                          ),
                          const SizedBox(height: 10),
                          for (final session in sessions)
                            _RecentSessionRow(
                              session: session,
                              modeLabel: _sessionModeLabel(session.mode),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  SurfaceCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SectionHeader(
                          title: 'Question bank',
                          subtitle: questions.isEmpty
                              ? 'Generated questions you save will appear here and join your practice queue.'
                              : '${questions.length} generated '
                                    '${questions.length == 1 ? 'question' : 'questions'} saved.',
                          trailing: questions.isEmpty
                              ? null
                              : OutlinedButton(
                                  key: const ValueKey(
                                    'manage-question-bank-button',
                                  ),
                                  onPressed: _openQuestionBank,
                                  child: const Text('Manage'),
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  String _emptyQueueMessage() {
    final subjectSuffix = _subjectId == null
        ? ''
        : ' for ${_services.mistakeStore.classNameFor(_subjectId!)}';
    switch (_mode) {
      case PracticeMode.due:
        return 'Nothing is due$subjectSuffix right now. Review all questions '
            'for extra practice, or come back when the next review is due.';
      case PracticeMode.weak:
        return 'No weak areas$subjectSuffix yet. Weak areas appear after you '
            'answer questions and miss some, or after a question falls below '
            'mastery.';
      case PracticeMode.all:
        return 'No active questions$subjectSuffix yet.';
    }
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.mode,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final PracticeMode mode;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    final icon = switch (mode) {
      PracticeMode.due => Icons.event_repeat_rounded,
      PracticeMode.weak => Icons.trending_down_rounded,
      PracticeMode.all => Icons.layers_outlined,
    };
    return SurfaceCard(
      key: ValueKey('practice-mode-${mode.name}'),
      onTap: onTap,
      borderColor: selected ? colors.accent : null,
      color: selected ? colors.accentSoft.withValues(alpha: 0.45) : null,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: selected ? colors.accent : colors.surfaceRaised,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  icon,
                  size: 17,
                  color: selected ? colors.onAccent : colors.textMuted,
                ),
              ),
              const Spacer(),
              if (selected)
                Icon(
                  Icons.check_circle_rounded,
                  size: 18,
                  color: colors.accent,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(mode.label, style: theme.textTheme.titleSmall),
          const SizedBox(height: 3),
          Text(
            mode.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
          ),
          const SizedBox(height: 8),
          Text(
            '$count ${count == 1 ? 'question' : 'questions'}',
            style: theme.textTheme.labelMedium?.copyWith(
              color: selected ? colors.accent : colors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({
    required this.number,
    required this.topic,
    required this.subjectName,
    required this.typeLabel,
    required this.status,
  });

  final int number;
  final String topic;
  final String subjectName;
  final String typeLabel;
  final MasteryStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Row(
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.surfaceRaised,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Text(
            '$number',
            style: theme.textTheme.labelMedium?.copyWith(fontSize: 11),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                topic,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 1),
              Text(
                '$subjectName · $typeLabel',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        masteryPill(context, status),
      ],
    );
  }
}

class _RecentSessionRow extends StatelessWidget {
  const _RecentSessionRow({required this.session, required this.modeLabel});

  final PracticeSession session;
  final String modeLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final ratio = session.answeredCount == 0
        ? 0.0
        : session.correctCount / session.answeredCount;
    final tint = ratio >= 0.7
        ? colors.success
        : ratio >= 0.4
        ? colors.warning
        : colors.danger;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$modeLabel · ${formatRelativeDate(session.completedAt)}',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  '${session.correctCount} of ${session.answeredCount} correct'
                  '${session.questionIds.length > session.answeredCount ? ' · ${session.questionIds.length - session.answeredCount} skipped' : ''}',
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
                ),
              ],
            ),
          ),
          Pill(label: formatPercent(ratio), color: tint),
        ],
      ),
    );
  }
}

class _QuestionBankSheet extends StatelessWidget {
  const _QuestionBankSheet({required this.services});

  final AppServices services;

  Future<void> _delete(BuildContext context, Question question) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Remove this question?',
      message:
          'The question is removed from your bank. Past attempts stay in your '
          'history.',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    try {
      await services.practiceStore.deleteQuestion(question.id);
      if (context.mounted) {
        showSnack(context, 'Question removed from the bank.');
      }
    } catch (error) {
      if (context.mounted) showSnack(context, 'Question could not be removed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final store = services.practiceStore;
    return FractionallySizedBox(
      heightFactor: 0.78,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: Column(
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
              const SizedBox(height: 14),
              Text('Question bank', style: theme.textTheme.titleLarge),
              const SizedBox(height: 3),
              Text(
                'Generated questions can be practiced and removed here.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
              Expanded(
                child: ListenableBuilder(
                  listenable: store.questionsChanges,
                  builder: (context, _) {
                    final questions = store.questions;
                    if (questions.isEmpty) {
                      return const EmptyState(
                        icon: Icons.inventory_2_outlined,
                        title: 'No generated questions',
                        message:
                            'Use Generate to create questions, then save them '
                            'to your bank.',
                      );
                    }
                    return ListView.builder(
                      padding: const EdgeInsets.only(bottom: 12),
                      itemCount: questions.length,
                      itemBuilder: (context, index) {
                        final question = questions[index];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: SurfaceCard(
                            padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${question.conceptName} · '
                                        '${question.type.name}'
                                        '${question.difficulty == null ? '' : ' · ${question.difficulty}'}',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(fontSize: 11),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        question.prompt,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodyMedium,
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  key: ValueKey(
                                    'delete-question-${question.id}',
                                  ),
                                  tooltip: 'Remove question',
                                  onPressed: () => _delete(context, question),
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 19,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
