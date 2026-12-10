import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/widgets/user_level_stars.dart';

Widget _host(int? level) =>
    MaterialApp(home: Scaffold(body: UserLevelStars(level: level)));

void main() {
  test('one star per level, at most five', () {
    expect(UserLevelStars.starsFor(1), 1);
    expect(UserLevelStars.starsFor(3), 3);
    expect(UserLevelStars.starsFor(5), 5);
    expect(UserLevelStars.starsFor(6), 5);
    expect(UserLevelStars.starsFor(99), 5);
  });

  test('an unknown level or level 0 shows no stars', () {
    expect(UserLevelStars.starsFor(null), 0);
    expect(UserLevelStars.starsFor(0), 0);
    expect(UserLevelStars.starsFor(-1), 0);
  });

  testWidgets('draws that many yellow star icons', (tester) async {
    await tester.pumpWidget(_host(3));

    final icons = tester.widgetList<Icon>(find.byIcon(Icons.star_rounded));
    expect(icons.length, 3);
    expect(icons.every((icon) => icon.color == UserLevelStars.starColor), true);
  });

  testWidgets('draws nothing without a level', (tester) async {
    await tester.pumpWidget(_host(null));
    expect(find.byIcon(Icons.star_rounded), findsNothing);

    await tester.pumpWidget(_host(0));
    expect(find.byIcon(Icons.star_rounded), findsNothing);
  });
}
