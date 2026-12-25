import 'package:flutter/material.dart';

import '../../app/app_theme.dart';
import '../../app/widgets.dart';
import '../../core/formatting.dart';
import '../../data/practice_store.dart';
import '../../models/mistake.dart';
import '../../models/mistake_class.dart';
import '../../models/practice_item.dart';
import '../../models/question.dart';
import '../../services/question_generation_service.dart';
import '../../services/question_validator.dart';

class QuestionGenerationScreen extends StatefulWidget {
  const QuestionGenerationScreen({
    super.key,
    required this.classes,
    required this.store,
    required this.generator,
    this.initialClassId,
    this.sourceMistake,
  });

  final List<MistakeClass> classes;
  final PracticeStore store;
  final QuestionGenerator generator;
  final String? initialClassId;
  final Mistake? sourceMistake;

  @override
  State<QuestionGenerationScreen> createState() =>
      _QuestionGenerationScreenState();
}

class _QuestionGenerationScreenState extends State<QuestionGenerationScreen> {
  final _topicController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  String? _classId;
  String _difficulty = 'Medium';
  int _questionCount = 3;
  QuestionType _type = QuestionType.mcq;
  List<Question> _generated = [];
  bool _generating = false;
  bool _saving = false;
  int _savedCount = 0;
  String? _error;
  String? _success;

  @override
  void initState() {
    super.initState();
    final source = widget.sourceMistake;
    final initial = widget.initialClassId ?? source?.classId;
    if (initial != null && widget.classes.any((entry) => entry.id == initial)) {
      _classId = initial;
    } else {
      _classId = widget.classes.firstOrNull?.id;
    }
    if (source != null) {
      if (source.topic.trim().isNotEmpty) {
        _topicController.text = source.topic.trim();
      }
      if (source.difficulty != null) {
        _difficulty = source.difficulty!.label;
      }
    }
  }

  @override
  void dispose() {
    _topicController.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    if (_generating || _saving || !_formKey.currentState!.validate()) return;
    if (_generated.isNotEmpty) {
      setState(() {
        _error = 'Save or discard this set before generating another.';
        _success = null;
      });
      return;
    }
    final selectedClass = widget.classes
        .where((entry) => entry.id == _classId)
        .firstOrNull;
    if (selectedClass == null) {
      setState(() => _error = 'Choose a class before generating questions.');
      return;
    }

    final source = widget.sourceMistake;
    final sourceItem = source == null ? null : PracticeItem.fromMistake(source);
    final request = QuestionGenerationRequest(
      subject: selectedClass.name,
      classId: selectedClass.id,
      topic: _topicController.text.trim(),
      difficulty: _difficulty,
      questionCount: _questionCount,
      type: _type,
      sourceQuestion: source?.displayPrompt,
      sourceCorrectAnswer: sourceItem?.expectedAnswerOrNull,
      sourceStudentAnswer: source?.originalAnswer,
      sourceWhyWrong: source?.whyWrong,
      sourceExplanation: source?.explanation,
    );
    setState(() {
      _generating = true;
      _error = null;
      _success = null;
      _generated = [];
    });

    try {
      final generated = await widget.generator.generate(request);
      if (generated.length != request.questionCount) {
        throw const QuestionGenerationException(
          'The generator returned an unexpected number of questions.',
        );
      }
      final ids = <String>{};
      for (final question in generated) {
        QuestionValidator.validate(question);
        if (question.classId != request.classId ||
            question.conceptName != request.topic ||
            question.type != request.type ||
            question.difficulty?.toLowerCase() !=
                request.difficulty.toLowerCase() ||
            !ids.add(question.id)) {
          throw const QuestionGenerationException(
            'The generator returned questions that do not match your request.',
          );
        }
      }
      if (!mounted) return;
      setState(() {
        _generated = generated;
        _success =
            'Generated ${generated.length} questions. Review them before saving.';
        _generating = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _generating = false;
      });
    }
  }

  Future<void> _saveQuestion(Question question) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.store.saveQuestion(question);
      if (!mounted) return;
      setState(() {
        _generated = _generated
            .where((entry) => entry.id != question.id)
            .toList();
        _savedCount++;
        _success = 'Question saved to your practice bank.';
        _saving = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'Question could not be saved: $error';
        _saving = false;
      });
    }
  }

  Future<void> _saveAll() async {
    if (_saving || _generated.isEmpty) return;
    final saving = List<Question>.of(_generated);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.store.saveQuestions(saving);
      if (!mounted) return;
      setState(() {
        _generated = [];
        _savedCount += saving.length;
        _success =
            'Saved ${saving.length} ${saving.length == 1 ? 'question' : 'questions'} to your practice bank.';
        _saving = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'Questions could not be saved: $error';
        _saving = false;
      });
    }
  }

  void _discard(Question question) {
    setState(() {
      _generated = _generated
          .where((entry) => entry.id != question.id)
          .toList();
      _success = 'Question discarded.';
      _error = null;
    });
  }

  void _discardAll() {
    setState(() {
      _generated = [];
      _success = 'Generated questions discarded.';
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final source = widget.sourceMistake;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_savedCount > 0);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Generate questions'),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Divider(height: 1, color: colors.border),
          ),
          leading: IconButton(
            tooltip: 'Back to practice',
            onPressed: () => Navigator.of(context).pop(_savedCount > 0),
            icon: const Icon(Icons.arrow_back_rounded, size: 19),
          ),
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 740),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 36),
                children: [
                  if (source != null) ...[
                    MessageBanner(
                      message:
                          'Using saved mistake as reference: '
                          '“${excerpt(source.displayPrompt, maxLength: 100)}”',
                    ),
                    const SizedBox(height: 14),
                  ],
                  _buildForm(),
                  if (_generating) ...[
                    const SizedBox(height: 28),
                    const Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Generating practice set…',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  if (_error case final error?) ...[
                    const SizedBox(height: 18),
                    _MessagePanel(message: error, isError: true),
                    if (_generated.isEmpty) ...[
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton(
                          onPressed: _generating || _saving ? null : _generate,
                          child: const Text('Retry'),
                        ),
                      ),
                    ],
                  ],
                  if (_success case final success?) ...[
                    const SizedBox(height: 14),
                    _MessagePanel(message: success, isError: false),
                  ],
                  if (!_generating && _generated.isEmpty) ...[
                    const SizedBox(height: 28),
                    _EmptyGenerationState(hasGenerated: _savedCount > 0),
                  ],
                  if (_generated.isNotEmpty) ...[
                    const SizedBox(height: 22),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${_generated.length} ${_generated.length == 1 ? 'question' : 'questions'} to review',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        TextButton(
                          onPressed: _saving ? null : _discardAll,
                          child: const Text('Discard all'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    for (final question in _generated) ...[
                      _GeneratedQuestionCard(
                        question: question,
                        saving: _saving,
                        onSave: () => _saveQuestion(question),
                        onDiscard: () => _discard(question),
                      ),
                      const SizedBox(height: 10),
                    ],
                    const SizedBox(height: 4),
                    FilledButton(
                      onPressed: _saving ? null : _saveAll,
                      child: Text(
                        _saving
                            ? 'Saving…'
                            : 'Save all ${_generated.length} ${_generated.length == 1 ? 'question' : 'questions'}',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildForm() => Form(
    key: _formKey,
    child: SurfaceCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(
            title: 'Create a practice set',
            subtitle: 'Configure topic, difficulty, and format.',
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _classId,
            decoration: const InputDecoration(labelText: 'Subject'),
            items: [
              for (final entry in widget.classes)
                DropdownMenuItem(value: entry.id, child: Text(entry.name)),
            ],
            onChanged: _generating || _saving
                ? null
                : (value) => setState(() => _classId = value),
            validator: (value) => value == null ? 'Choose a subject.' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _topicController,
            enabled: !_generating && !_saving,
            decoration: const InputDecoration(
              labelText: 'Topic',
              hintText: 'e.g. Projectile motion',
            ),
            textInputAction: TextInputAction.done,
            validator: (value) =>
                value == null || value.trim().isEmpty ? 'Enter a topic.' : null,
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final fields = [
                DropdownButtonFormField<String>(
                  initialValue: _difficulty,
                  decoration: const InputDecoration(labelText: 'Difficulty'),
                  items: const [
                    DropdownMenuItem(value: 'Easy', child: Text('Easy')),
                    DropdownMenuItem(value: 'Medium', child: Text('Medium')),
                    DropdownMenuItem(value: 'Hard', child: Text('Hard')),
                  ],
                  onChanged: _generating || _saving
                      ? null
                      : (value) {
                          if (value != null) {
                            setState(() => _difficulty = value);
                          }
                        },
                ),
                DropdownButtonFormField<int>(
                  initialValue: _questionCount,
                  decoration: const InputDecoration(labelText: 'Number'),
                  items: [
                    for (var count = 1; count <= 10; count++)
                      DropdownMenuItem(value: count, child: Text('$count')),
                  ],
                  onChanged: _generating || _saving
                      ? null
                      : (value) {
                          if (value != null) {
                            setState(() => _questionCount = value);
                          }
                        },
                ),
              ];
              if (constraints.maxWidth < 480) {
                return Column(
                  children: [fields[0], const SizedBox(height: 12), fields[1]],
                );
              }
              return Row(
                children: [
                  Expanded(child: fields[0]),
                  const SizedBox(width: 12),
                  Expanded(child: fields[1]),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<QuestionType>(
            initialValue: _type,
            decoration: const InputDecoration(labelText: 'Question type'),
            items: const [
              DropdownMenuItem(
                value: QuestionType.mcq,
                child: Text('Multiple choice'),
              ),
              DropdownMenuItem(
                value: QuestionType.shortAnswer,
                child: Text('Open-ended'),
              ),
              DropdownMenuItem(
                value: QuestionType.multipleSelect,
                child: Text('Select all that apply'),
              ),
            ],
            onChanged: _generating || _saving
                ? null
                : (value) {
                    if (value != null) setState(() => _type = value);
                  },
          ),
          const SizedBox(height: 18),
          FilledButton(
            key: const ValueKey('generate-questions-button'),
            onPressed: _generating || _saving ? null : _generate,
            child: Text(_generating ? 'Generating…' : 'Generate questions'),
          ),
        ],
      ),
    ),
  );
}

class _GeneratedQuestionCard extends StatelessWidget {
  const _GeneratedQuestionCard({
    required this.question,
    required this.saving,
    required this.onSave,
    required this.onDiscard,
  });

  final Question question;
  final bool saving;
  final VoidCallback onSave;
  final VoidCallback onDiscard;

  String get _answer {
    final answer = question.correctAnswer;
    final options = question.options;
    if (answer is int && options != null) {
      return answer >= 0 && answer < options.length
          ? options[answer]
          : '$answer';
    }
    if (answer is List && options != null) {
      return answer
          .whereType<int>()
          .where((index) => index >= 0 && index < options.length)
          .map((index) => options[index])
          .join(', ');
    }
    if (answer is List) return answer.join(', ');
    return '$answer';
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    return SurfaceCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Pill(label: question.conceptName),
              if (question.difficulty != null)
                Pill(label: question.difficulty!),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            question.prompt,
            style: theme.textTheme.titleMedium?.copyWith(
              fontSize: 15.5,
              height: 1.42,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (question.options case final options?) ...[
            const SizedBox(height: 10),
            for (var index = 0; index < options.length; index++)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${String.fromCharCode(65 + index)}. ${options[index]}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.text,
                  ),
                ),
              ),
          ],
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.surfaceRaised,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: colors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Answer: $_answer',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colors.text,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  question.explanation,
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              TextButton(
                onPressed: saving ? null : onDiscard,
                child: const Text('Discard'),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: saving ? null : onSave,
                child: const Text('Save question'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MessagePanel extends StatelessWidget {
  const _MessagePanel({required this.message, required this.isError});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) =>
      MessageBanner(message: message, isError: isError, isSuccess: !isError);
}

class _EmptyGenerationState extends StatelessWidget {
  const _EmptyGenerationState({required this.hasGenerated});

  final bool hasGenerated;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Text(
          hasGenerated ? 'No questions left to review' : 'Ready when you are',
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: 4),
        Text(
          hasGenerated
              ? 'Generate another set or return to practice.'
              : 'Select a subject and topic above to draft practice questions.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}
