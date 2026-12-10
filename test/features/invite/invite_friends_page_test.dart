import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/config/runtime_flags.dart';
import 'package:veryfyd/data/models/invitation_models.dart';
import 'package:veryfyd/data/repositories/invitation_repository.dart';
import 'package:veryfyd/features/invite/pages/invite_friends_page.dart';
import 'package:veryfyd/features/invite/widgets/invite_status_badge.dart';
import 'package:veryfyd/features/invite/widgets/invited_user_details_sheet.dart';

class MockInvitationRepository extends Mock implements InvitationRepository {}

class MockApiClient extends Mock implements ApiClient {}

const invitation = MyInvitation(
  token: 'VFYD7K2Q',
  url: 'https://dev.veryfyd.com/signup?invite=VFYD7K2Q',
  usesCount: 3,
  inviteLimit: 7,
  remaining: 4,
);

InvitedUser invitedUser(
  String id,
  String firstName, {
  InviteStatus status = InviteStatus.pending,
  bool canRevoke = true,
  int level = 1,
  int daysAgo = 3,
  DateTime? revokedAt,
  String? profilePic,
}) {
  return InvitedUser(
    id: id,
    inviteeUserId: 'user-$id',
    firstName: firstName,
    lastName: 'Santos',
    level: level,
    status: status,
    usedAt: DateTime.now().subtract(Duration(days: daysAgo, hours: 1)),
    revokedAt: revokedAt,
    canRevoke: canRevoke,
    profilePic: profilePic,
  );
}

void main() {
  late MockInvitationRepository repo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    RuntimeFlags.resetForTesting();
    repo = MockInvitationRepository();
    when(() => repo.getMyInvitation()).thenAnswer((_) async => invitation);
    when(() => repo.getInvitedUsers()).thenAnswer((_) async => <InvitedUser>[]);
  });

  tearDown(RuntimeFlags.resetForTesting);

  Future<void> pump(WidgetTester tester) async {
    // Tall enough that every card is on screen and can be tapped.
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: InviteFriendsPage(repository: repo)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openMenu(WidgetTester tester, String useId) async {
    await tester.tap(find.byKey(ValueKey('invited-user-menu-$useId')));
    await tester.pumpAndSettle();
  }

  group('code, QR and counters', () {
    testWidgets('loaded state shows the code, a QR, and the counters', (tester) async {
      await pump(tester);

      expect(find.text('VFYD7K2Q'), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.text('Invite Limit'), findsOneWidget);
      expect(find.text('Used'), findsOneWidget);
      expect(find.text('Remaining'), findsOneWidget);
      expect(find.text('7'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);

      final share = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Share'),
      );
      expect(share.onPressed, isNotNull);
    });

    testWidgets('remaining 0 shows the used-up message and disables Share', (tester) async {
      when(() => repo.getMyInvitation()).thenAnswer(
        (_) async => const MyInvitation(
          token: 'VFYD7K2Q',
          url: 'https://dev.veryfyd.com/signup?invite=VFYD7K2Q',
          usesCount: 7,
          inviteLimit: 7,
          remaining: 0,
        ),
      );

      await pump(tester);

      expect(find.text('All invitations have been used.'), findsOneWidget);
      final share = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Share'),
      );
      expect(share.onPressed, isNull);
    });

    testWidgets('error state offers Retry, and Retry loads the screen', (tester) async {
      when(() => repo.getMyInvitation()).thenAnswer((_) async => throw Exception('boom'));

      await pump(tester);

      expect(find.text('Retry'), findsOneWidget);
      expect(find.byType(QrImageView), findsNothing);

      when(() => repo.getMyInvitation()).thenAnswer((_) async => invitation);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.byType(QrImageView), findsOneWidget);
    });

    testWidgets('Copy puts the code on the clipboard and says so', (tester) async {
      // The platform clipboard is mocked: the real one hangs a widget test.
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
          (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      await pump(tester);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Copy'));
      await tester.pump();
      await tester.pump();

      expect(copied, ['VFYD7K2Q']);
      expect(find.text('Invitation code copied.'), findsOneWidget);
    });
  });

  group('invited users list', () {
    testWidgets('shows each user with status, date consumed, total days and the count',
        (tester) async {
      when(() => repo.getInvitedUsers()).thenAnswer(
        (_) async => [
          invitedUser('1', 'Maria', status: InviteStatus.confirmed, daysAgo: 3),
          invitedUser('2', 'John', status: InviteStatus.pending, daysAgo: 5),
          invitedUser('3', 'Alex', status: InviteStatus.revoked, daysAgo: 9, canRevoke: false),
        ],
      );

      await pump(tester);

      expect(find.text('Invited Users'), findsOneWidget);
      expect(find.text('3 of 7 used'), findsOneWidget);
      expect(find.text('Maria Santos'), findsOneWidget);
      expect(find.text('John Santos'), findsOneWidget);
      expect(find.text('Alex Santos'), findsOneWidget);
      expect(find.text('Confirmed'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      expect(find.text('Revoked'), findsOneWidget);
      expect(find.text('Total days: 3'), findsOneWidget);
      expect(find.text('Total days: 5'), findsOneWidget);
      expect(find.text('Total days: 9'), findsOneWidget);
      expect(find.textContaining('Consumed: '), findsNWidgets(3));
      expect(
        tester.widgetList<InviteStatusBadge>(find.byType(InviteStatusBadge)).map((b) => b.status),
        [InviteStatus.confirmed, InviteStatus.pending, InviteStatus.revoked],
      );
    });

    testWidgets('says so when nobody has used the invitation', (tester) async {
      await pump(tester);

      expect(find.text('No one has used your invitation yet.'), findsOneWidget);
    });

    testWidgets('a failed list leaves the QR usable and offers its own Retry', (tester) async {
      when(() => repo.getInvitedUsers()).thenAnswer((_) async => throw Exception('boom'));

      await pump(tester);

      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.text('VFYD7K2Q'), findsOneWidget);
      expect(find.text('Unable to load invited users.'), findsOneWidget);

      when(() => repo.getInvitedUsers()).thenAnswer((_) async => [invitedUser('1', 'Maria')]);
      await tester.tap(find.byKey(const ValueKey('invited-users-retry')));
      await tester.pumpAndSettle();

      expect(find.text('Maria Santos'), findsOneWidget);
      expect(find.text('Unable to load invited users.'), findsNothing);
    });

    testWidgets('a new invitee at the top keeps the cards already on screen', (tester) async {
      var users = [invitedUser('1', 'Maria')];
      when(() => repo.getInvitedUsers()).thenAnswer((_) async => users);
      await pump(tester);
      final before = tester.element(find.byKey(const ValueKey('invited-user-menu-1')));

      users = [invitedUser('2', 'John'), invitedUser('1', 'Maria')];
      await tester.pump(InviteFriendsPage.refreshInterval);
      await tester.pump();

      expect(find.text('John Santos'), findsOneWidget);
      expect(tester.element(find.byKey(const ValueKey('invited-user-menu-1'))), same(before));
    });

    testWidgets('a backend that sends no ids still lists every invitee', (tester) async {
      when(() => repo.getInvitedUsers()).thenAnswer(
        (_) async => [
          InvitedUser.fromJson({
            'invitee_user_id': 'u1',
            'used_at': '2026-10-08T03:00:00+00:00',
            'first_name': 'Maria',
            'last_name': 'Santos',
          }),
          InvitedUser.fromJson({
            'invitee_user_id': 'u2',
            'used_at': '2026-10-07T03:00:00+00:00',
            'first_name': 'John',
            'last_name': 'Santos',
          }),
        ],
      );

      await pump(tester);

      expect(find.text('Maria Santos'), findsOneWidget);
      expect(find.text('John Santos'), findsOneWidget);
      expect(tester.takeException(), isNull);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byIcon(Icons.more_vert).at(i));
        await tester.pumpAndSettle();
        expect(find.text('View Details'), findsOneWidget);
        expect(find.text('Revoke Invite'), findsNothing);
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
      }
    });
  });

  group('action menu and details', () {
    testWidgets('Revoke Invite is offered only when the server allows it', (tester) async {
      when(() => repo.getInvitedUsers()).thenAnswer(
        (_) async => [
          invitedUser('1', 'Maria'),
          invitedUser('2', 'John', level: 2, canRevoke: false),
        ],
      );
      await pump(tester);

      await openMenu(tester, '1');
      expect(find.text('View Details'), findsOneWidget);
      expect(find.text('Revoke Invite'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      await openMenu(tester, '2');
      expect(find.text('View Details'), findsOneWidget);
      expect(find.text('Revoke Invite'), findsNothing);
    });

    testWidgets('View Details shows the invitation details', (tester) async {
      when(() => repo.getInvitedUsers()).thenAnswer(
        (_) async => [
          invitedUser(
            '3',
            'Alex',
            status: InviteStatus.revoked,
            level: 1,
            daysAgo: 9,
            canRevoke: false,
            revokedAt: DateTime.now(),
          ),
        ],
      );
      await pump(tester);

      await openMenu(tester, '3');
      await tester.tap(find.text('View Details'));
      await tester.pumpAndSettle();

      expect(find.text('Invitation Details'), findsOneWidget);
      for (final label in [
        'First Name',
        'Last Name',
        'Verification Level',
        'Status',
        'Date Consumed',
        'Total Days',
        'Date Revoked',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text('Alex'), findsOneWidget);
      expect(find.text('Santos'), findsOneWidget);
      expect(find.text('Level 1'), findsOneWidget);
      expect(find.text('9'), findsOneWidget);
    });

    testWidgets('details of a user who is not revoked have no Date Revoked', (tester) async {
      when(() => repo.getInvitedUsers()).thenAnswer((_) async => [invitedUser('1', 'Maria')]);
      await pump(tester);

      await tester.tap(find.text('Maria Santos'));
      await tester.pumpAndSettle();

      expect(find.text('Invitation Details'), findsOneWidget);
      expect(find.text('Date Revoked'), findsNothing);
    });

    // The default test font is far wider than the real one, so these tests
    // load the Roboto that ships with the Flutter SDK.
    Future<void> loadRoboto() async {
      final dir = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
      final loader = FontLoader('Roboto');
      for (final file in ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']) {
        final bytes = File('$dir/$file').readAsBytesSync();
        loader.addFont(Future.value(ByteData.view(bytes.buffer)));
      }
      await loader.load();
    }

    // A revoked user shows all seven rows; the names are the longest the
    // backend accepts (50 letters each). A RenderFlex overflow fails the test.
    // The sheet is opened on its own: at 320 px the page's counters row is
    // wider than the screen, which is not what is tested here.
    Future<void> openDetailsOfLongNamedUser(WidgetTester tester, Size size) async {
      await loadRoboto();
      final name = 'Abcdefghij' * 5;
      final user = InvitedUser(
        id: '3',
        inviteeUserId: 'user-3',
        firstName: name,
        lastName: name,
        level: 1,
        status: InviteStatus.revoked,
        usedAt: DateTime.now().subtract(const Duration(days: 9)),
        revokedAt: DateTime.now(),
        canRevoke: false,
      );
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showInvitedUserDetails(context, user, DateTime.now()),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Invitation Details'), findsOneWidget);
      await tester.ensureVisible(find.text('Date Revoked'));
      await tester.pumpAndSettle();
      final rect = tester.getRect(find.text('Date Revoked'));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(size.height));
    }

    testWidgets('details with very long names fit a 320 x 568 screen', (tester) async {
      await openDetailsOfLongNamedUser(tester, const Size(320, 568));
    });

    testWidgets('details with very long names fit at text scale 2.0', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await openDetailsOfLongNamedUser(tester, const Size(360, 800));
    });

    testWidgets('details with very long names fit 320 x 568 at text scale 2.0', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await openDetailsOfLongNamedUser(tester, const Size(320, 568));
      expect(tester.takeException(), isNull);
    });
  });

  group('revoke', () {
    Future<void> chooseRevoke(WidgetTester tester) async {
      await openMenu(tester, '1');
      await tester.tap(find.text('Revoke Invite'));
      await tester.pumpAndSettle();
    }

    testWidgets('confirming revokes, says so and reloads', (tester) async {
      var revoked = false;
      when(() => repo.getInvitedUsers()).thenAnswer(
        (_) async => [
          revoked
              ? invitedUser('1', 'Maria', status: InviteStatus.revoked, canRevoke: false)
              : invitedUser('1', 'Maria'),
        ],
      );
      when(() => repo.revokeInvite('1')).thenAnswer((_) async {
        revoked = true;
        return invitedUser('1', 'Maria', status: InviteStatus.revoked, canRevoke: false);
      });
      await pump(tester);

      await chooseRevoke(tester);
      expect(find.text('Revoke invite?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Revoke'));
      await tester.pumpAndSettle();

      verify(() => repo.revokeInvite('1')).called(1);
      expect(find.text('Invitation revoked.'), findsOneWidget);
      expect(find.text('Revoked'), findsOneWidget);
      verify(() => repo.getInvitedUsers()).called(2);
      verify(() => repo.getMyInvitation()).called(2);
    });

    testWidgets('cancelling does nothing', (tester) async {
      when(() => repo.getInvitedUsers()).thenAnswer((_) async => [invitedUser('1', 'Maria')]);
      await pump(tester);

      await chooseRevoke(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();

      verifyNever(() => repo.revokeInvite(any()));
      verify(() => repo.getInvitedUsers()).called(1);
    });

    testWidgets('a refused revoke explains why and reloads', (tester) async {
      when(() => repo.getInvitedUsers()).thenAnswer((_) async => [invitedUser('1', 'Maria')]);
      when(() => repo.revokeInvite('1')).thenThrow(const InviteNotRevocableException());
      await pump(tester);

      await chooseRevoke(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Revoke'));
      await tester.pumpAndSettle();

      expect(find.text('This invitation can no longer be revoked.'), findsOneWidget);
      verify(() => repo.getInvitedUsers()).called(2);
    });

    testWidgets('any other failure shows an error and leaves the list alone', (tester) async {
      when(() => repo.getInvitedUsers()).thenAnswer((_) async => [invitedUser('1', 'Maria')]);
      when(() => repo.revokeInvite('1')).thenThrow(Exception('offline'));
      await pump(tester);

      await chooseRevoke(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Revoke'));
      await tester.pumpAndSettle();

      expect(find.text('Unable to revoke the invitation. Please try again.'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      verify(() => repo.getInvitedUsers()).called(1);
    });

    testWidgets('a second revoke is not started while the first is in flight', (tester) async {
      final post = Completer<InvitedUser>();
      when(() => repo.getInvitedUsers()).thenAnswer((_) async => [invitedUser('1', 'Maria')]);
      when(() => repo.revokeInvite('1')).thenAnswer((_) => post.future);
      await pump(tester);

      await chooseRevoke(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Revoke'));
      await tester.pumpAndSettle();
      verify(() => repo.revokeInvite('1')).called(1);

      await chooseRevoke(tester);

      expect(find.text('Revoke invite?'), findsNothing);
      verifyNever(() => repo.revokeInvite(any()));

      post.complete(invitedUser('1', 'Maria', status: InviteStatus.revoked, canRevoke: false));
      await tester.pumpAndSettle();
    });

    testWidgets('the server answer shows at once, even when the reload fails', (tester) async {
      var online = true;
      when(() => repo.getMyInvitation()).thenAnswer((_) async {
        if (!online) throw Exception('offline');
        return invitation;
      });
      when(() => repo.getInvitedUsers()).thenAnswer((_) async {
        if (!online) throw Exception('offline');
        return [invitedUser('1', 'Maria')];
      });
      when(() => repo.revokeInvite('1')).thenAnswer((_) async {
        online = false;
        return invitedUser('1', 'Maria', status: InviteStatus.revoked, canRevoke: false);
      });
      await pump(tester);

      await chooseRevoke(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Revoke'));
      await tester.pumpAndSettle();

      expect(find.text('Invitation revoked.'), findsOneWidget);
      expect(find.text('Revoked'), findsOneWidget);
      expect(find.text('Pending'), findsNothing);
      await openMenu(tester, '1');
      expect(find.text('View Details'), findsOneWidget);
      expect(find.text('Revoke Invite'), findsNothing);
    });

    testWidgets('the poll waits while a revoke is in flight', (tester) async {
      final post = Completer<InvitedUser>();
      when(() => repo.getInvitedUsers()).thenAnswer((_) async => [invitedUser('1', 'Maria')]);
      when(() => repo.revokeInvite('1')).thenAnswer((_) => post.future);
      await pump(tester);
      verify(() => repo.getMyInvitation()).called(1);
      verify(() => repo.getInvitedUsers()).called(1);

      await chooseRevoke(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Revoke'));
      await tester.pumpAndSettle();
      await tester.pump(InviteFriendsPage.refreshInterval);
      verifyNever(() => repo.getMyInvitation());
      verifyNever(() => repo.getInvitedUsers());

      post.complete(invitedUser('1', 'Maria', status: InviteStatus.revoked, canRevoke: false));
      // One pump delivers the response, the next one draws it.
      await tester.pump();
      await tester.pump();
      verify(() => repo.getMyInvitation()).called(1);
      verify(() => repo.getInvitedUsers()).called(1);
    });

    testWidgets('nothing is requested after the screen was left', (tester) async {
      final post = Completer<InvitedUser>();
      when(() => repo.getInvitedUsers()).thenAnswer((_) async => [invitedUser('1', 'Maria')]);
      when(() => repo.revokeInvite('1')).thenAnswer((_) => post.future);
      await pump(tester);

      await chooseRevoke(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Revoke'));
      await tester.pumpAndSettle();

      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      post.complete(invitedUser('1', 'Maria', status: InviteStatus.revoked, canRevoke: false));
      await tester.pump();
      await tester.pump();

      verify(() => repo.getMyInvitation()).called(1);
      verify(() => repo.getInvitedUsers()).called(1);
    });
  });

  // The request budget for this screen: one of each call per open, and one of
  // each per 30 seconds while it is open in the foreground.
  group('refresh', () {
    void expectCalls(int count) {
      verify(() => repo.getMyInvitation()).called(count);
      verify(() => repo.getInvitedUsers()).called(count);
    }

    testWidgets('one request of each on open, then one of each every 30 seconds',
        (tester) async {
      await pump(tester);
      expectCalls(1);

      await tester.pump(InviteFriendsPage.refreshInterval - const Duration(seconds: 1));
      verifyNever(() => repo.getInvitedUsers());

      await tester.pump(const Duration(seconds: 1));
      expectCalls(1);

      await tester.pump(InviteFriendsPage.refreshInterval);
      expectCalls(1);
    });

    testWidgets('a status change on the server appears without any user action',
        (tester) async {
      var status = InviteStatus.pending;
      when(() => repo.getInvitedUsers())
          .thenAnswer((_) async => [invitedUser('1', 'Maria', status: status)]);
      await pump(tester);
      expect(find.text('Pending'), findsOneWidget);

      status = InviteStatus.confirmed;
      await tester.pump(InviteFriendsPage.refreshInterval);
      await tester.pump();

      expect(find.text('Confirmed'), findsOneWidget);
    });

    testWidgets('the runtime flag turns the timer off', (tester) async {
      await RuntimeFlags.set(RuntimeFlags.invitedUsersPoll, false);
      await pump(tester);
      expectCalls(1);

      await tester.pump(InviteFriendsPage.refreshInterval * 3);

      verifyNever(() => repo.getInvitedUsers());
      verifyNever(() => repo.getMyInvitation());
    });

    testWidgets('turning the flag off stops an open screen, and on again resumes it',
        (tester) async {
      await pump(tester);
      expectCalls(1);

      await RuntimeFlags.set(RuntimeFlags.invitedUsersPoll, false);
      await tester.pump(InviteFriendsPage.refreshInterval * 3);
      verifyNever(() => repo.getInvitedUsers());
      verifyNever(() => repo.getMyInvitation());

      await RuntimeFlags.set(RuntimeFlags.invitedUsersPoll, true);
      await tester.pump(InviteFriendsPage.refreshInterval);
      expectCalls(1);
    });

    testWidgets('no requests in the background, and a reload on return', (tester) async {
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
      );
      await pump(tester);
      expectCalls(1);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(InviteFriendsPage.refreshInterval * 3);
      verifyNever(() => repo.getInvitedUsers());

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expectCalls(1);

      await tester.pump(InviteFriendsPage.refreshInterval);
      expectCalls(1);
    });

    testWidgets('leaving the screen stops the timer', (tester) async {
      await pump(tester);
      expectCalls(1);

      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump(InviteFriendsPage.refreshInterval * 3);

      verifyNever(() => repo.getInvitedUsers());
    });

    testWidgets('a failed reload keeps what is on screen', (tester) async {
      when(() => repo.getInvitedUsers()).thenAnswer((_) async => [invitedUser('1', 'Maria')]);
      await pump(tester);

      when(() => repo.getMyInvitation()).thenAnswer((_) async => throw Exception('offline'));
      when(() => repo.getInvitedUsers()).thenAnswer((_) async => throw Exception('offline'));
      await tester.pump(InviteFriendsPage.refreshInterval);
      await tester.pump();

      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.text('Maria Santos'), findsOneWidget);
      expect(find.text('Unable to load invited users.'), findsNothing);
    });

    testWidgets('a slow older response does not replace a newer one', (tester) async {
      final slow = Completer<List<InvitedUser>>();
      var call = 0;
      when(() => repo.getInvitedUsers()).thenAnswer((_) {
        call += 1;
        if (call == 2) return slow.future;
        return Future.value([
          invitedUser('1', 'Maria',
              status: call == 1 ? InviteStatus.pending : InviteStatus.revoked),
        ]);
      });
      await pump(tester);

      await tester.pump(InviteFriendsPage.refreshInterval);
      await tester.pump(InviteFriendsPage.refreshInterval);
      await tester.pump();
      expect(find.text('Revoked'), findsOneWidget);

      slow.complete([invitedUser('1', 'Maria', status: InviteStatus.pending)]);
      // One pump delivers the response, the next one draws it.
      await tester.pump();
      await tester.pump();

      expect(find.text('Revoked'), findsOneWidget);
      expect(find.text('Pending'), findsNothing);
    });

    testWidgets('no requests while another route covers the page', (tester) async {
      await pump(tester);
      expectCalls(1);

      final navigator = Navigator.of(tester.element(find.byType(InviteFriendsPage)));
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('on top'))),
      );
      await tester.pumpAndSettle();
      await tester.pump(InviteFriendsPage.refreshInterval * 3);
      verifyNever(() => repo.getInvitedUsers());
      verifyNever(() => repo.getMyInvitation());

      navigator.pop();
      await tester.pumpAndSettle();
      await tester.pump(InviteFriendsPage.refreshInterval);
      expectCalls(1);
    });

    testWidgets('avatar lookups: one per card with a picture, none again on reloads',
        (tester) async {
      final api = MockApiClient();
      var lookups = 0;
      when(() => api.get(any(), queryParameters: any(named: 'queryParameters'))).thenAnswer((call) {
        lookups += 1;
        return Future.value(
          Response(
            requestOptions: RequestOptions(path: call.positionalArguments.first as String),
            statusCode: 200,
            data: <String, dynamic>{'image_url': ''},
          ),
        );
      });
      GetIt.instance.registerSingleton<ApiClient>(api);
      addTearDown(() => GetIt.instance.unregister<ApiClient>());
      when(() => repo.getInvitedUsers()).thenAnswer(
        (_) async => [
          invitedUser('1', 'Maria', profilePic: 'file-1'),
          invitedUser('2', 'John', profilePic: 'file-2'),
          invitedUser('3', 'Alex'),
        ],
      );

      await pump(tester);
      expect(lookups, 2);

      await tester.pump(InviteFriendsPage.refreshInterval);
      await tester.pump(InviteFriendsPage.refreshInterval);
      await tester.pump();

      expectCalls(3);
      expect(lookups, 2);
    });

    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.detached,
    ]) {
      testWidgets('no requests while the app is ${state.name}', (tester) async {
        addTearDown(
          () => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
        );
        await pump(tester);
        expectCalls(1);

        tester.binding.handleAppLifecycleStateChanged(state);
        await tester.pump(InviteFriendsPage.refreshInterval * 3);

        verifyNever(() => repo.getInvitedUsers());
        verifyNever(() => repo.getMyInvitation());
      });
    }

    testWidgets('leaving the screen while both first requests are pending is quiet',
        (tester) async {
      final invitationResponse = Completer<MyInvitation>();
      final usersResponse = Completer<List<InvitedUser>>();
      when(() => repo.getMyInvitation()).thenAnswer((_) => invitationResponse.future);
      when(() => repo.getInvitedUsers()).thenAnswer((_) => usersResponse.future);
      await tester.pumpWidget(MaterialApp(home: InviteFriendsPage(repository: repo)));
      await tester.pump();

      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      invitationResponse.complete(invitation);
      usersResponse.completeError(Exception('late failure'));
      await tester.pump();
      await tester.pump(InviteFriendsPage.refreshInterval * 3);

      expect(tester.takeException(), isNull);
      expectCalls(1);
    });

    testWidgets('a failed pull-to-refresh keeps the screen and finishes', (tester) async {
      when(() => repo.getInvitedUsers()).thenAnswer((_) async => [invitedUser('1', 'Maria')]);
      await pump(tester);
      expectCalls(1);

      when(() => repo.getMyInvitation()).thenAnswer((_) async => throw Exception('offline'));
      when(() => repo.getInvitedUsers()).thenAnswer((_) async => throw Exception('offline'));
      await tester.fling(find.byType(QrImageView), const Offset(0, 400), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));

      expectCalls(1);
      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.text('VFYD7K2Q'), findsOneWidget);
      expect(find.text('Maria Santos'), findsOneWidget);
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      expect(find.text('Retry'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('generate new code', () {
    const newInvitation = MyInvitation(
      token: 'K8MZPL7FQ2XD',
      url: 'https://dev.veryfyd.com/signup?invite=K8MZPL7FQ2XD',
      usesCount: 3,
      inviteLimit: 7,
      remaining: 4,
    );

    Finder qrFor(MyInvitation inv) => find.byKey(ValueKey('invite-friends-qr-${inv.url}'));

    Future<void> chooseGenerate(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(OutlinedButton, 'Generate New Code'));
      await tester.pumpAndSettle();
    }

    Future<void> confirmGenerate(WidgetTester tester) async {
      await chooseGenerate(tester);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Generate'));
      await tester.pumpAndSettle();
    }

    testWidgets('confirming shows the new code and QR, says so, and Copy uses it',
        (tester) async {
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
          (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      when(() => repo.getInvitedUsers()).thenAnswer((_) async => [invitedUser('1', 'Maria')]);
      when(() => repo.regenerateInvitation()).thenAnswer((_) async => newInvitation);
      await pump(tester);
      expect(qrFor(invitation), findsOneWidget);

      await confirmGenerate(tester);

      verify(() => repo.regenerateInvitation()).called(1);
      expect(find.text('New invite code generated successfully!'), findsOneWidget);
      expect(find.text('K8MZPL7FQ2XD'), findsOneWidget);
      expect(find.text('VFYD7K2Q'), findsNothing);
      expect(qrFor(newInvitation), findsOneWidget);
      expect(qrFor(invitation), findsNothing);
      expect(find.text('7'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(find.text('Maria Santos'), findsOneWidget);
      // One POST and nothing else: the counters and the list come back unchanged.
      verify(() => repo.getMyInvitation()).called(1);
      verify(() => repo.getInvitedUsers()).called(1);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Copy'));
      await tester.pump();
      await tester.pump();
      expect(copied, ['K8MZPL7FQ2XD']);
    });

    testWidgets('the dialog says the old code stops working, and Cancel sends nothing',
        (tester) async {
      await pump(tester);

      await chooseGenerate(tester);
      expect(find.text('Generate New Invite Code?'), findsOneWidget);
      expect(
        find.text('Your current invite code will become invalid and cannot be used by new '
            'users. Existing invited users will not be affected.'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();

      verifyNever(() => repo.regenerateInvitation());
      expect(find.text('VFYD7K2Q'), findsOneWidget);
    });

    testWidgets('closing the dialog without choosing sends nothing', (tester) async {
      await pump(tester);

      await chooseGenerate(tester);
      expect(find.text('Generate New Invite Code?'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      expect(find.text('Generate New Invite Code?'), findsNothing);
      verifyNever(() => repo.regenerateInvitation());
      expect(find.text('VFYD7K2Q'), findsOneWidget);
    });

    testWidgets('a failure keeps the current code and says so', (tester) async {
      when(() => repo.regenerateInvitation()).thenAnswer((_) async => throw Exception('boom'));
      await pump(tester);
      verify(() => repo.getMyInvitation()).called(1);

      await confirmGenerate(tester);

      expect(find.text('Unable to generate a new code. Please try again.'), findsOneWidget);
      // One reload to show what the server kept, and nothing else.
      verify(() => repo.getMyInvitation()).called(1);
      verify(() => repo.getInvitedUsers()).called(1);
      expect(find.text('VFYD7K2Q'), findsOneWidget);
      expect(qrFor(invitation), findsOneWidget);
      final button = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Generate New Code'),
      );
      expect(button.onPressed, isNotNull);
    });

    testWidgets('a reload sent before the new code cannot replace it', (tester) async {
      final slow = Completer<MyInvitation>();
      var call = 0;
      when(() => repo.getMyInvitation()).thenAnswer((_) {
        call += 1;
        return call == 2 ? slow.future : Future.value(invitation);
      });
      when(() => repo.regenerateInvitation()).thenAnswer((_) async => newInvitation);
      await pump(tester);
      await tester.pump(InviteFriendsPage.refreshInterval);
      expect(call, 2);

      await confirmGenerate(tester);
      expect(find.text('K8MZPL7FQ2XD'), findsOneWidget);

      // A code this screen never replaced (say, one made on another device and
      // since replaced again): only the request number can tell it is stale.
      slow.complete(const MyInvitation(
        token: 'OTHERDEVICE1',
        url: 'https://dev.veryfyd.com/signup?invite=OTHERDEVICE1',
        usesCount: 3,
        inviteLimit: 7,
        remaining: 4,
      ));
      // One pump delivers the response, the next one draws it.
      await tester.pump();
      await tester.pump();

      expect(find.text('K8MZPL7FQ2XD'), findsOneWidget);
      expect(find.text('OTHERDEVICE1'), findsNothing);
    });

    testWidgets('a failure the server did commit (a lost answer) shows the new code',
        (tester) async {
      var committed = false;
      when(() => repo.getMyInvitation())
          .thenAnswer((_) async => committed ? newInvitation : invitation);
      when(() => repo.regenerateInvitation()).thenAnswer((_) async {
        committed = true;
        throw Exception('receive timeout');
      });
      await pump(tester);

      await confirmGenerate(tester);

      expect(find.text('Unable to generate a new code. Please try again.'), findsOneWidget);
      expect(find.text('K8MZPL7FQ2XD'), findsOneWidget);
      expect(find.text('VFYD7K2Q'), findsNothing);
    });

    testWidgets('a reload that joins a request sent before the new code keeps the new one',
        (tester) async {
      // ApiClient shares identical in-flight GETs, so a reload asked for after
      // the new code arrived can still get an answer read before it existed.
      final shared = Completer<MyInvitation>();
      var call = 0;
      when(() => repo.getMyInvitation()).thenAnswer((_) {
        call += 1;
        return call == 1 ? Future.value(invitation) : shared.future;
      });
      when(() => repo.regenerateInvitation()).thenAnswer((_) async => newInvitation);
      await pump(tester);
      await tester.pump(InviteFriendsPage.refreshInterval);

      await confirmGenerate(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(call, 3);

      shared.complete(invitation);
      // One pump delivers the response, the next one draws it.
      await tester.pump();
      await tester.pump();

      expect(find.text('K8MZPL7FQ2XD'), findsOneWidget);
      expect(find.text('VFYD7K2Q'), findsNothing);
    });

    testWidgets('Share sends the new link', (tester) async {
      final shared = <Object?>[];
      const channel = MethodChannel('dev.fluttercommunity.plus/share');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        shared.add(call.arguments);
        return 'dev.fluttercommunity.plus/share/unavailable';
      });
      addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
      when(() => repo.regenerateInvitation()).thenAnswer((_) async => newInvitation);
      await pump(tester);
      await confirmGenerate(tester);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Share'));
      await tester.pump();

      expect(shared, hasLength(1));
      expect('${shared.single}', contains('https://dev.veryfyd.com/signup?invite=K8MZPL7FQ2XD'));
      expect('${shared.single}', isNot(contains('VFYD7K2Q')));
    });

    testWidgets('while generating, the button is off and the poll waits', (tester) async {
      final post = Completer<MyInvitation>();
      when(() => repo.regenerateInvitation()).thenAnswer((_) => post.future);
      await pump(tester);
      verify(() => repo.getMyInvitation()).called(1);
      verify(() => repo.getInvitedUsers()).called(1);

      await confirmGenerate(tester);
      final button = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Generate New Code'),
      );
      expect(button.onPressed, isNull);
      await tester.pump(InviteFriendsPage.refreshInterval);
      verifyNever(() => repo.getMyInvitation());
      verifyNever(() => repo.getInvitedUsers());

      post.complete(newInvitation);
      await tester.pump();
      await tester.pump();
      expect(find.text('K8MZPL7FQ2XD'), findsOneWidget);
      verify(() => repo.regenerateInvitation()).called(1);
      final after = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Generate New Code'),
      );
      expect(after.onPressed, isNotNull);
    });

    testWidgets('is offered when every invitation has been used', (tester) async {
      when(() => repo.getMyInvitation()).thenAnswer(
        (_) async => const MyInvitation(
          token: 'VFYD7K2Q',
          url: 'https://dev.veryfyd.com/signup?invite=VFYD7K2Q',
          usesCount: 7,
          inviteLimit: 7,
          remaining: 0,
        ),
      );
      await pump(tester);

      final button = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Generate New Code'),
      );
      expect(button.onPressed, isNotNull);
    });

    testWidgets('a result that arrives after the screen was left is dropped quietly',
        (tester) async {
      final post = Completer<MyInvitation>();
      when(() => repo.regenerateInvitation()).thenAnswer((_) => post.future);
      await pump(tester);
      await confirmGenerate(tester);

      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      post.complete(newInvitation);
      await tester.pump();

      expect(tester.takeException(), isNull);
    });
  });
}
