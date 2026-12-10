import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:visibility_detector/visibility_detector.dart';

/// Why the post of the post detail page sits in a SliverList and not in a
/// SliverToBoxAdapter: a card scrolled far away must report that it is hidden
/// (that opens the comment sheet, and stops a video in the card).
void main() {
  setUp(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  Future<List<double>> scrollFarAway(WidgetTester tester, Widget Function(Widget child) wrap) async {
    final reports = <double>[];
    final controller = ScrollController();
    final post = VisibilityDetector(
      key: const Key('post'),
      onVisibilityChanged: (info) => reports.add(info.visibleFraction),
      child: const SizedBox(height: 300, child: Text('post')),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          controller: controller,
          slivers: [
            wrap(post),
            SliverList.builder(
              itemCount: 60,
              itemBuilder: (_, i) => SizedBox(height: 120, child: Text('comment $i')),
            ),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 10));
    controller.jumpTo(3000);
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump(const Duration(milliseconds: 10));
    return reports;
  }

  testWidgets('a post in a SliverList reports that it is hidden when scrolled away', (tester) async {
    final reports = await scrollFarAway(
      tester,
      (post) => SliverList(delegate: SliverChildListDelegate([post])),
    );

    expect(reports.first, 1.0);
    expect(reports.last, 0.0);
  });
}
