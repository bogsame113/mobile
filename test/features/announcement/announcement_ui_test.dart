import 'dart:async';
import 'dart:math';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/config/runtime_flags.dart';
import 'package:veryfyd/features/announcement/models/app_announcement.dart';
import 'package:veryfyd/features/announcement/pages/whats_new_page.dart';
import 'package:veryfyd/features/announcement/services/announcement_coordinator.dart';
import 'package:veryfyd/features/announcement/widgets/announcement_dialog.dart';
import 'package:veryfyd/features/announcement/widgets/announcement_host.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_event.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';

class FixedRandom implements Random {
  FixedRandom(this.value);
  final double value;
  @override
  bool nextBool() => value >= .5;
  @override
  double nextDouble() => value;
  @override
  int nextInt(int max) => (value * max).floor();
}

class MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

AppAnnouncement make({String destination = 'none', String? label, bool showOnce = true}) => AppAnnouncement(
  id: 'a1',
  title: 'Update available',
  message: 'Version 1.2.0 is out.',
  showOnce: showOnce,
  actionDestination: destination,
  actionLabel: label,
);

Future<AnnouncementChoice?> open(WidgetTester tester, AppAnnouncement a, Future<void> Function() act) async {
  AnnouncementChoice? result;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => result = await showDialog<AnnouncementChoice>(context: context, builder: (_) => AnnouncementDialog(announcement: a)),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  await act();
  await tester.pumpAndSettle();
  return result;
}

void main() {
  testWidgets('with no button the alert has "Got it" only', (tester) async {
    final result = await open(tester, make(), () async {
      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('Version 1.2.0 is out.'), findsOneWidget);
      expect(find.text('Got it'), findsOneWidget);
      expect(find.byKey(const Key('announcement_later')), findsNothing);
      await tester.tap(find.text('Got it'));
    });
    expect(result, AnnouncementChoice.dismissed);
  });

  testWidgets("the admin's button is the main one, and \"Maybe later\" dismisses", (tester) async {
    final announcement = make(destination: 'url', label: 'Update now');
    final chosen = await open(tester, announcement, () async {
      expect(find.text('Update now'), findsOneWidget);
      expect(find.text('Got it'), findsNothing);
      await tester.tap(find.byKey(const Key('announcement_primary')));
    });
    expect(chosen, AnnouncementChoice.action);

    final later = await open(tester, announcement, () async {
      await tester.tap(find.byKey(const Key('announcement_later')));
    });
    expect(later, AnnouncementChoice.dismissed);
  });

  testWidgets('the X dismisses', (tester) async {
    final result = await open(tester, make(destination: 'url', label: 'Update now'), () async {
      await tester.tap(find.byKey(const Key('announcement_close')));
    });
    expect(result, AnnouncementChoice.dismissed);
  });

  testWidgets("the what's new page shows the announcement", (tester) async {
    await tester.pumpWidget(MaterialApp(home: WhatsNewPage(announcement: make(destination: 'whats_new', label: 'See'))));
    expect(find.text("What's new"), findsOneWidget);
    expect(find.text('Update available'), findsOneWidget);
    expect(find.text('Version 1.2.0 is out.'), findsOneWidget);
  });

  group('AnnouncementHost', () {
    late MockAuthBloc bloc;
    late GlobalKey<NavigatorState> navigatorKey;
    var fetches = 0;
    late StreamController<Duration> live;
    var random = FixedRandom(0);
    var queue = <AppAnnouncement>[];

    AnnouncementCoordinator coordinator() => AnnouncementCoordinator(
      fetch: (_, _) async {
        fetches++;
        return queue;
      },
      platform: () => 'ios',
      version: () async => '1.0.0',
    );

    Future<void> pumpHost(WidgetTester tester, AuthState state) async {
      bloc = MockAuthBloc();
      whenListen(bloc, const Stream<AuthState>.empty(), initialState: state);
      navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        BlocProvider<AuthBloc>.value(
          value: bloc,
          child: MaterialApp(
            navigatorKey: navigatorKey,
            builder: (context, child) => AnnouncementHost(
              navigatorKey: navigatorKey,
              settleDelay: const Duration(milliseconds: 10),
              liveDelay: const Duration(milliseconds: 10),
              liveEvents: live.stream,
              random: random,
              coordinator: coordinator(),
              child: child!,
            ),
            home: const Scaffold(body: Text('home')),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
    }

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await RuntimeFlags.set(RuntimeFlags.announcements, true);
      fetches = 0;
      queue = [make()];
      live = StreamController<Duration>.broadcast();
      random = FixedRandom(0);
    });

    tearDown(() => live.close());

    testWidgets('a signed-in app shows the alert once, and dismissing it removes it', (tester) async {
      await pumpHost(tester, const AuthAuthenticatedState());
      expect(find.text('Update available'), findsOneWidget);
      expect(fetches, 1);
      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      expect(find.text('Update available'), findsNothing);
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('an announcement published while the app is open shows at once', (tester) async {
      queue = [];
      await pumpHost(tester, const AuthAuthenticatedState());
      expect(fetches, 1);
      expect(find.text('Update available'), findsNothing);

      // the admin publishes: the notification service sends the event, the app looks again (the 15-minute limit is skipped)
      queue = [make()];
      live.add(Duration.zero);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(fetches, 2);
      expect(find.text('Update available'), findsOneWidget);
    });

    testWidgets('a big crowd: the app waits a random part of the spread the server asked for before it asks', (tester) async {
      random = FixedRandom(0.5);
      queue = [];
      await pumpHost(tester, const AuthAuthenticatedState());
      expect(fetches, 1);
      queue = [make()];

      live.add(const Duration(seconds: 10));          // wait = 10 ms + half of 10 s
      await tester.pump(const Duration(seconds: 3));
      expect(fetches, 1, reason: 'not yet: it is spreading out');
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(fetches, 2);
      expect(find.text('Update available'), findsOneWidget);
    });

    testWidgets('a small crowd: no wait beyond the short settle time', (tester) async {
      random = FixedRandom(0.99);
      queue = [];
      await pumpHost(tester, const AuthAuthenticatedState());
      queue = [make()];
      live.add(Duration.zero);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(fetches, 2);
    });

    testWidgets('an event while the alert is already showing does not stack a second one', (tester) async {
      await pumpHost(tester, const AuthAuthenticatedState());
      expect(find.text('Update available'), findsOneWidget);
      live.add(Duration.zero);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(find.text('Update available'), findsOneWidget);
      expect(fetches, 1);
    });

    testWidgets('a live event while signed out asks for nothing', (tester) async {
      await pumpHost(tester, AuthUnauthenticatedState());
      live.add(Duration.zero);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(fetches, 0);
      expect(find.text('Update available'), findsNothing);
    });

    testWidgets('a signed-out app asks for nothing and shows nothing', (tester) async {
      await pumpHost(tester, AuthUnauthenticatedState());
      expect(find.text('Update available'), findsNothing);
      expect(fetches, 0);
    });
  });
}
