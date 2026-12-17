import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/app_theme.dart';
import '../../app/widgets.dart';
import '../../core/ids.dart';
import '../../data/mistake_store.dart';
import '../../models/mistake.dart';
import 'collections_sheet.dart';
import 'manage_subjects_sheet.dart';

class MistakeEditorScreen extends StatefulWidget {
  const MistakeEditorScreen({super.key, required this.store, this.mistake});

  final MistakeStore store;
  final Mistake? mistake;

  @override
  State<MistakeEditorScreen> createState() => _MistakeEditorScreenState();
}

class _MistakeEditorScreenState extends State<MistakeEditorScreen> {
  static const _defaultTags = [
    'conceptual',
    'procedural',
    'calculation',
    'careless',
    'misread question',
  ];

  final _formKey = GlobalKey<FormState>();
  final _picker = ImagePicker();

  final _promptController = TextEditingController();
  final _topicController = TextEditingController();
  final _modelAnswerController = TextEditingController();
  final _explanationController = TextEditingController();
  final _originalAnswerController = TextEditingController();
  final _whyWrongController = TextEditingController();
  final _notesController = TextEditingController();
  final _sourceController = TextEditingController();
  final _numericalController = TextEditingController();
  final _toleranceController = TextEditingController();
  final _acceptedController = TextEditingController();
  final _tagController = TextEditingController();

  final List<TextEditingController> _optionControllers = [];

  late String _classId;
  late MistakeQuestionType _type;
  MistakeDifficulty? _difficulty;
  late MistakePriority _priority;
  late List<String> _tags;
  late Set<String> _collectionIds;
  Set<int> _correctIndexes = {};
  Uint8List? _photoBytes;
  String? _photoError;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.mistake;
    final store = widget.store;
    _classId = existing != null &&
            store.classes.any((entry) => entry.id == existing.classId)
        ? existing.classId
        : MistakeStore.unassignedClassId;
    _type = existing?.questionType ?? MistakeQuestionType.openEnded;
    _difficulty = existing?.difficulty;
    _priority = existing?.priority ?? MistakePriority.normal;
    _tags = [...?existing?.tags];
    _collectionIds = {...?existing?.collectionIds};
    _photoBytes = existing?.photoBytes;

    _promptController.text = existing?.description ?? '';
    _topicController.text = existing?.topic ?? '';
    _modelAnswerController.text = existing?.modelAnswer ?? '';
    _explanationController.text = existing?.explanation ?? '';
    _originalAnswerController.text = existing?.originalAnswer ?? '';
    _whyWrongController.text = existing?.whyWrong ?? '';
    _notesController.text = existing?.notes ?? '';
    _sourceController.text = existing?.source ?? '';
    _acceptedController.text = existing?.acceptedAnswers.join(', ') ?? '';

    if (existing?.numericalAnswer != null) {
      _numericalController.text = _formatNumber(existing!.numericalAnswer!);
    }
    if (existing?.numericalTolerance != null) {
      _toleranceController.text = _formatNumber(existing!.numericalTolerance!);
    }

    if (_type == MistakeQuestionType.multipleChoice ||
        _type == MistakeQuestionType.multipleSelect) {
      final existingOptions = existing?.answerOptions ?? const <String>[];
      if (existingOptions.isEmpty) {
        _optionControllers.addAll(
          List.generate(4, (_) => TextEditingController()),
        );
      } else {
        for (final option in existingOptions) {
          _optionControllers.add(TextEditingController(text: option));
        }
        if (_optionControllers.length < 2) {
          while (_optionControllers.length < 2) {
            _optionControllers.add(TextEditingController());
          }
        }
      }
      _correctIndexes = {
        for (final index in existing?.correctOptionIndexes ?? const <int>[])
          if (index >= 0 && index < _optionControllers.length) index,
      };
    }
  }

  @override
  void dispose() {
    _promptController.dispose();
    _topicController.dispose();
    _modelAnswerController.dispose();
    _explanationController.dispose();
    _originalAnswerController.dispose();
    _whyWrongController.dispose();
    _notesController.dispose();
    _sourceController.dispose();
    _numericalController.dispose();
    _toleranceController.dispose();
    _acceptedController.dispose();
    _tagController.dispose();
    for (final controller in _optionControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  static String _formatNumber(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toString();
  }

  String? _nullable(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  void _setType(MistakeQuestionType type) {
    setState(() {
      _type = type;
      if (type == MistakeQuestionType.multipleChoice ||
          type == MistakeQuestionType.multipleSelect) {
        if (_optionControllers.isEmpty) {
          _optionControllers.addAll(
            List.generate(4, (_) => TextEditingController()),
          );
        }
      }
      if (type == MistakeQuestionType.multipleChoice &&
          _correctIndexes.length > 1) {
        final sorted = _correctIndexes.toList()..sort();
        _correctIndexes = {sorted.first};
      }
    });
  }

  void _addOption() {
    if (_optionControllers.length >= 8) return;
    setState(() => _optionControllers.add(TextEditingController()));
  }

  void _removeOption(int index) {
    if (_optionControllers.length <= 2) return;
    setState(() {
      final removed = _optionControllers.removeAt(index);
      WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
      final next = <int>{};
      for (final correct in _correctIndexes) {
        if (correct < index) next.add(correct);
        if (correct > index) next.add(correct - 1);
      }
      _correctIndexes = next;
    });
  }

  void _toggleCorrect(int index) {
    setState(() {
      if (_type == MistakeQuestionType.multipleChoice) {
        _correctIndexes = {index};
      } else if (_correctIndexes.contains(index)) {
        _correctIndexes.remove(index);
      } else {
        _correctIndexes.add(index);
      }
    });
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final file = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 82,
      );
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _photoBytes = bytes;
        _photoError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _photoError = 'Could not load that photo. Try again or paste text instead.';
      });
    }
  }

  Future<void> _showPhotoOptions() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Choose from gallery'),
                onTap: () => Navigator.of(context).pop('gallery'),
              ),
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('Take a photo'),
                onTap: () => Navigator.of(context).pop('camera'),
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded),
                title: const Text('Remove photo'),
                onTap: () => Navigator.of(context).pop('remove'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'remove':
        setState(() => _photoBytes = null);
      case 'gallery':
        await _pickImage(ImageSource.gallery);
      case 'camera':
        await _pickImage(ImageSource.camera);
    }
  }

  Future<void> _pasteIntoPrompt() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim();
      if (!mounted) return;
      if (text == null || text.isEmpty) {
        showSnack(context, 'The clipboard has no text.');
        return;
      }
      final current = _promptController.text;
      final next = current.trim().isEmpty ? text : '$current\n$text';
      _promptController.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
      setState(() {});
    } catch (error) {
      if (mounted) showSnack(context, 'Could not read the clipboard.');
    }
  }

  void _addTag([String? value]) {
    final tag = (value ?? _tagController.text).trim();
    if (tag.isEmpty) return;
    if (_tags.any((entry) => entry.toLowerCase() == tag.toLowerCase())) {
      _tagController.clear();
      return;
    }
    setState(() {
      _tags.add(tag);
      _tagController.clear();
    });
  }

  Future<void> _openSubjects() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ManageSubjectsSheet(store: widget.store),
    );
    if (!mounted) return;
    setState(() {
      if (!widget.store.classes.any((entry) => entry.id == _classId)) {
        _classId = MistakeStore.unassignedClassId;
      }
    });
  }

  Future<void> _pickCollections() async {
    if (widget.store.collectionsBox == null) return;
    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => CollectionsSheet(
        store: widget.store,
        selected: _collectionIds,
      ),
    );
    if (result != null && mounted) {
      setState(() => _collectionIds = result);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      double? numericalAnswer;
      double? tolerance;
      if (_type == MistakeQuestionType.numerical) {
        final rawAnswer = _numericalController.text.trim();
        if (rawAnswer.isNotEmpty) {
          numericalAnswer = double.tryParse(rawAnswer.replaceAll(',', '.'));
          if (numericalAnswer == null || !numericalAnswer.isFinite) {
            setState(() {
              _saving = false;
              _error =
                  'Enter a valid number for the numerical answer, or leave it empty.';
            });
            return;
          }
        }
        final rawTolerance = _toleranceController.text.trim();
        if (rawTolerance.isNotEmpty) {
          tolerance = double.tryParse(rawTolerance.replaceAll(',', '.'));
          if (tolerance == null || !tolerance.isFinite || tolerance < 0) {
            setState(() {
              _saving = false;
              _error = 'Tolerance must be a number of zero or more.';
            });
            return;
          }
        }
      }

      final options = <String>[];
      final correct = <int>[];
      if (_type == MistakeQuestionType.multipleChoice ||
          _type == MistakeQuestionType.multipleSelect) {
        final rawOptions = [
          for (final controller in _optionControllers) controller.text.trim(),
        ];
        for (var index = 0; index < rawOptions.length; index++) {
          final text = rawOptions[index];
          if (text.isEmpty) continue;
          final nextIndex = options.length;
          options.add(text);
          if (_correctIndexes.contains(index)) correct.add(nextIndex);
        }
        final distinct = {
          for (final option in options) option.toLowerCase(),
        };
        if (distinct.length != options.length) {
          setState(() {
            _saving = false;
            _error = 'Answer options must be different from each other.';
          });
          return;
        }
      }

      final accepted = _type == MistakeQuestionType.shortAnswer
          ? _acceptedController.text
                .split(RegExp(r'[,\n]'))
                .map((entry) => entry.trim())
                .where((entry) => entry.isNotEmpty)
                .toSet()
                .toList()
          : <String>[];

      final now = DateTime.now();
      final existing = widget.mistake;
      final mistake = Mistake(
        id: existing?.id ?? newId('mistake'),
        classId: _classId,
        description: _promptController.text.trim(),
        createdAt: existing?.createdAt ?? now,
        reviewed: existing?.reviewed ?? false,
        reviewedAt: existing?.reviewedAt,
        photoBytes: _photoBytes,
        tags: List.unmodifiable(_tags),
        topic: _topicController.text.trim(),
        difficulty: _difficulty,
        priority: _priority,
        questionType: _type,
        answerOptions: List.unmodifiable(
          _type == MistakeQuestionType.multipleChoice ||
                  _type == MistakeQuestionType.multipleSelect
              ? options
              : const <String>[],
        ),
        correctOptionIndexes: List.unmodifiable(
          correct.toSet().toList()..sort(),
        ),
        acceptedAnswers: List.unmodifiable(accepted),
        modelAnswer: _nullable(_modelAnswerController.text),
        explanation: _nullable(_explanationController.text),
        originalAnswer: _nullable(_originalAnswerController.text),
        whyWrong: _nullable(_whyWrongController.text),
        notes: _nullable(_notesController.text),
        source: _nullable(_sourceController.text),
        numericalAnswer: _type == MistakeQuestionType.numerical
            ? numericalAnswer
            : null,
        numericalTolerance: _type == MistakeQuestionType.numerical
            ? tolerance
            : null,
        collectionIds: List.unmodifiable(_collectionIds),
      );
      await widget.store.save(mistake);
      if (mounted) Navigator.of(context).pop(mistake);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Mistake could not be saved: ${errorMessage(error)}';
      });
    }
  }

  List<String> get _tagSuggestions {
    final existing = {for (final tag in _tags) tag.toLowerCase()};
    final seen = <String>{};
    final result = <String>[];
    for (final candidate in [...widget.store.allTags, ..._defaultTags]) {
      final lower = candidate.toLowerCase();
      if (existing.contains(lower) || !seen.add(lower)) continue;
      result.add(candidate);
    }
    return result.take(8).toList();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final subjects = store.classes;
    final existing = widget.mistake;
    final topicSuggestions = store.topicsFor(_classId);
    final collections = {
      for (final collection in store.collections) collection.id: collection.name,
    };
    final selectedCollections = [
      for (final id in _collectionIds)
        if (collections[id] != null) (id, collections[id]!),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(existing == null ? 'Add mistake' : 'Edit mistake'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: TextButton(
              key: const ValueKey('save-mistake-appbar-button'),
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Save'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              PageWidth(
                maxWidth: 820,
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      existing == null
                          ? 'Capture what happened while it is still fresh.'
                          : 'Update the question, answer, or notes.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 14),
                    _buildQuestionCard(context),
                    _buildClassifyCard(
                      context,
                      subjects: subjects,
                      topicSuggestions: topicSuggestions,
                    ),
                    _buildAnswerCard(context),
                    _buildAttemptCard(context),
                    _buildOrganizeCard(context, selectedCollections),
                    if (_error != null) ...[
                      MessageBanner(message: _error!, isError: true),
                      const SizedBox(height: 12),
                    ],
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        key: const ValueKey('save-mistake-button'),
                        onPressed: _saving ? null : _save,
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: Text(
                          _saving
                              ? 'Saving…'
                              : existing == null
                              ? 'Save mistake'
                              : 'Save changes',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card({
    required String title,
    String? subtitle,
    required Widget child,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: SurfaceCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title: title, subtitle: subtitle),
          const SizedBox(height: 14),
          child,
        ],
      ),
    ),
  );

  Widget _label(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(text, style: Theme.of(context).textTheme.labelMedium),
  );

  Widget _buildQuestionCard(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    return _card(
      title: 'Question',
      subtitle: 'Write or paste the problem. Add a photo if it helps.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextFormField(
            key: const ValueKey('mistake-prompt-field'),
            controller: _promptController,
            minLines: 3,
            maxLines: 8,
            maxLength: 1000,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Question or problem',
              hintText: 'e.g. Solve 2x + 5 = 17 and explain each step.',
              alignLabelWithHint: true,
            ),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Add the question or problem text.'
                : null,
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('paste-prompt-button'),
                onPressed: _pasteIntoPrompt,
                icon: const Icon(Icons.content_paste_rounded, size: 16),
                label: const Text('Paste text'),
              ),
              if (_photoBytes == null) ...[
                OutlinedButton.icon(
                  key: const ValueKey('add-photo-button'),
                  onPressed: () => _pickImage(ImageSource.gallery),
                  icon: const Icon(Icons.add_a_photo_outlined, size: 16),
                  label: const Text('Add photo'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _pickImage(ImageSource.camera),
                  icon: const Icon(Icons.photo_camera_outlined, size: 16),
                  label: const Text('Camera'),
                ),
              ],
            ],
          ),
          if (_photoBytes != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              height: 190,
              decoration: BoxDecoration(
                color: colors.surfaceRaised,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.border),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(_photoBytes!, fit: BoxFit.contain),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              children: [
                TextButton.icon(
                  key: const ValueKey('change-photo-button'),
                  onPressed: _showPhotoOptions,
                  icon: const Icon(Icons.photo_library_outlined, size: 16),
                  label: const Text('Change photo'),
                ),
                TextButton(
                  key: const ValueKey('remove-photo-button'),
                  onPressed: () => setState(() => _photoBytes = null),
                  style: TextButton.styleFrom(
                    foregroundColor: colors.danger,
                  ),
                  child: const Text('Remove'),
                ),
              ],
            ),
          ],
          if (_photoError != null) ...[
            const SizedBox(height: 8),
            Text(
              _photoError!,
              style: theme.textTheme.bodySmall?.copyWith(color: colors.danger),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildClassifyCard(
    BuildContext context, {
    required List<dynamic> subjects,
    required List<String> topicSuggestions,
  }) {
    final store = widget.store;
    return _card(
      title: 'Subject and topic',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String>(
            key: const ValueKey('mistake-subject-field'),
            initialValue: _classId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Subject'),
            items: [
              for (final subject in store.classes)
                DropdownMenuItem(value: subject.id, child: Text(subject.name)),
            ],
            onChanged: (value) {
              if (value == null) return;
              setState(() {
                _classId = value;
              });
            },
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('manage-subjects-button'),
              onPressed: _openSubjects,
              icon: const Icon(Icons.tune_rounded, size: 16),
              label: const Text('Manage subjects'),
            ),
          ),
          const SizedBox(height: 6),
          _label(context, 'Topic (optional)'),
          TextFormField(
            key: const ValueKey('mistake-topic-field'),
            controller: _topicController,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              hintText: 'e.g. Quadratic equations',
            ),
          ),
          if (topicSuggestions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 7,
              runSpacing: 6,
              children: [
                for (final topic in topicSuggestions.take(6))
                  ActionChip(
                    label: Text(topic),
                    onPressed: () {
                      setState(() => _topicController.text = topic);
                    },
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAnswerCard(BuildContext context) {
    return _card(
      title: 'Answer and solution',
      subtitle:
          'Pick a question type. Incomplete answers still work as '
          'self-check cards.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _label(context, 'Question type'),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final type in MistakeQuestionType.values)
                ChoiceChip(
                  key: ValueKey('type-${type.name}'),
                  label: Text(type.label),
                  selected: _type == type,
                  showCheckmark: false,
                  onSelected: (_) => _setType(type),
                ),
            ],
          ),
          const SizedBox(height: 16),
          _answerFields(context),
          const SizedBox(height: 16),
          _label(context, 'Solution or explanation (optional)'),
          TextFormField(
            key: const ValueKey('mistake-explanation-field'),
            controller: _explanationController,
            minLines: 2,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              hintText: 'Show the correct steps or the key idea.',
            ),
          ),
        ],
      ),
    );
  }

  Widget _answerFields(BuildContext context) => switch (_type) {
    MistakeQuestionType.multipleChoice ||
    MistakeQuestionType.multipleSelect => _optionFields(context),
    MistakeQuestionType.shortAnswer => _shortAnswerFields(context),
    MistakeQuestionType.numerical => _numericalFields(context),
    MistakeQuestionType.openEnded => _modelAnswerField(
      context,
      helper: 'Shown after you answer during practice. You check your own work.',
    ),
    MistakeQuestionType.imageBased => _modelAnswerField(
      context,
      helper: 'Practice shows the photo. You check your own answer against this.',
    ),
  };

  Widget _optionFields(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final multiple = _type == MistakeQuestionType.multipleSelect;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label(context, 'Answer options'),
        Text(
          multiple
              ? 'Tap the boxes to mark all correct options.'
              : 'Tap the circle to mark the correct option.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 10),
        for (var index = 0; index < _optionControllers.length; index++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Tooltip(
                  message: _correctIndexes.contains(index)
                      ? 'Correct answer'
                      : 'Mark as correct',
                  child: InkWell(
                    key: ValueKey('correct-toggle-$index'),
                    onTap: () => _toggleCorrect(index),
                    borderRadius: BorderRadius.circular(9),
                    child: Container(
                      width: 34,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _correctIndexes.contains(index)
                            ? colors.success.withValues(alpha: 0.16)
                            : colors.surfaceRaised,
                        shape: multiple
                            ? BoxShape.rectangle
                            : BoxShape.circle,
                        borderRadius: multiple
                            ? BorderRadius.circular(9)
                            : null,
                        border: Border.all(
                          color: _correctIndexes.contains(index)
                              ? colors.success
                              : colors.borderStrong,
                        ),
                      ),
                      child: _correctIndexes.contains(index)
                          ? Icon(
                              Icons.check_rounded,
                              size: 17,
                              color: colors.success,
                            )
                          : Text(
                              String.fromCharCode(65 + index),
                              style: theme.textTheme.labelMedium,
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: ValueKey('option-field-$index'),
                    controller: _optionControllers[index],
                    decoration: InputDecoration(
                      hintText: 'Option ${String.fromCharCode(65 + index)}',
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Remove option ${index + 1}',
                  onPressed: _optionControllers.length <= 2
                      ? null
                      : () => _removeOption(index),
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('add-option-button'),
            onPressed: _optionControllers.length >= 8 ? null : _addOption,
            icon: const Icon(Icons.add_rounded, size: 17),
            label: const Text('Add option'),
          ),
        ),
      ],
    );
  }

  Widget _shortAnswerFields(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label(context, 'Accepted answers'),
        TextFormField(
          key: const ValueKey('mistake-accepted-field'),
          controller: _acceptedController,
          minLines: 1,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'e.g. call stack, stack',
            helperText:
                'Separate answers with commas. Case and spacing are ignored.',
          ),
        ),
      ],
    );
  }

  Widget _numericalFields(BuildContext context) {
    final answerField = TextFormField(
      key: const ValueKey('mistake-numerical-field'),
      controller: _numericalController,
      keyboardType: const TextInputType.numberWithOptions(
        decimal: true,
        signed: true,
      ),
      decoration: const InputDecoration(
        labelText: 'Correct number',
        hintText: 'e.g. 9.8',
      ),
    );
    final toleranceField = TextFormField(
      key: const ValueKey('mistake-tolerance-field'),
      controller: _toleranceController,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: const InputDecoration(
        labelText: 'Tolerance (optional)',
        hintText: '0.001',
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 440) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label(context, 'Numerical answer'),
              answerField,
              const SizedBox(height: 12),
              toleranceField,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: answerField),
            const SizedBox(width: 12),
            Expanded(child: toleranceField),
          ],
        );
      },
    );
  }

  Widget _modelAnswerField(BuildContext context, {required String helper}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label(context, 'Model answer (optional)'),
        TextFormField(
          key: const ValueKey('mistake-model-answer-field'),
          controller: _modelAnswerController,
          minLines: 3,
          maxLines: 7,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText: 'Write the answer you should have given.',
            helperText: helper,
            helperMaxLines: 3,
            alignLabelWithHint: true,
          ),
        ),
      ],
    );
  }

  Widget _buildAttemptCard(BuildContext context) => _card(
    title: 'Your attempt',
    subtitle: 'Optional notes about what you did and why it went wrong.',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label(context, 'Original answer'),
        TextFormField(
          key: const ValueKey('mistake-original-answer-field'),
          controller: _originalAnswerController,
          minLines: 2,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            hintText: 'What you wrote or picked.',
          ),
        ),
        const SizedBox(height: 14),
        _label(context, 'Why it went wrong'),
        TextFormField(
          key: const ValueKey('mistake-why-wrong-field'),
          controller: _whyWrongController,
          minLines: 2,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            hintText: 'e.g. I forgot to flip the inequality sign.',
          ),
        ),
        const SizedBox(height: 14),
        _label(context, 'Notes for later'),
        TextFormField(
          key: const ValueKey('mistake-notes-field'),
          controller: _notesController,
          minLines: 2,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            hintText: 'Anything you want to remember next time.',
          ),
        ),
      ],
    ),
  );

  Widget _buildOrganizeCard(
    BuildContext context,
    List<(String, String)> selectedCollections,
  ) {
    return _card(
      title: 'Organize',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _label(context, 'Difficulty'),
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
          _label(context, 'Priority'),
          Wrap(
            spacing: 7,
            runSpacing: 6,
            children: [
              for (final priority in MistakePriority.values)
                ChoiceChip(
                  label: Text(priority.label),
                  selected: _priority == priority,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _priority = priority),
                ),
            ],
          ),
          const SizedBox(height: 16),
          _label(context, 'Tags'),
          if (_tags.isNotEmpty) ...[
            Wrap(
              spacing: 7,
              runSpacing: 6,
              children: [
                for (final tag in _tags)
                  InputChip(
                    label: Text(tag),
                    onDeleted: () => setState(() => _tags.remove(tag)),
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('mistake-tag-field'),
                  controller: _tagController,
                  textCapitalization: TextCapitalization.sentences,
                  onSubmitted: (_) => _addTag(),
                  decoration: const InputDecoration(hintText: 'Add a tag'),
                ),
              ),
              IconButton(
                key: const ValueKey('add-tag-button'),
                tooltip: 'Add tag',
                onPressed: _addTag,
                icon: const Icon(Icons.add_circle_outline_rounded),
              ),
            ],
          ),
          if (_tagSuggestions.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 7,
              runSpacing: 6,
              children: [
                for (final tag in _tagSuggestions)
                  ActionChip(
                    label: Text(tag),
                    onPressed: () => _addTag(tag),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          _label(context, 'Collections'),
          if (selectedCollections.isNotEmpty) ...[
            Wrap(
              spacing: 7,
              runSpacing: 6,
              children: [
                for (final entry in selectedCollections)
                  InputChip(
                    label: Text(entry.$2),
                    onDeleted: () =>
                        setState(() => _collectionIds.remove(entry.$1)),
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          OutlinedButton.icon(
            key: const ValueKey('editor-collections-button'),
            onPressed: _pickCollections,
            icon: const Icon(Icons.folder_outlined, size: 16),
            label: Text(
              selectedCollections.isEmpty
                  ? 'Choose collections'
                  : 'Edit collections',
            ),
          ),
          const SizedBox(height: 16),
          _label(context, 'Source (optional)'),
          TextFormField(
            key: const ValueKey('mistake-source-field'),
            controller: _sourceController,
            decoration: const InputDecoration(
              hintText: 'e.g. Unit 3 quiz, question 4',
            ),
          ),
        ],
      ),
    );
  }
}
