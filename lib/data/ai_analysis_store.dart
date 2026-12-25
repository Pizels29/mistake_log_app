import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:hive_flutter/hive_flutter.dart';

import '../models/ai_models.dart';

class AiAnalysisStore {
  AiAnalysisStore(this._box);

  final Box<Map> _box;

  late final ValueListenable<Box<Map>> _changes = _box.listenable();

  ValueListenable<Box<Map>> get changes => _changes;

  Map<String, MistakeAnalysis> get all => {
    for (final entry in _box.toMap().entries)
      entry.key.toString(): MistakeAnalysis.fromMap(entry.value),
  };

  MistakeAnalysis? analysisFor(String mistakeId) {
    final raw = _box.get(mistakeId);
    if (raw == null) return null;
    return MistakeAnalysis.fromMap(raw);
  }

  Future<void> saveAnalysis(String mistakeId, MistakeAnalysis analysis) =>
      _box.put(mistakeId, analysis.toMap());

  Future<void> removeAnalysis(String mistakeId) => _box.delete(mistakeId);
}
