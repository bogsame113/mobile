import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/core/services/frame_jank_reporter.dart';
import 'package:veryfyd/core/services/global_route_observer.dart';
import 'package:veryfyd/core/services/screen_frame_tag.dart';

void main() {
  late FrameJankReporter reporter;

  setUp(() {
    reporter = FrameJankReporter(sink: (screen, stats) async {}, refreshRate: () => 60);
    FrameJankReporter.instance = reporter;
  });

  tearDown(() => FrameJankReporter.instance = null);

  Widget app(Widget home) => MaterialApp(navigatorObservers: [globalRouteObserver], home: home);

  NavigatorState navigator(WidgetTester tester) =>
      tester.state<NavigatorState>(find.byType(Navigator));

  Route<void> plainRoute() =>
      MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('over')));

  testWidgets('tags the frames with its screen while its route is on top', (tester) async {
    await tester.pumpWidget(app(const Scaffold(body: ScreenFrameTag(screen: 'feed'))));

    expect(reporter.screen, 'feed');
  });

  testWidgets('says other while a route covers it and its screen again after the pop', (
    tester,
  ) async {
    await tester.pumpWidget(app(const Scaffold(body: ScreenFrameTag(screen: 'feed'))));

    navigator(tester).push(plainRoute());
    await tester.pumpAndSettle();
    expect(reporter.screen, 'other');

    navigator(tester).pop();
    await tester.pumpAndSettle();
    expect(reporter.screen, 'feed');
  });

  testWidgets('hands the tag back when it leaves the tree', (tester) async {
    await tester.pumpWidget(app(const Scaffold(body: ScreenFrameTag(screen: 'feed'))));
    expect(reporter.screen, 'feed');

    await tester.pumpWidget(const SizedBox());

    expect(reporter.screen, 'other');
  });

  testWidgets('a screen that replaces it keeps the tag when the old one is disposed', (
    tester,
  ) async {
    await tester.pumpWidget(app(const Scaffold(body: ScreenFrameTag(screen: 'feed'))));

    navigator(tester).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const Scaffold(body: ScreenFrameTag(screen: 'feed'))),
      (_) => false,
    );
    await tester.pumpAndSettle();

    expect(reporter.screen, 'feed');
  });

  testWidgets('built under a route that is not on top it waits for that route to be uncovered', (
    tester,
  ) async {
    final show = ValueNotifier<bool>(false);
    addTearDown(show.dispose);
    await tester.pumpWidget(
      app(
        Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: show,
            builder:
                (context, shown, _) =>
                    shown ? const ScreenFrameTag(screen: 'feed') : const SizedBox.shrink(),
          ),
        ),
      ),
    );
    navigator(tester).push(plainRoute());
    await tester.pumpAndSettle();

    show.value = true;
    await tester.pump();
    expect(find.byType(ScreenFrameTag, skipOffstage: false), findsOneWidget);
    expect(reporter.screen, 'other');

    navigator(tester).pop();
    await tester.pumpAndSettle();
    expect(reporter.screen, 'feed');
  });

  testWidgets('a push and a pop do not rebuild the widgets around it', (tester) async {
    var builds = 0;
    await tester.pumpWidget(
      app(
        Scaffold(
          body: Builder(
            builder: (context) {
              builds++;
              return const ScreenFrameTag(screen: 'feed');
            },
          ),
        ),
      ),
    );
    expect(builds, 1);

    navigator(tester).push(plainRoute());
    await tester.pumpAndSettle();
    navigator(tester).pop();
    await tester.pumpAndSettle();

    expect(builds, 1);
  });

  testWidgets('a reporter created after the tag mounted starts with the screen that owns it', (
    tester,
  ) async {
    FrameJankReporter.instance = null;
    expect(ScreenFrameTag.current, 'other');
    await tester.pumpWidget(app(const Scaffold(body: Text('home'))));

    navigator(tester).push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold(body: ScreenFrameTag(screen: 'feed'))),
    );
    await tester.pumpAndSettle();
    expect(ScreenFrameTag.current, 'feed');
    final lateReporter = FrameJankReporter(sink: (screen, stats) async {}, refreshRate: () => 60)
      ..screen = ScreenFrameTag.current;
    expect(lateReporter.screen, 'feed');

    navigator(tester).push(plainRoute());
    await tester.pumpAndSettle();
    expect(ScreenFrameTag.current, 'other');
    navigator(tester).pop();
    await tester.pumpAndSettle();
    expect(ScreenFrameTag.current, 'feed');

    navigator(tester).pop();
    await tester.pumpAndSettle();
    expect(ScreenFrameTag.current, 'other');
  });
}
