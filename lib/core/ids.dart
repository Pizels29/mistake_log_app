import 'dart:math';

final _random = Random();

/// Creates a sortable, collision-resistant local ID.
String newId([String prefix = 'id']) =>
    '$prefix-${DateTime.now().microsecondsSinceEpoch}-${_random.nextInt(1 << 32)}';
