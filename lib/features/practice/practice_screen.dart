import 'dart:math';

import 'package:flutter/material.dart';

import '../../data/practice_store.dart';
import '../../models/attempt.dart';
import '../../models/mistake_class.dart';
import '../../models/question.dart';
import '../../services/grading_service.dart';
import '../../services/question_generation_service.dart';
import 'question_generation_screen.dart';

const _practiceSurface = Color(0xFF0D0D0D);
const _practiceLine = Color(0xFF242426);
const _practiceText = Color(0xFFF5F5F7);
const _practiceMuted = Color(0xFF98989D);

class PracticeScreen extends StatefulWidget {
  const PracticeScreen({
    super.key,
    required this.classes,
    required this.store,
    required this.questionGenerator,
  });

  final List<MistakeClass> classes;
  final PracticeStore store;
  final QuestionGenerator questionGenerator;

  @override
  State<PracticeScreen> createState() => _PracticeScreenState();
}

class _PracticeScreenState extends State<PracticeScreen> {
  final _gradingService = const GradingService();
  final _answerController = TextEditingController();
  final _stopwatch = Stopwatch();
  String? _selectedClassId;
  int _questionIndex = 0;
  int? _selectedOption;
  final Set<int> _selectedOptions = {};
  GradingResult? _result;
  String? _saveError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final classesWithQuestions = widget.store.questions
        .map((question) => question.classId)
        .toSet();
    _selectedClassId = widget.classes
        .where((entry) => classesWithQuestions.contains(entry.id))
        .map((entry) => entry.id)
        .firstOrNull;
    _selectedClassId ??= widget.classes.firstOrNull?.id;
    _stopwatch.start();
  }

  @override
  void dispose() {
    _stopwatch.stop();
    _answerController.dispose();
    super.dispose();
  }

  List<Question> get _questions {
    final classId = _selectedClassId;
    return classId == null ? const [] : widget.store.questionsForClass(classId);
  }

  Question? get _question => _questions.isEmpty
      ? null
      : _questions[_questionIndex % _questions.length];

  void _selectClass(String? classId) {
    if (_saving || classId == null || classId == _selectedClassId) return;
    setState(() {
      _selectedClassId = classId;
      _questionIndex = 0;
      _clearAnswer();
    });
  }

  void _clearAnswer() {
    _selectedOption = null;
    _selectedOptions.clear();
    _answerController.clear();
    _result = null;
    _saveError = null;
    _saving = false;
    _stopwatch
      ..reset()
      ..start();
  }

  dynamic _userAnswer(Question question) => switch (question.type) {
    QuestionType.mcq => _selectedOption,
    QuestionType.multipleSelect => _selectedOptions.toList()..sort(),
    QuestionType.numerical ||
    QuestionType.shortAnswer => _answerController.text,
  };

  Future<void> _submit(Question question) async {
    if (_saving || _result != null) return;
    final userAnswer = _userAnswer(question);
    final result = _gradingService.grade(question, userAnswer);
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final now = DateTime.now();
      await widget.store.saveAttempt(
        Attempt(
          id: '${now.microsecondsSinceEpoch}-${Random().nextInt(1 << 32)}',
          questionId: question.id,
          classId: question.classId,
          conceptName: question.conceptName,
          userAnswer: userAnswer,
          isCorrect: result.isCorrect,
          timeSpentSeconds: _stopwatch.elapsed.inSeconds,
          attemptedAt: now,
        ),
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        _saving = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'Your attempt could not be saved: $error';
      });
    }
  }

  void _nextQuestion() {
    if (_questions.isEmpty) return;
    setState(() {
      _questionIndex = (_questionIndex + 1) % _questions.length;
      _clearAnswer();
    });
  }

  Future<void> _openGeneration() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => QuestionGenerationScreen(
          classes: widget.classes,
          store: widget.store,
          generator: widget.questionGenerator,
          initialClassId: _selectedClassId,
        ),
      ),
    );
    if (mounted && saved == true) {
      setState(() {
        _questionIndex = 0;
        _clearAnswer();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final questions = _questions;
    final question = _question;
    final selectedClassName = widget.classes
        .where((entry) => entry.id == _selectedClassId)
        .map((entry) => entry.name)
        .firstOrNull;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Practice'),
        actions: [
          TextButton.icon(
            onPressed: _saving ? null : _openGeneration,
            icon: const Icon(Icons.auto_awesome_outlined, size: 18),
            label: const Text('Generate'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _selectedClassId,
                  decoration: const InputDecoration(labelText: 'Class'),
                  items: [
                    for (final entry in widget.classes)
                      DropdownMenuItem(
                        value: entry.id,
                        child: Text(entry.name),
                      ),
                  ],
                  onChanged: _saving ? null : _selectClass,
                ),
                const SizedBox(height: 24),
                if (question == null)
                  _EmptyPracticeState(
                    className: selectedClassName,
                    hasClasses: widget.classes.isNotEmpty,
                  )
                else ...[
                  Text(
                    '${question.conceptName} · ${_questionIndex + 1} of ${questions.length}',
                    style: const TextStyle(
                      color: _practiceMuted,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Material(
                    color: _practiceSurface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: const BorderSide(color: _practiceLine),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            question.prompt,
                            style: const TextStyle(
                              color: _practiceText,
                              fontSize: 18,
                              height: 1.45,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 20),
                          _buildAnswerInput(question),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_result case final result?)
                    _FeedbackPanel(result: result)
                  else if (_saveError case final error?)
                    _ErrorPanel(message: error),
                  const SizedBox(height: 16),
                  if (_result == null)
                    FilledButton(
                      onPressed: _saving ? null : () => _submit(question),
                      child: Text(_saving ? 'Saving…' : 'Submit answer'),
                    )
                  else
                    FilledButton(
                      onPressed: _nextQuestion,
                      child: const Text('Next question'),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAnswerInput(Question question) => switch (question.type) {
    QuestionType.mcq => Material(
      color: Colors.transparent,
      child: RadioGroup<int>(
        groupValue: _selectedOption,
        onChanged: (value) {
          if (_result == null && !_saving) {
            setState(() => _selectedOption = value);
          }
        },
        child: Column(
          children: [
            for (var index = 0;
                index < (question.options?.length ?? 0);
                index++)
              RadioListTile<int>(
                value: index,
                title: Text(question.options![index]),
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
          ],
        ),
      ),
    ),
    QuestionType.multipleSelect => Column(
      children: [
        for (var index = 0; index < (question.options?.length ?? 0); index++)
          CheckboxListTile(
            value: _selectedOptions.contains(index),
            onChanged: _result == null && !_saving
                ? (value) => setState(() {
                    if (value == true) {
                      _selectedOptions.add(index);
                    } else {
                      _selectedOptions.remove(index);
                    }
                  })
                : null,
            title: Text(question.options![index]),
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
          ),
      ],
    ),
    QuestionType.numerical => TextField(
      controller: _answerController,
      enabled: _result == null && !_saving,
      keyboardType: const TextInputType.numberWithOptions(
        decimal: true,
        signed: true,
      ),
      decoration: const InputDecoration(
        labelText: 'Your answer',
        suffixText: 'Number',
      ),
    ),
    QuestionType.shortAnswer => TextField(
      controller: _answerController,
      enabled: _result == null && !_saving,
      minLines: 1,
      maxLines: 4,
      decoration: const InputDecoration(labelText: 'Your answer'),
    ),
  };
}

class _FeedbackPanel extends StatelessWidget {
  const _FeedbackPanel({required this.result});

  final GradingResult result;

  @override
  Widget build(BuildContext context) {
    final color = result.isCorrect
        ? const Color(0xFF3DDC84)
        : const Color(0xFFFF6B6B);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        border: Border.all(color: color.withValues(alpha: 0.6)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            result.isCorrect ? 'Correct!' : 'Not quite',
            style: TextStyle(color: color, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            result.explanation,
            style: const TextStyle(color: _practiceText, height: 1.4),
          ),
        ],
      ),
    );
  }
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFFF6B6B).withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(message, style: const TextStyle(color: Color(0xFFFF6B6B))),
  );
}

class _EmptyPracticeState extends StatelessWidget {
  const _EmptyPracticeState({
    required this.className,
    required this.hasClasses,
  });

  final String? className;
  final bool hasClasses;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40),
    child: Column(
      children: [
        Text(
          hasClasses
              ? 'No practice questions for ${className ?? 'this class'}'
              : 'No classes available',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: _practiceText,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Choose another class to find available questions.',
          textAlign: TextAlign.center,
          style: TextStyle(color: _practiceMuted),
        ),
      ],
    ),
  );
}
