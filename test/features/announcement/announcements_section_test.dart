import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/config/runtime_flags.dart';
import 'package:veryfyd/features/announcement/models/app_announcement.dart';
import 'package:veryfyd/features/announcement/services/announcement_coordinator.dart';
import 'package:veryfyd/features/announcement/widgets/announcements_section.dart';

AppAnnouncement make(String id, {String destination = 'none', String? label}) => AppAnnouncement(
  id: id,
  title: 'Title $id',
  message: 'Message $id',
  showOnce: true,
  actionDestination: destination,
  actionLabel: label,
);

void main() {
  late List<AppAnnouncement> answer;

  AnnouncementCoordinator coordinator() => AnnouncementCoordinator(
    fetch: (_, _) async => answer,
    platform: () => 'ios',
    version: () async => '1.0.0',
  );

  Future<AnnouncementCoordinator> pump(WidgetTester tester) async {
    final c = coordinator();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [AnnouncementsSection(coordinator: c), const Expanded(child: SizedBox())]))));
    await tester.pumpAndSettle();
    return c;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await RuntimeFlags.set(RuntimeFlags.announcements, true);
    answer = [make('a', destination: 'url', label: 'Update now'), make('b'), make('c')];
  });

  testWidgets('shows the first two with their message and the admin button, and "Show all" for the rest', (tester) async {
    await pump(tester);
    expect(find.text('Title a'), findsOneWidget);
    expect(find.text('Message a'), findsOneWidget);
    expect(find.text('Update now'), findsOneWidget);
    expect(find.text('Title b'), findsOneWidget);
    expect(find.text('Title c'), findsNothing);
    expect(find.text('Show all (3)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('announcements_toggle')));
    await tester.pumpAndSettle();
    expect(find.text('Title c'), findsOneWidget);
    expect(find.text('Show less'), findsOneWidget);
  });

  testWidgets('opening it counts them as seen', (tester) async {
    final c = await pump(tester);
    expect(c.unseen.value, 0);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList(AnnouncementCoordinator.bellSeenKey), containsAll(['a', 'b', 'c']));
  });

  testWidgets('the X closes a card, and the next one takes its place', (tester) async {
    final c = await pump(tester);
    expect(find.text('Title a'), findsOneWidget);
    await tester.tap(find.byKey(const Key('announcement_dismiss_a')));
    await tester.pumpAndSettle();
    expect(find.text('Title a'), findsNothing);
    expect(find.text('Title b'), findsOneWidget);
    expect(find.text('Title c'), findsOneWidget);
    expect(c.bell.value.map((a) => a.id), ['b', 'c']);

    // closed for good on this phone
    final again = coordinator();
    await again.refreshList();
    expect(again.bell.value.map((a) => a.id), ['b', 'c']);
  });

  testWidgets('closing the last one removes the section', (tester) async {
    answer = [make('only')];
    await pump(tester);
    await tester.tap(find.byKey(const Key('announcement_dismiss_only')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('announcements_section')), findsNothing);
  });

  testWidgets('nothing live: the section is not there at all', (tester) async {
    answer = [];
    await pump(tester);
    expect(find.byKey(const Key('announcements_section')), findsNothing);
  });

  testWidgets('a new announcement appears while the page is open', (tester) async {
    answer = [];
    final c = await pump(tester);
    expect(find.text('Title z'), findsNothing);
    answer = [make('z')];
    await c.next(force: true);
    await tester.pumpAndSettle();
    expect(find.text('Title z'), findsOneWidget);
  });
}
