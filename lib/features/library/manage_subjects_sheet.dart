import 'package:flutter/material.dart';

import '../../app/app_theme.dart';
import '../../app/widgets.dart';
import '../../core/ids.dart';
import '../../data/mistake_store.dart';
import '../../models/mistake_class.dart';

class ManageSubjectsSheet extends StatefulWidget {
  const ManageSubjectsSheet({super.key, required this.store});

  final MistakeStore store;

  @override
  State<ManageSubjectsSheet> createState() => _ManageSubjectsSheetState();
}

class _ManageSubjectsSheetState extends State<ManageSubjectsSheet> {
  final _nameController = TextEditingController();
  MistakeClass? _editing;
  String? _error;
  bool _adding = false;
  bool _saving = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _beginAdd() {
    setState(() {
      _adding = true;
      _editing = null;
      _error = null;
      _nameController.clear();
    });
  }

  void _beginEdit(MistakeClass subject) {
    setState(() {
      _adding = false;
      _editing = subject;
      _error = null;
      _nameController.text = subject.name;
    });
  }

  void _cancelEdit() {
    setState(() {
      _adding = false;
      _editing = null;
      _error = null;
      _saving = false;
      _nameController.clear();
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a subject name.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final editing = _editing;
      if (editing == null) {
        await widget.store.addClass(MistakeClass(id: newId('subject'), name: name));
      } else {
        await widget.store.renameClass(editing, name);
      }
      if (mounted) _cancelEdit();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = errorMessage(error);
      });
    }
  }

  Future<void> _remove(MistakeClass subject) async {
    final assigned = widget.store.all
        .where((mistake) => mistake.classId == subject.id)
        .length;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Remove ${subject.name}?',
      message: assigned == 0
          ? 'This subject will be removed.'
          : '$assigned ${assigned == 1 ? 'mistake' : 'mistakes'} will be kept in Unassigned.',
      confirmLabel: 'Remove subject',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    try {
      await widget.store.removeClass(subject);
      if (mounted) setState(() => _error = null);
    } catch (error) {
      if (mounted) setState(() => _error = errorMessage(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final store = widget.store;
    return FractionallySizedBox(
      heightFactor: 0.82,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 10),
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
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 14, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Subjects',
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilledButton.icon(
                        key: const ValueKey('add-subject-button'),
                        onPressed: _saving
                            ? null
                            : _adding
                            ? _cancelEdit
                            : _beginAdd,
                        icon: Icon(
                          _adding ? Icons.close_rounded : Icons.add_rounded,
                          size: 18,
                        ),
                        label: Text(_adding ? 'Cancel' : 'Add subject'),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                child: Text(
                  'Removing a subject keeps its mistakes in Unassigned.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
              if (_adding || _editing != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('subject-name-field'),
                          controller: _nameController,
                          autofocus: true,
                          maxLength: 60,
                          textCapitalization: TextCapitalization.words,
                          onSubmitted: (_) => _saving ? null : _save(),
                          decoration: const InputDecoration(
                            labelText: 'Subject name',
                            hintText: 'e.g. Chemistry',
                            counterText: '',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: FilledButton(
                          key: const ValueKey('save-subject-button'),
                          onPressed: _saving ? null : _save,
                          child: Text(_saving ? 'Saving…' : 'Save'),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: MessageBanner(message: _error!, isError: true),
                ),
              const SizedBox(height: 10),
              Expanded(
                child: ListenableBuilder(
                  listenable: store.classesChanges,
                  builder: (context, _) {
                    final subjects = store.classes;
                    return ListView.builder(
                      padding: const EdgeInsets.fromLTRB(20, 0, 12, 16),
                      itemCount: subjects.length,
                      itemBuilder: (context, index) {
                        final subject = subjects[index];
                        final count = store.all
                            .where((mistake) => mistake.classId == subject.id)
                            .length;
                        final isUnassigned =
                            subject.id == MistakeStore.unassignedClassId;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      subject.name,
                                      style: theme.textTheme.titleSmall,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '$count ${count == 1 ? 'mistake' : 'mistakes'}',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(fontSize: 11),
                                    ),
                                  ],
                                ),
                              ),
                              if (!isUnassigned) ...[
                                IconButton(
                                  tooltip: 'Edit ${subject.name}',
                                  onPressed: () => _beginEdit(subject),
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 18,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Remove ${subject.name}',
                                  onPressed: () => _remove(subject),
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 18,
                                  ),
                                ),
                              ] else
                                const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 10),
                                  child: Pill(label: 'Default'),
                                ),
                            ],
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
