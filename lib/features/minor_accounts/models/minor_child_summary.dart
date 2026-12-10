class MinorChildSummary {
  final String childUserId;
  final String parentUserId;
  final String email;
  final String firstName;
  final String lastName;
  final int level;
  final int relationship;
  final String relationshipLabel;
  final DateTime createdAt;
  final DateTime updatedAt;

  const MinorChildSummary({
    required this.childUserId,
    required this.parentUserId,
    required this.email,
    required this.firstName,
    required this.lastName,
    required this.level,
    required this.relationship,
    required this.relationshipLabel,
    required this.createdAt,
    required this.updatedAt,
  });

  factory MinorChildSummary.fromJson(Map<String, dynamic> json) {
    return MinorChildSummary(
      childUserId: json['child_user_id']?.toString() ?? '',
      parentUserId: json['parent_user_id']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      firstName: json['first_name']?.toString() ?? '',
      lastName: json['last_name']?.toString() ?? '',
      level: int.tryParse(json['level']?.toString() ?? '') ?? 0,
      relationship: int.tryParse(json['relationship']?.toString() ?? '') ?? 0,
      relationshipLabel: json['relationship_label']?.toString() ?? '',
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
      updatedAt: DateTime.tryParse(json['updated_at']?.toString() ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  String get displayName {
    final name = '$firstName $lastName'.trim();
    return name.isNotEmpty ? name : email;
  }
}

