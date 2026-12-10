import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/config/runtime_flags.dart';
import 'package:veryfyd/features/announcement/models/app_announcement.dart';
import 'package:veryfyd/features/announcement/services/announcement_coordinator.dart';

AppAnnouncement announcement(String id, {bool showOnce = true, int revision = 1}) => AppAnnouncement(
  id: id,
  title: 'Title $id',
  message: 'Message',
  showOnce: showOnce,
  actionDestination: 'none',
  revision: revision,
);

void main() {
  late List<List<String>> calls;
  late List<AppAnnouncement> answer;
  late DateTime clock;
  Object? failure;

  AnnouncementCoordinator build() => AnnouncementCoordinator(
    fetch: (platform, version) async {
      calls.add([platform, version]);
      final error = failure;
      if (error != null) throw error;
      return answer;
    },
    platform: () => 'ios',
    version: () async => '1.0.0',
    now: () => clock,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await RuntimeFlags.set(RuntimeFlags.announcements, true);
    calls = [];
    answer = [];
    failure = null;
    clock = DateTime(2026, 10, 20, 12);
  });

  test('asks the server with the platform and the app version', () async {
    answer = [announcement('a')];
    final shown = await build().next();
    expect(shown?.id, 'a');
    expect(calls, [
      ['ios', '1.0.0'],
    ]);
  });

  test('nothing to show when the server has nothing', () async {
    expect(await build().next(), isNull);
  });

  test('shows the newest one first, then the next one', () async {
    answer = [announcement('new'), announcement('old')];
    final coordinator = build();
    final first = await coordinator.next();
    expect(first?.id, 'new');
    await coordinator.markShown(first!);
    clock = clock.add(const Duration(hours: 1));
    expect((await coordinator.next())?.id, 'old');
  });

  test('a once-only announcement is never shown again on this phone, even after the app restarts', () async {
    answer = [announcement('a')];
    final first = build();
    await first.markShown((await first.next())!);

    final afterRestart = build();
    expect(await afterRestart.next(), isNull);
  });

  test('a republished announcement (a new revision) shows again to people who saw the first one', () async {
    answer = [announcement('a')];
    final first = build();
    await first.markShown((await first.next())!);
    expect(await build().next(), isNull, reason: 'seen');

    answer = [announcement('a', revision: 2)];
    final shown = await build().next();
    expect(shown?.id, 'a');
    expect(shown?.key, 'a#2');
    await first.markShown(shown!);
    expect(await build().next(), isNull, reason: 'the republished one is now seen as well');
  });

  test('a not-once announcement is shown once per app session', () async {
    answer = [announcement('a', showOnce: false)];
    final coordinator = build();
    final shown = await coordinator.next();
    await coordinator.markShown(shown!);
    clock = clock.add(const Duration(hours: 1));
    expect(await coordinator.next(), isNull);

    final nextSession = build();
    expect((await nextSession.next())?.id, 'a');
  });

  test('coming back to the app asks at most once every 15 minutes', () async {
    final coordinator = build();
    await coordinator.next();
    clock = clock.add(const Duration(minutes: 5));
    await coordinator.next();
    expect(calls.length, 1);
    clock = clock.add(const Duration(minutes: 11));
    await coordinator.next();
    expect(calls.length, 2);
  });

  test('a new sign-in asks again at once', () async {
    final coordinator = build();
    await coordinator.next();
    await coordinator.next(force: true);
    expect(calls.length, 2);
  });

  test('the runtime flag turns it off without asking the server', () async {
    await RuntimeFlags.set(RuntimeFlags.announcements, false);
    answer = [announcement('a')];
    expect(await build().next(), isNull);
    expect(calls, isEmpty);
  });

  test('a failing request means nothing to show, never an error', () async {
    failure = Exception('offline');
    expect(await build().next(), isNull);
  });

  test('only the last 100 seen ids are kept', () async {
    final coordinator = build();
    for (var i = 0; i < 110; i++) {
      await coordinator.markShown(announcement('id$i'));
    }
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getStringList(AnnouncementCoordinator.seenKey)!;
    expect(seen.length, 100);
    expect(seen.last, 'id109');
    expect(seen.contains('id0'), isFalse);
  });

  bellTests();
}

void bellTests() {
  late int calls;
  late List<AppAnnouncement> answer;
  late DateTime clock;

  AnnouncementCoordinator build() => AnnouncementCoordinator(
    fetch: (platform, version) async {
      calls++;
      return answer;
    },
    platform: () => 'ios',
    version: () async => '1.0.0',
    now: () => clock,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await RuntimeFlags.set(RuntimeFlags.announcements, true);
    calls = 0;
    answer = [announcement('a'), announcement('b')];
    clock = DateTime(2026, 10, 20, 12);
  });

  group('the bell list', () {
    test('the page asks once, and the answer is the list; both are unseen until the page is open', () async {
      final coordinator = build();
      await coordinator.refreshList();
      expect(coordinator.active.value.map((a) => a.id), ['a', 'b']);
      expect(coordinator.unseen.value, 2);
      expect(calls, 1);
    });

    test('opening the page marks them seen, for good', () async {
      final coordinator = build();
      await coordinator.refreshList();
      await coordinator.markBellSeen();
      expect(coordinator.unseen.value, 0);

      final later = build();
      await later.refreshList();
      expect(later.unseen.value, 0, reason: 'seen in the bell stays seen after a restart');
      answer = [announcement('a'), announcement('b'), announcement('c')];
      clock = clock.add(const Duration(hours: 1));
      await later.refreshList();
      expect(later.unseen.value, 1, reason: 'only the new one is unseen');
    });

    test('the list is reused for a minute, then asked again', () async {
      final coordinator = build();
      await coordinator.refreshList();
      clock = clock.add(const Duration(seconds: 30));
      await coordinator.refreshList();
      expect(calls, 1);
      clock = clock.add(const Duration(seconds: 40));
      await coordinator.refreshList();
      expect(calls, 2);
    });

    test('the alert check feeds the same list, so the page needs no second request', () async {
      final coordinator = build();
      await coordinator.next();
      expect(coordinator.active.value.length, 2);
      await coordinator.refreshList();
      expect(calls, 1);
    });

    test('closing one in the bell hides it there for good and lowers the count', () async {
      final coordinator = build();
      await coordinator.refreshList();
      expect(coordinator.unseen.value, 2);
      await coordinator.dismissFromBell('a');
      expect(coordinator.bell.value.map((a) => a.id), ['b']);
      expect(coordinator.active.value.length, 2, reason: 'the alert logic still knows both');
      expect(coordinator.unseen.value, 1);

      final afterRestart = build();
      await afterRestart.refreshList();
      expect(afterRestart.bell.value.map((a) => a.id), ['b']);
      expect(afterRestart.unseen.value, 1);
    });

    test('a republished announcement comes back to the bell and the badge, even after it was seen and closed', () async {
      final coordinator = build();
      await coordinator.refreshList();
      await coordinator.markBellSeen();
      await coordinator.dismissFromBell('a');
      expect(coordinator.bell.value.map((a) => a.key), ['b']);

      answer = [announcement('a', revision: 2), announcement('b')];
      clock = clock.add(const Duration(minutes: 5));
      await coordinator.refreshList();
      expect(coordinator.bell.value.map((a) => a.key), ['a#2', 'b']);
      expect(coordinator.unseen.value, 1, reason: 'only the republished one is unseen');
    });

    test('an ended announcement leaves the list and the count', () async {
      final coordinator = build();
      await coordinator.refreshList();
      answer = [announcement('a')];
      clock = clock.add(const Duration(minutes: 5));
      await coordinator.refreshList();
      expect(coordinator.active.value.map((a) => a.id), ['a']);
      expect(coordinator.unseen.value, 1);
    });

    test('the flag turns the list off too, and a failing request keeps the old list', () async {
      final coordinator = build();
      await coordinator.refreshList();
      await RuntimeFlags.set(RuntimeFlags.announcements, false);
      clock = clock.add(const Duration(minutes: 5));
      await coordinator.refreshList();
      expect(calls, 1);

      await RuntimeFlags.set(RuntimeFlags.announcements, true);
      final failing = AnnouncementCoordinator(
        fetch: (_, _) async => throw Exception('offline'),
        platform: () => 'ios',
        version: () async => '1.0.0',
        now: () => clock,
      );
      await failing.refreshList();
      expect(failing.active.value, isEmpty);
    });
  });
}
