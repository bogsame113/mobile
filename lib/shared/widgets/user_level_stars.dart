import 'package:flutter/material.dart';

/// One yellow star per user level, drawn beside a name.
///
/// Level 1 is one star, level 5 is five. A missing level, or level 0 (minor),
/// draws nothing, so a name never shows a level that is not known.
class UserLevelStars extends StatelessWidget {
  const UserLevelStars({super.key, required this.level, this.size = 18});

  /// Most stars drawn; levels above it show this many.
  static const int maxStars = 5;

  static const Color starColor = Color(0xFFFFC107);

  final int? level;
  final double size;

  /// How many stars [level] shows.
  static int starsFor(int? level) {
    if (level == null || level < 1) return 0;
    return level > maxStars ? maxStars : level;
  }

  @override
  Widget build(BuildContext context) {
    final count = starsFor(level);
    if (count == 0) return const SizedBox.shrink();

    return Semantics(
      label: 'Level $count',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < count; i++)
            Icon(Icons.star_rounded, color: starColor, size: size),
        ],
      ),
    );
  }
}
