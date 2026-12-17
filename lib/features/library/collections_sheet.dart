import 'package:flutter/material.dart';

import '../../app/app_theme.dart';
import '../../app/widgets.dart';
import '../../data/mistake_store.dart';
import '../../models/collection.dart';

/// Shows collections as a scrollable sheet.
///
/// With [selected] set, it works as a picker and returns the chosen IDs when
/// the user taps Apply. Without [selected], it manages collections directly
/// (create, rename, delete).
class CollectionsSheet extends StatefulWidget {
  const CollectionsSheet({super.key, required this.store, this.selected});

  final MistakeStore store;
  final Set<String>? selected;

  @override
  State<CollectionsSheet> createState() => _CollectionsSheetState();
}

/// Owns its text controller so it is disposed only after the dialog route
/// (including its exit animation) has left the tree.
class _RenameCollectionDialog extends StatefulWidget {
  const _RenameCollectionDialog({required this.initialName});

  final String initialName;

  @override
  State<_RenameCollectionDialog> createState() =>
      _RenameCollectionDialogState();
}

class _RenameCollectionDialogState extends State<_RenameCollectionDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialName,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rename collection'),
      content: TextField(
        key: const ValueKey('rename-collection-field'),
        controller: _controller,
        autofocus: true,
        maxLength: 60,
        decoration: const InputDecoration(labelText: 'Name'),
        onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('rename-collection-save-button'),
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _CollectionsSheetState extends State<CollectionsSheet> {
  final _nameController = TextEditingController();
  late Set<String> _selected;
  String? _error;
  bool _busy = false;

  bool get _pickMode => widget.selected != null;

  @override
  void initState() {
    super.initState();
    _selected = {...?widget.selected};
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a collection name.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final created = await widget.store.addCollection(name);
      if (!mounted) return;
      _nameController.clear();
      setState(() {
        _selected.add(created.id);
        _busy = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = errorMessage(error);
        _busy = false;
      });
    }
  }

  Future<void> _rename(MistakeCollection collection) async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) =>
          _RenameCollectionDialog(initialName: collection.name),
    );
    if (name == null || !mounted) return;
    try {
      await widget.store.renameCollection(collection.id, name);
      if (mounted) setState(() => _error = null);
    } catch (error) {
      if (mounted) setState(() => _error = errorMessage(error));
    }
  }

  Future<void> _delete(MistakeCollection collection) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete "${collection.name}"?',
      message:
          'The mistakes in this collection are kept. Only the collection is '
          'removed.',
      confirmLabel: 'Delete collection',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    try {
      await widget.store.deleteCollection(collection.id);
      if (!mounted) return;
      setState(() {
        _selected.remove(collection.id);
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = errorMessage(error));
    }
  }

  void _toggle(String id) {
    setState(() {
      if (!_selected.add(id)) _selected.remove(id);
    });
  }

  void _apply() => Navigator.of(context).pop(Set<String>.from(_selected));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final store = widget.store;
    return FractionallySizedBox(
      heightFactor: 0.78,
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
                        _pickMode ? 'Add to collections' : 'Collections',
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                    if (_pickMode)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FilledButton(
                          key: const ValueKey('save-collections-button'),
                          onPressed: _apply,
                          child: const Text('Apply'),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                child: Text(
                  _pickMode
                      ? 'Pick one or more collections for this mistake.'
                      : 'Group related mistakes into collections.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('new-collection-field'),
                        controller: _nameController,
                        maxLength: 60,
                        textCapitalization: TextCapitalization.sentences,
                        onSubmitted: (_) => _create(),
                        decoration: const InputDecoration(
                          labelText: 'New collection',
                          hintText: 'e.g. Quadratics slips',
                          counterText: '',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: FilledButton(
                        key: const ValueKey('create-collection-button'),
                        onPressed: _busy ? null : _create,
                        child: const Text('Create'),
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
                child: store.collectionsBox == null
                    ? const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20),
                        child: MessageBanner(
                          message:
                              'Collections are not available in this build.',
                        ),
                      )
                    : ListenableBuilder(
                        listenable: store.collectionsChanges!,
                        builder: (context, _) {
                          final collections = store.collections;
                          if (collections.isEmpty) {
                            return const EmptyState(
                              icon: Icons.folder_open_rounded,
                              title: 'No collections yet',
                              message:
                                  'Create a collection above to group related '
                                  'mistakes.',
                            );
                          }
                          return ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                            itemCount: collections.length,
                            itemBuilder: (context, index) {
                              final collection = collections[index];
                              final count = store.all
                                  .where(
                                    (mistake) => mistake.collectionIds
                                        .contains(collection.id),
                                  )
                                  .length;
                              final checked =
                                  _selected.contains(collection.id);
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Row(
                                  children: [
                                    if (_pickMode)
                                      Checkbox(
                                        value: checked,
                                        onChanged: (_) =>
                                            _toggle(collection.id),
                                      )
                                    else
                                      const SizedBox(width: 12),
                                    Expanded(
                                      child: InkWell(
                                        onTap: _pickMode
                                            ? () => _toggle(collection.id)
                                            : null,
                                        borderRadius: BorderRadius.circular(8),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 8,
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                collection.name,
                                                style: theme
                                                    .textTheme
                                                    .titleSmall,
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                '$count '
                                                '${count == 1 ? 'mistake' : 'mistakes'}',
                                                style: theme.textTheme.bodySmall
                                                    ?.copyWith(fontSize: 11),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Rename ${collection.name}',
                                      onPressed: () => _rename(collection),
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 18,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Delete ${collection.name}',
                                      onPressed: () => _delete(collection),
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 18,
                                      ),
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
