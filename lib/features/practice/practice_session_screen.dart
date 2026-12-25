import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/app_theme.dart';
import '../../app/widgets.dart';
import '../../core/formatting.dart';
import '../../core/ids.dart';
import '../../domain/practice_grader.dart';
import '../../domain/practice_queue.dart';
import '../../models/attempt.dart';
import '../../models/mistake.dart';
import '../../models/practice_item.dart';
import '../../models/practice_session.dart';

class _SubmittedAnswer {
  const _SubmittedAnswer({
    required this.answer,
    required this.isCorrect,
    required this.selfAssessed,
  });

  final dynamic answer;
  final bool isCorrect;
  final bool selfAssessed;
}

class PracticeSessionScreen extends StatefulWidget {
  const PracticeSessionScreen({
    super.key,
    required this.services,
    required this.items,
    required this.mode,
    this.subjectId,
  });

  final AppServices services;
  final List<PracticeItem> items;
  final PracticeMode mode;
  final String? subjectId;

  @override
  State<PracticeSessionScreen> createState() => _PracticeSessionScreenState();
}

class _PracticeSessionScreenState extends State<PracticeSessionScreen> {
  late final String _sessionId;
  late final DateTime _startedAt;
  late DateTime _questionStartedAt;
  late final TextEditingController _textController;

  final Map<int, _SubmittedAnswer> _submitted = {};
  final Map<int, String> _draftText = {};
  final Map<int, int> _draftChoice = {};
  final Map<int, Set<int>> _draftSelections = {};
  final Set<int> _revealed = {};

  int _index = 0;
  bool _saving = false;
  bool _finished = false;
  bool _sessionSaved = false;
  bool _allowPop = false;
  String? _saveError;
  String? _finishError;

  @override
  void initState() {
    super.initState();
    _sessionId = newId('session');
    _startedAt = DateTime.now();
    _questionStartedAt = _startedAt;
    _textController = TextEditingController();
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  PracticeItem get _item => widget.items[_index];

  void _goTo(int index) {
    if (index < 0 || index >= widget.items.length) return;
    setState(() {
      _index = index;
      _questionStartedAt = DateTime.now();
      _saveError = null;
      _textController.text = _draftText[index] ?? '';
    });
  }

  dynamic _currentAnswer(PracticeItem item) {
    if (item.type == MistakeQuestionType.multipleChoice &&
        item.options.length >= 2) {
      return _draftChoice[_index];
    }
    if (item.type == MistakeQuestionType.multipleSelect &&
        item.options.length >= 2) {
      final selected = {...?_draftSelections[_index]};
      return selected.toList()..sort();
    }
    return _textController.text;
  }

  dynamic _answerForStorage(dynamic raw) {
    if (raw is String) {
      final trimmed = raw.trim();
      return trimmed.isEmpty ? null : trimmed;
    }
    if (raw is List && raw.isEmpty) return null;
    return raw;
  }

  Future<void> _record(
    PracticeItem item, {
    required dynamic answer,
    required bool isCorrect,
    required bool selfAssessed,
  }) async {
    if (_saving || _submitted.containsKey(_index) || _sessionSaved) return;
    final index = _index;
    final now = DateTime.now();
    final elapsed = now.difference(_questionStartedAt).inSeconds;
    final attempt = Attempt(
      id: newId('attempt'),
      questionId: item.id,
      classId: item.subjectId,
      conceptName: item.displayTopic,
      userAnswer: answer,
      isCorrect: isCorrect,
      timeSpentSeconds: elapsed < 0 ? 0 : elapsed,
      attemptedAt: now,
      sessionId: _sessionId,
      source: item.source.name,
      selfAssessed: selfAssessed,
    );
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await widget.services.practiceStore.saveAttempt(attempt);
      if (!mounted) return;
      setState(() {
        _submitted[index] = _SubmittedAnswer(
          answer: answer,
          isCorrect: isCorrect,
          selfAssessed: selfAssessed,
        );
        _saving = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'Your answer could not be saved: ${errorMessage(error)}';
      });
    }
  }

  Future<void> _submitAuto(PracticeItem item) async {
    if (_saving || _submitted.containsKey(_index)) return;
    final raw = _currentAnswer(item);
    if (!PracticeGrader.canSubmit(item, raw)) return;
    final graded = PracticeGrader.grade(item, raw);
    if (graded == null) return;
    await _record(
      item,
      answer: _answerForStorage(raw),
      isCorrect: graded,
      selfAssessed: false,
    );
  }

  Future<void> _submitSelf(PracticeItem item, bool correct) async {
    if (_saving || _submitted.containsKey(_index)) return;
    final raw = _currentAnswer(item);
    await _record(
      item,
      answer: _answerForStorage(raw),
      isCorrect: correct,
      selfAssessed: true,
    );
  }

  void _goNext() {
    final next = [
      for (var i = _index + 1; i < widget.items.length; i++)
        if (!_submitted.containsKey(i)) i,
    ];
    if (next.isNotEmpty) {
      _goTo(next.first);
      return;
    }
    final earlier = [
      for (var i = 0; i < widget.items.length; i++)
        if (!_submitted.containsKey(i)) i,
    ];
    if (earlier.isNotEmpty) {
      _goTo(earlier.first);
      return;
    }
    _finish();
  }

  Future<void> _confirmFinish() async {
    if (_saving || _finished) return;
    final unanswered = widget.items.length - _submitted.length;
    if (unanswered > 0) {
      final confirmed = await showConfirmDialog(
        context,
        title: 'Finish early?',
        message:
            '$unanswered ${unanswered == 1 ? 'question is' : 'questions are'} '
            'unanswered. You can finish now and see the summary for the '
            'questions you answered.',
        confirmLabel: 'Finish session',
      );
      if (!confirmed || !mounted) return;
    }
    await _finish();
  }

  Future<void> _finish() async {
    if (_saving || _submitted.isEmpty) return;
    if (!_sessionSaved) {
      setState(() {
        _saving = true;
        _finishError = null;
      });
      final records = _submitted.values;
      final session = PracticeSession(
        id: _sessionId,
        startedAt: _startedAt,
        completedAt: DateTime.now(),
        mode: widget.mode.name,
        subjectId: widget.subjectId,
        questionIds: [for (final item in widget.items) item.id],
        answeredCount: records.length,
        correctCount: records.where((record) => record.isCorrect).length,
      );
      try {
        await widget.services.practiceStore.saveSession(session);
        _sessionSaved = true;
      } catch (error) {
        if (!mounted) return;
        setState(() {
          _saving = false;
          _finishError =
              'Session summary could not be saved: ${errorMessage(error)}';
        });
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _finished = true;
    });
  }

  void _leaveSession() {
    setState(() => _allowPop = true);
    Navigator.of(context).pop();
  }

  Future<void> _handleBlockedPop() async {
    if (_finished || _submitted.isEmpty) {
      _leaveSession();
      return;
    }
    final leave = await showConfirmDialog(
      context,
      title: 'Leave this session?',
      message:
          'Your answered questions are already saved. The session summary '
          'will not be saved.',
      confirmLabel: 'Leave session',
      destructive: true,
    );
    if (leave && mounted) _leaveSession();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    if (widget.items.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Practice')),
        body: const EmptyState(
          icon: Icons.check_circle_outline_rounded,
          title: 'Nothing to practice',
          message: 'This session has no questions.',
        ),
      );
    }
    final canPop = _allowPop || _finished || _submitted.isEmpty;
    return PopScope(
      canPop: canPop,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBlockedPop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_finished ? 'Session summary' : 'Practice'),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Divider(height: 1, color: colors.border),
          ),
          actions: [
            if (!_finished && _submitted.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: TextButton(
                  key: const ValueKey('finish-session-button'),
                  onPressed: _saving ? null : _confirmFinish,
                  child: const Text('Finish'),
                ),
              ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: _finished ? _buildSummary(context) : _buildQuestion(context),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Question view
  // ---------------------------------------------------------------------------

  Widget _buildQuestion(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    final item = _item;
    final record = _submitted[_index];
    final selfAssessed = item.isSelfAssessed;
    final revealed = _revealed.contains(_index);
    final total = widget.items.length;
    final subjectName = widget.services.mistakeStore.classNameFor(
      item.subjectId,
    );
    final raw = _currentAnswer(item);
    final allAnswered = _submitted.length == total;

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        PageWidth(
          maxWidth: 740,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 36),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'Question ${_index + 1} of $total',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${_submitted.length} answered',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ProgressBar(
                value: total == 0 ? 0 : _submitted.length / total,
                height: 3.5,
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var i = 0; i < total; i++) _navigatorButton(i),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  Pill(label: subjectName),
                  Pill(label: item.displayTopic),
                  if (selfAssessed)
                    const Pill(label: 'Self-check')
                  else
                    Pill(label: item.type.label),
                  if (record != null)
                    Pill(
                      label: record.isCorrect ? 'Correct' : 'Missed',
                      color: record.isCorrect ? colors.success : colors.danger,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              SurfaceCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (item.imageBytes != null) ...[
                      Container(
                        width: double.infinity,
                        height: 200,
                        decoration: BoxDecoration(
                          color: colors.surfaceRaised,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: colors.border),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.memory(
                            item.imageBytes!,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    Text(
                      item.displayPrompt,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: 18,
                        height: 1.45,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 20),
                    _buildInput(context, item, record),
                    if (_finishError != null) ...[
                      const SizedBox(height: 12),
                      MessageBanner(message: _finishError!, isError: true),
                    ],
                    const SizedBox(height: 16),
                    if (record != null) ...[
                      _FeedbackPanel(item: item, record: record),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          key: const ValueKey('practice-next-button'),
                          onPressed: _goNext,
                          child: Text(
                            allAnswered ? 'Finish session' : 'Next question',
                          ),
                        ),
                      ),
                    ] else ...[
                      if (selfAssessed && revealed) ...[
                        _ExpectedBox(item: item),
                        const SizedBox(height: 12),
                      ],
                      if (_saveError != null) ...[
                        MessageBanner(message: _saveError!, isError: true),
                        const SizedBox(height: 10),
                      ],
                      if (selfAssessed)
                        revealed
                            ? Row(
                                children: [
                                  Expanded(
                                    child: FilledButton(
                                      key: const ValueKey(
                                        'self-correct-button',
                                      ),
                                      onPressed: _saving
                                          ? null
                                          : () => _submitSelf(item, true),
                                      child: const Text('I got it right'),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: OutlinedButton(
                                      key: const ValueKey('self-wrong-button'),
                                      onPressed: _saving
                                          ? null
                                          : () => _submitSelf(item, false),
                                      child: const Text('I missed it'),
                                    ),
                                  ),
                                ],
                              )
                            : SizedBox(
                                width: double.infinity,
                                child: FilledButton(
                                  key: const ValueKey('show-answer-button'),
                                  onPressed: _saving
                                      ? null
                                      : () => setState(
                                          () => _revealed.add(_index),
                                        ),
                                  child: const Text('Show answer'),
                                ),
                              )
                      else
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            key: const ValueKey('submit-answer-button'),
                            onPressed:
                                _saving || !PracticeGrader.canSubmit(item, raw)
                                ? null
                                : () => _submitAuto(item),
                            child: Text(_saving ? 'Saving…' : 'Submit answer'),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _navigatorButton(int i) {
    final colors = AppColors.of(context);
    final record = _submitted[i];
    final current = i == _index;
    var background = colors.surface;
    var border = colors.border;
    var foreground = colors.textMuted;
    if (record != null) {
      final tint = record.isCorrect ? colors.success : colors.danger;
      background = tint.withValues(alpha: 0.1);
      border = tint.withValues(alpha: 0.45);
      foreground = tint;
    }
    if (current) {
      background = colors.accent;
      border = colors.accent;
      foreground = colors.onAccent;
    }
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Tooltip(
        message: 'Question ${i + 1}',
        child: InkWell(
          key: ValueKey('practice-navigator-$i'),
          onTap: () => _goTo(i),
          borderRadius: BorderRadius.circular(7),
          child: Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: border),
            ),
            child: Text(
              '${i + 1}',
              style: TextStyle(
                color: foreground,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInput(
    BuildContext context,
    PracticeItem item,
    _SubmittedAnswer? record,
  ) {
    final hasOptions = item.options.length >= 2;
    if (item.type == MistakeQuestionType.multipleChoice && hasOptions) {
      return Column(
        children: [
          for (var i = 0; i < item.options.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _OptionTile(
                index: i,
                text: item.options[i],
                selected: _draftChoice[_index] == i,
                correct: item.correctOptionIndexes.contains(i),
                showResult:
                    record != null ||
                    (_revealed.contains(_index) && item.isSelfAssessed),
                enabled: record == null && !_saving,
                onTap: () => setState(() => _draftChoice[_index] = i),
              ),
            ),
        ],
      );
    }
    if (item.type == MistakeQuestionType.multipleSelect && hasOptions) {
      final selected = _draftSelections[_index] ?? <int>{};
      return Column(
        children: [
          for (var i = 0; i < item.options.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _OptionTile(
                index: i,
                text: item.options[i],
                selected: selected.contains(i),
                correct: item.correctOptionIndexes.contains(i),
                showResult:
                    record != null ||
                    (_revealed.contains(_index) && item.isSelfAssessed),
                enabled: record == null && !_saving,
                onTap: () => setState(() {
                  final set = _draftSelections.putIfAbsent(_index, () => {});
                  if (!set.add(i)) set.remove(i);
                }),
              ),
            ),
        ],
      );
    }
    final selfAssessed = item.isSelfAssessed;
    return TextField(
      key: const ValueKey('practice-answer-field'),
      controller: _textController,
      enabled: record == null && !_saving,
      minLines: 1,
      maxLines: 5,
      keyboardType: item.type == MistakeQuestionType.numerical
          ? const TextInputType.numberWithOptions(decimal: true, signed: true)
          : TextInputType.multiline,
      onChanged: (value) {
        _draftText[_index] = value;
        setState(() {});
      },
      decoration: InputDecoration(
        labelText: selfAssessed ? 'Your answer (optional)' : 'Your answer',
        hintText: item.type == MistakeQuestionType.numerical
            ? 'Type a number'
            : selfAssessed
            ? 'Write your answer before revealing the solution.'
            : 'Type your answer',
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Summary view
  // ---------------------------------------------------------------------------

  Widget _buildSummary(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    final answered = _submitted.length;
    final correct = _submitted.values
        .where((record) => record.isCorrect)
        .length;
    final missed = answered - correct;
    final skipped = widget.items.length - answered;
    final ratio = answered == 0 ? 0.0 : correct / answered;
    final retryIndexes = [
      for (var i = 0; i < widget.items.length; i++)
        if (_submitted[i] != null && !_submitted[i]!.isCorrect) i,
    ];
    final message = answered == 0
        ? 'No questions were answered in this session.'
        : missed == 0 && skipped == 0
        ? 'Every question answered accurately.'
        : ratio >= 0.7
        ? 'Missed items have been rescheduled sooner.'
        : 'Review intervals updated based on your results.';

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        PageWidth(
          maxWidth: 740,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 36),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SurfaceCard(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Session complete', style: theme.textTheme.bodySmall),
                    const SizedBox(height: 8),
                    Text(
                      formatPercent(ratio),
                      style: theme.textTheme.displaySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        fontSize: 38,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$correct of $answered answered correctly',
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 14),
                    ProgressBar(
                      value: ratio,
                      height: 4,
                      color: ratio >= 0.7
                          ? colors.success
                          : ratio >= 0.4
                          ? colors.warning
                          : colors.danger,
                    ),
                    const SizedBox(height: 12),
                    Text(message, style: theme.textTheme.bodySmall),
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 26,
                      runSpacing: 12,
                      children: [
                        _SummaryStat(label: 'Correct', value: '$correct'),
                        _SummaryStat(label: 'Missed', value: '$missed'),
                        _SummaryStat(label: 'Skipped', value: '$skipped'),
                        _SummaryStat(
                          label: 'Duration',
                          value: formatDuration(
                            DateTime.now().difference(_startedAt).inSeconds,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (_finishError != null) ...[
                const SizedBox(height: 12),
                MessageBanner(message: _finishError!, isError: true),
              ],
              const SizedBox(height: 20),
              Text('Question review', style: theme.textTheme.titleMedium),
              const SizedBox(height: 10),
              for (var i = 0; i < widget.items.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _SummaryRow(
                    number: i + 1,
                    item: widget.items[i],
                    record: _submitted[i],
                  ),
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (retryIndexes.isNotEmpty)
                    FilledButton(
                      key: const ValueKey('retry-incorrect-button'),
                      onPressed: _saving
                          ? null
                          : () {
                              final retryItems = [
                                for (final index in retryIndexes)
                                  widget.items[index],
                              ];
                              Navigator.of(context).pushReplacement(
                                MaterialPageRoute<void>(
                                  builder: (_) => PracticeSessionScreen(
                                    services: widget.services,
                                    items: retryItems,
                                    mode: widget.mode,
                                    subjectId: widget.subjectId,
                                  ),
                                ),
                              );
                            },
                      child: Text('Retry missed (${retryIndexes.length})'),
                    ),
                  OutlinedButton(
                    key: const ValueKey('session-done-button'),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Done'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SummaryStat extends StatelessWidget {
  const _SummaryStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.labelMedium),
        const SizedBox(height: 3),
        Text(
          value,
          style: theme.textTheme.titleMedium?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.index,
    required this.text,
    required this.selected,
    required this.correct,
    required this.showResult,
    required this.enabled,
    required this.onTap,
  });

  final int index;
  final String text;
  final bool selected;
  final bool correct;
  final bool showResult;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    var borderColor = colors.border;
    var background = colors.surface;
    var badgeBackground = colors.surfaceRaised;
    var badgeBorder = colors.border;
    var badgeForeground = colors.textMuted;

    if (showResult) {
      if (correct) {
        borderColor = colors.success.withValues(alpha: 0.65);
        background = colors.success.withValues(alpha: 0.08);
        badgeBackground = colors.success;
        badgeBorder = colors.success;
        badgeForeground = Colors.white;
      } else if (selected) {
        borderColor = colors.danger.withValues(alpha: 0.65);
        background = colors.danger.withValues(alpha: 0.08);
        badgeBackground = colors.danger;
        badgeBorder = colors.danger;
        badgeForeground = Colors.white;
      }
    } else if (selected) {
      borderColor = colors.borderStrong;
      background = colors.surfaceRaised;
      badgeBackground = colors.accent;
      badgeBorder = colors.accent;
      badgeForeground = colors.onAccent;
    }

    return Material(
      color: background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('practice-option-$index'),
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: badgeBackground,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: badgeBorder),
                ),
                child: Text(
                  String.fromCharCode(65 + index),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: badgeForeground,
                  ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Text(
                    text,
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExpectedBox extends StatelessWidget {
  const _ExpectedBox({required this.item});

  final PracticeItem item;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceRaised,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Expected answer', style: theme.textTheme.labelMedium),
          const SizedBox(height: 4),
          Text(item.expectedAnswerText, style: theme.textTheme.bodyMedium),
          if (item.explanation.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Explanation', style: theme.textTheme.labelMedium),
            const SizedBox(height: 4),
            Text(
              item.explanation,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.text,
                height: 1.5,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            'Compare your response against the expected solution to schedule the next review.',
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _FeedbackPanel extends StatelessWidget {
  const _FeedbackPanel({required this.item, required this.record});

  final PracticeItem item;
  final _SubmittedAnswer record;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    final tint = record.isCorrect ? colors.success : colors.danger;
    final title = record.selfAssessed
        ? (record.isCorrect ? 'Marked as correct' : 'Marked as missed')
        : (record.isCorrect ? 'Correct!' : 'Not quite');
    final yourAnswer = PracticeGrader.answerLabel(item, record.answer);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceRaised,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tint.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(color: colors.text),
              ),
            ],
          ),
          if (!record.isCorrect && record.answer != null) ...[
            const SizedBox(height: 8),
            Text('Your answer: $yourAnswer', style: theme.textTheme.bodySmall),
          ],
          const SizedBox(height: 10),
          Text('Expected answer', style: theme.textTheme.labelMedium),
          const SizedBox(height: 3),
          Text(
            item.expectedAnswerText,
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
          ),
          if (item.explanation.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Explanation', style: theme.textTheme.labelMedium),
            const SizedBox(height: 3),
            Text(
              item.explanation,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.text,
                height: 1.5,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.number,
    required this.item,
    required this.record,
  });

  final int number;
  final PracticeItem item;
  final _SubmittedAnswer? record;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    final dotColor = record == null
        ? colors.textMuted
        : record!.isCorrect
        ? colors.success
        : colors.danger;
    final label = record == null
        ? 'Skipped'
        : record!.selfAssessed
        ? (record!.isCorrect ? 'Self-checked: correct' : 'Self-checked: missed')
        : record!.isCorrect
        ? 'Correct'
        : 'Missed';
    final showExpected = record == null || !record!.isCorrect;
    return SurfaceCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 6,
            height: 6,
            margin: const EdgeInsets.only(top: 6),
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$number. ${excerpt(item.displayPrompt, maxLength: 110)}',
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
                ),
                const SizedBox(height: 4),
                Text(
                  '${item.displayTopic} · $label',
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
                ),
                if (showExpected) ...[
                  const SizedBox(height: 4),
                  Text(
                    record != null && record!.answer != null
                        ? 'Your answer: ${PracticeGrader.answerLabel(item, record!.answer)}'
                        : 'Expected: ${item.expectedAnswerText}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
