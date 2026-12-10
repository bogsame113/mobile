import 'package:equatable/equatable.dart';

class ApiReaction extends Equatable {
  final String id;
  final String name;
  final String emoji;
  final int displayOrder;

  const ApiReaction({
    required this.id,
    required this.name,
    required this.emoji,
    required this.displayOrder,
  });

  factory ApiReaction.fromJson(Map<String, dynamic> json) {
    try {
      final id = json['id'] ?? '';
      final name = json['name'] ?? '';
      final emoji = json['emoji'] ?? '';
      final displayOrder = json['display_order'] ?? 0;

      return ApiReaction(id: id, name: name, emoji: emoji, displayOrder: displayOrder);
    } catch (e) {
      throw Exception('Failed to parse API reaction: $e');
    }
  }

  Map<String, dynamic> toJson() {
    return {'id': id, 'name': name, 'emoji': emoji, 'display_order': displayOrder};
  }

  @override
  List<Object?> get props => [id, name, emoji, displayOrder];

  @override
  String toString() {
    return 'ApiReaction(id: $id, name: $name, emoji: $emoji, displayOrder: $displayOrder)';
  }

  // Helper method to get color based on reaction name
  static String getReactionColor(String name) {
    switch (name.toLowerCase()) {
      case 'like':
        return '#2196F3'; // Blue
      case 'love':
        return '#E91E63'; // Pink
      case 'funny':
        return '#FFC107'; // Amber
      case 'sad':
        return '#9E9E9E'; // Grey
      case 'angry':
        return '#FF5722'; // Deep Orange
      case 'wow':
        return '#FF9800'; // Orange
      default:
        return '#757575'; // Default grey
    }
  }

  // Helper method to convert hex color to Color object
  static int getColorValue(String name) {
    final colorString = getReactionColor(name).replaceFirst('#', '');
    return int.parse('FF$colorString', radix: 16);
  }
}
