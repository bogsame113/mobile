import 'package:equatable/equatable.dart';

class Reaction extends Equatable {
  final String id;
  final String name;
  final DateTime createdAt;
  final DateTime updatedAt;

  const Reaction({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
  });

  factory Reaction.fromJson(Map<String, dynamic> json) {
    try {
      // Log the incoming JSON for debugging

      // Handle different field name formats (snake_case or camelCase)
      final id = json['id'] ?? json['Id'] ?? json['_id'] ?? '';
      final name = json['name'] ?? json['Name'] ?? '';

      // Handle different date formats and field names
      DateTime? createdAt;
      if (json['created_at'] != null) {
        createdAt = DateTime.parse(json['created_at']);
      } else if (json['createdAt'] != null) {
        createdAt = DateTime.parse(json['createdAt']);
      } else if (json['CreatedAt'] != null) {
        createdAt = DateTime.parse(json['CreatedAt']);
      }

      DateTime? updatedAt;
      if (json['updated_at'] != null) {
        updatedAt = DateTime.parse(json['updated_at']);
      } else if (json['updatedAt'] != null) {
        updatedAt = DateTime.parse(json['updatedAt']);
      } else if (json['UpdatedAt'] != null) {
        updatedAt = DateTime.parse(json['UpdatedAt']);
      }

      return Reaction(
        id: id,
        name: name,
        createdAt: createdAt ?? DateTime.now(),
        updatedAt: updatedAt ?? DateTime.now(),
      );
    } catch (e) {
      // Return a default reaction with the error in the name for debugging
      return Reaction(
        id: 'error',
        name: 'Error: ${e.toString().substring(0, min(50, e.toString().length))}',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
    }
  }

  @override
  List<Object?> get props => [id, name, createdAt, updatedAt];
}

// Helper function to get the minimum of two integers
int min(int a, int b) => a < b ? a : b;
