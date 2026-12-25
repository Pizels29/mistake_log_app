class MistakeClass {
  const MistakeClass({required this.id, required this.name, this.updatedAt});

  final String id;
  final String name;
  final DateTime? updatedAt;

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'updatedAt': updatedAt?.toIso8601String(),
  };

  factory MistakeClass.fromMap(Map<dynamic, dynamic> map) => MistakeClass(
    id: map['id'] as String,
    name: map['name'] as String,
    updatedAt: map['updatedAt'] is String
        ? DateTime.tryParse(map['updatedAt'] as String)
        : null,
  );
}
