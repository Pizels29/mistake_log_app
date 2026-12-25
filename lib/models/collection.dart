class MistakeCollection {
  const MistakeCollection({
    required this.id,
    required this.name,
    required this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;
  final DateTime createdAt;
  final DateTime? updatedAt;

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt?.toIso8601String(),
  };

  factory MistakeCollection.fromMap(Map<dynamic, dynamic> map) =>
      MistakeCollection(
        id: map['id'] as String,
        name: map['name'] as String,
        createdAt: DateTime.parse(map['createdAt'] as String),
        updatedAt: map['updatedAt'] is String
            ? DateTime.tryParse(map['updatedAt'] as String)
            : null,
      );
}
