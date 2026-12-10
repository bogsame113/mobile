import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/post/widgets/user_posts_empty_state.dart';

Widget _host(double height, VoidCallback onRefresh) => MaterialApp(
  home: Scaffold(
    body: Column(
      children: [
        SizedBox(
          width: 402,
          height: height,
          child: UserPostsEmptyState(onRefresh: onRefresh),
        ),
      ],
    ),
  ),
);

void main() {
  void tallScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(402, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  for (final height in [142.0, 60.0, 400.0, 800.0]) {
    testWidgets('fits a tab $height px tall without overflowing', (
      tester,
    ) async {
      tallScreen(tester);
      await tester.pumpWidget(_host(height, () {}));

      expect(tester.takeException(), isNull);
      expect(find.text('No posts yet'), findsOneWidget);
    });
  }

  testWidgets('is centred when there is room', (tester) async {
    tallScreen(tester);
    await tester.pumpWidget(_host(800, () {}));

    final centre = tester.getCenter(find.text('No posts yet'));
    expect(centre.dy, closeTo(400, 100));
  });

  testWidgets('can be scrolled to the button when the tab is short', (
    tester,
  ) async {
    var refreshed = 0;
    await tester.pumpWidget(_host(142, () => refreshed++));

    await tester.ensureVisible(find.text('Refresh'));
    await tester.pump();
    await tester.tap(find.text('Refresh'));

    expect(refreshed, 1);
  });
}
