import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/features/connection/models/invite_link_models.dart';
import 'package:veryfyd/features/connection/pages/invite_preview_page.dart';
import 'package:veryfyd/features/connection/repositories/invite_link_repository.dart';
import 'package:veryfyd/features/group/models/group_model.dart';
import 'package:veryfyd/features/group/pages/group_detail_page.dart';
import 'package:veryfyd/features/group/repositories/group_repository.dart';
import 'package:veryfyd/shared/widgets/circular_profile_picture.dart';

class MockInviteLinkRepository extends Mock implements InviteLinkRepository {}

class MockGroupRepository extends Mock implements GroupRepository {}

/// Records the navigator transitions the page drives, so tests can assert on
/// pushReplacement / pop without mounting the (dependency-heavy) destination.
class _SpyNavigatorObserver extends NavigatorObserver {
  final List<Route<dynamic>> pushed = <Route<dynamic>>[];
  final List<Route<dynamic>> replaced = <Route<dynamic>>[];
  final List<Route<dynamic>> popped = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed.add(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (newRoute != null) replaced.add(newRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    popped.add(route);
  }
}

/// `Group` has ~12 required fields plus a required `GroupUser creator`. Kept
/// local (Q8) — promote to `test/support/` only when a second file needs it.
Group buildTestGroup({String id = 'org-1', String name = 'Test Community'}) {
  return Group(
    id: id,
    name: name,
    description: '',
    coverPhotoUrl: '',
    accessType: CommunityAccessType.public,
    createdAt: DateTime(2024, 1, 1),
    creator: const GroupUser(
      id: 'creator-1',
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
      profilePic: '',
    ),
    memberCount: 1,
    pendingJoinRequestCount: 0,
    isCreator: false,
    isJoined: true,
    isJoinRequestPending: false,
  );
}

InviteLinkPreview buildPreview({
  InviteLinkStatus status = InviteLinkStatus.usable,
  String orgId = 'org-1',
  String name = 'Cool Community',
  String? invitedByName,
  String? invitedByProfilePic,
  String? description = 'A friendly place to hang out.',
  String? coverPhotoUrl,
}) {
  return InviteLinkPreview(
    organizationId: orgId,
    organizationName: name,
    invitedByName: invitedByName,
    invitedByProfilePic: invitedByProfilePic,
    description: description,
    coverPhotoUrl: coverPhotoUrl,
    accessType: 'public',
    status: status,
    useCount: 0,
  );
}

RedeemResult buildRedeem({
  String orgId = 'org-1',
  bool isJoined = true,
  String outcome = 'joined',
}) {
  return RedeemResult(
    outcome: outcome,
    organizationId: orgId,
    isJoined: isJoined,
  );
}

void main() {
  late MockInviteLinkRepository repository;
  late MockGroupRepository groupRepository;

  setUp(() {
    repository = MockInviteLinkRepository();
    groupRepository = MockGroupRepository();
    // Registered for the legacy test below, which constructs the page without
    // overrides and therefore resolves the repository from GetIt.
    GetIt.instance.registerSingleton<InviteLinkRepository>(repository);
  });

  tearDown(() {
    GetIt.instance.reset();
  });

  // Pumps the page on top of a base route (so pop() has a route beneath it) and
  // settles the initial getPreview.
  Future<void> pumpInvite(
    WidgetTester tester, {
    _SpyNavigatorObserver? observer,
    String token = 't',
  }) async {
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navKey,
        navigatorObservers: observer == null ? const [] : [observer],
        home: const Scaffold(body: SizedBox.shrink()),
      ),
    );
    navKey.currentState!.push(
      MaterialPageRoute(
        builder:
            (_) => InvitePreviewPage(
              token: token,
              repository: repository,
              groupRepository: groupRepository,
            ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // The Join card scrolls; the CTA can sit below the 800x600 test viewport, so
  // bring it on-screen before tapping.
  Future<void> tapJoin(WidgetTester tester) async {
    final join = find.text('Join');
    await tester.ensureVisible(join);
    await tester.pump();
    await tester.tap(join);
  }

  // Pumps single frames until [condition] holds (or [max] frames). Stops the
  // instant it holds, so the frame that would MOUNT a just-scheduled
  // pushReplacement destination is never pumped.
  Future<void> pumpUntil(
    WidgetTester tester,
    bool Function() condition, {
    int max = 12,
  }) async {
    for (var i = 0; i < max && !condition(); i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  group('legacy harness (GetIt-resolved repository)', () {
    testWidgets(
      'a non-InviteLinkException failure (e.g. a network error) shows the error '
      'state, not an infinite spinner',
      (tester) async {
        when(
          () => repository.getPreview(any()),
        ).thenAnswer((_) async => throw Exception('boom'));

        await tester.pumpWidget(
          const MaterialApp(home: InvitePreviewPage(token: 'tok-1')),
        );
        await tester.pump(); // let the awaited getPreview() future resolve
        await tester.pump(); // let the catch's setState land

        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(
          find.text('Something went wrong. Please try again.'),
          findsOneWidget,
        );
      },
    );
  });

  // 1. usable → Join CTA + name/description/invite line present.
  testWidgets('usable status renders the Join card', (tester) async {
    when(() => repository.getPreview(any())).thenAnswer(
      (_) async => buildPreview(
        name: 'Cool Community',
        invitedByName: 'Creator User',
        invitedByProfilePic: 'https://example.com/creator-avatar.jpg',
        description: 'A friendly place to hang out.',
      ),
    );

    await pumpInvite(tester);

    expect(find.text('Join'), findsOneWidget);
    expect(find.text('Cool Community'), findsOneWidget);
    expect(find.text('A friendly place to hang out.'), findsOneWidget);
    expect(
      find.text('Creator User invited you to join this community.'),
      findsOneWidget,
    );
    final avatar = tester.widget<CircularProfilePicture>(
      find.byType(CircularProfilePicture),
    );
    expect(avatar.imageUrl, 'https://example.com/creator-avatar.jpg');
  });

  testWidgets('usable status falls back when inviter name is unavailable', (
    tester,
  ) async {
    when(
      () => repository.getPreview(any()),
    ).thenAnswer((_) async => buildPreview());

    await pumpInvite(tester);

    expect(
      find.text("You've been invited to join this community."),
      findsOneWidget,
    );
  });

  testWidgets('a scanned usable invite waits for Join before redeeming', (
    tester,
  ) async {
    when(
      () => repository.getPreview('qr-token'),
    ).thenAnswer((_) async => buildPreview(name: 'QR Community'));

    await pumpInvite(tester, token: 'qr-token');

    expect(find.text('QR Community'), findsOneWidget);
    expect(find.text('Join'), findsOneWidget);
    verifyNever(() => repository.redeem(any()));
  });

  // 2. each dead-end status → its message, no Join CTA, Go back present.
  final deadEnds = <InviteLinkStatus, String>{
    InviteLinkStatus.expired: 'This invite link has expired.',
    InviteLinkStatus.revoked: 'This invite link has been turned off.',
    InviteLinkStatus.exhausted: 'This invite link has reached its limit.',
    InviteLinkStatus.notFound: 'This invite link is no longer valid.',
  };
  deadEnds.forEach((status, message) {
    testWidgets('$status status renders its dead-end (no Join, Go back)', (
      tester,
    ) async {
      when(
        () => repository.getPreview(any()),
      ).thenAnswer((_) async => buildPreview(status: status));

      await pumpInvite(tester);

      expect(find.text(message), findsOneWidget);
      expect(find.text('Join'), findsNothing);
      expect(find.text('Go back'), findsOneWidget);
    });
  });

  // 3. preview throws link_not_found → notFound dead-end.
  testWidgets('a link_not_found preview error becomes the notFound dead-end', (
    tester,
  ) async {
    when(() => repository.getPreview(any())).thenAnswer(
      (_) async => throw InviteLinkException('link_not_found', 'nope'),
    );

    await pumpInvite(tester);

    expect(find.text('This invite link is no longer valid.'), findsOneWidget);
    expect(find.text('Join'), findsNothing);
    expect(find.text('Go back'), findsOneWidget);
  });

  // 4a. unknown status → generic error + Retry.
  testWidgets('unknown status renders the generic error + Retry', (
    tester,
  ) async {
    when(
      () => repository.getPreview(any()),
    ).thenAnswer((_) async => buildPreview(status: InviteLinkStatus.unknown));

    await pumpInvite(tester);

    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Join'), findsNothing);
  });

  // 4b. plain Exception → generic error; Retry re-invokes getPreview (twice).
  testWidgets('Retry re-invokes getPreview after a generic load error', (
    tester,
  ) async {
    var calls = 0;
    when(() => repository.getPreview(any())).thenAnswer((_) async {
      calls++;
      if (calls == 1) throw Exception('boom');
      return buildPreview();
    });

    await pumpInvite(tester);
    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    verify(() => repository.getPreview(any())).called(2);
    expect(find.text('Join'), findsOneWidget);
  });

  // 5. Join tap while redeeming → CTA disabled; redeem called once on double-tap.
  testWidgets('double-tapping Join while redeeming only redeems once', (
    tester,
  ) async {
    final completer = Completer<RedeemResult>();
    when(
      () => repository.getPreview(any()),
    ).thenAnswer((_) async => buildPreview());
    when(() => repository.redeem(any())).thenAnswer((_) => completer.future);

    await pumpInvite(tester);

    await tapJoin(tester);
    await tester.pump(); // _redeeming = true; button now shows a spinner

    // Second tap lands on the disabled button (and _redeem's guard also blocks).
    await tester.tap(find.byType(ElevatedButton), warnIfMissed: false);
    await tester.pump();

    verify(() => repository.redeem(any())).called(1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Join'), findsNothing);

    completer.complete(buildRedeem());
  });

  // 6. successful redeem → getGroupById(orgId) + pushReplacement to
  //    GroupDetailPage. (The success snackbar copy is asserted in test 9, which
  //    pops instead of navigating and so can render it without mounting the
  //    dependency-heavy GroupDetailPage.)
  testWidgets(
    'a successful redeem hydrates the group and replaces the screen',
    (tester) async {
      final observer = _SpyNavigatorObserver();
      when(
        () => repository.getPreview(any()),
      ).thenAnswer((_) async => buildPreview(orgId: 'org-42'));
      when(
        () => repository.redeem(any()),
      ).thenAnswer((_) async => buildRedeem(orgId: 'org-42'));
      when(
        () => groupRepository.getGroupById(any()),
      ).thenAnswer((_) async => buildTestGroup(id: 'org-42'));

      await pumpInvite(tester, observer: observer);

      await tapJoin(tester);
      // Stop as soon as the replace fires — before the destination mounts.
      await pumpUntil(tester, () => observer.replaced.isNotEmpty);

      verify(() => groupRepository.getGroupById('org-42')).called(1);
      expect(observer.replaced, isNotEmpty);
      final route = observer.replaced.last;
      expect(route, isA<MaterialPageRoute>());
      final built = (route as MaterialPageRoute).builder(
        tester.element(find.byType(MaterialApp)),
      );
      expect(built, isA<GroupDetailPage>());

      // The success snackbar is shown through the app-level ScaffoldMessenger
      // (an ancestor of the Navigator), so it renders even though mounting the
      // real GroupDetailPage throws — it resolves getIt<ApiClient>() at
      // createState, which is unregistered in this test. Pump one frame to
      // surface the snackbar, then discard the expected mount failure.
      await tester.pump();
      expect(find.text("You're in Cool Community."), findsOneWidget);
      tester.takeException();
    },
  );

  // 7. redeem throws a stale-link code → matching dead-end, no navigation.
  final staleCodes = <String, String>{
    'link_expired': 'This invite link has expired.',
    'link_revoked': 'This invite link has been turned off.',
    'link_exhausted': 'This invite link has reached its limit.',
    'link_not_found': 'This invite link is no longer valid.',
  };
  staleCodes.forEach((code, message) {
    testWidgets('a redeem $code flips to its dead-end without navigating', (
      tester,
    ) async {
      final observer = _SpyNavigatorObserver();
      when(
        () => repository.getPreview(any()),
      ).thenAnswer((_) async => buildPreview());
      when(
        () => repository.redeem(any()),
      ).thenAnswer((_) async => throw InviteLinkException(code, 'x'));

      await pumpInvite(tester, observer: observer);

      await tapJoin(tester);
      await tester.pumpAndSettle();

      expect(find.text(message), findsOneWidget);
      expect(find.text('Join'), findsNothing);
      expect(observer.replaced, isEmpty);
      expect(observer.popped, isEmpty);
      verifyNever(() => groupRepository.getGroupById(any()));
    });
  });

  // 8. redeem throws network → Join CTA still present, retryable snackbar
  //    (no SnackBarAction), button re-enabled.
  testWidgets('a network redeem failure keeps the Join CTA and snackbars', (
    tester,
  ) async {
    when(
      () => repository.getPreview(any()),
    ).thenAnswer((_) async => buildPreview());
    when(
      () => repository.redeem(any()),
    ).thenAnswer((_) async => throw InviteLinkException('network', 'offline'));

    await pumpInvite(tester);

    await tapJoin(tester);
    await tester.pumpAndSettle();

    expect(find.text("Couldn't join. Please try again."), findsOneWidget);
    expect(find.byType(SnackBarAction), findsNothing);
    expect(find.text('Join'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  // 9. successful redeem but getGroupById throws → treated as joined
  //    (pop + success snackbar), not a dead-end.
  testWidgets('a post-join hydrate failure pops with the success snackbar', (
    tester,
  ) async {
    final observer = _SpyNavigatorObserver();
    when(
      () => repository.getPreview(any()),
    ).thenAnswer((_) async => buildPreview(name: 'Cool Community'));
    when(() => repository.redeem(any())).thenAnswer((_) async => buildRedeem());
    when(
      () => groupRepository.getGroupById(any()),
    ).thenAnswer((_) async => throw Exception('hydrate boom'));

    await pumpInvite(tester, observer: observer);

    await tapJoin(tester);
    await tester.pumpAndSettle();

    expect(find.text("You're in Cool Community."), findsOneWidget);
    expect(observer.replaced, isEmpty); // no pushReplacement
    expect(observer.popped, isNotEmpty); // popped the spent invite screen
    // Not a dead-end.
    expect(find.text('Go back'), findsNothing);
    expect(find.text('This invite link is no longer valid.'), findsNothing);
  });

  // 10. Q1 guard: 2xx redeem with isJoined:false → no navigation, no success
  //     snackbar; Join CTA stays live + transient snackbar (== the network branch).
  testWidgets('a 2xx redeem that is not joined is treated as transient (Q1)', (
    tester,
  ) async {
    final observer = _SpyNavigatorObserver();
    when(
      () => repository.getPreview(any()),
    ).thenAnswer((_) async => buildPreview(name: 'Cool Community'));
    when(
      () => repository.redeem(any()),
    ).thenAnswer((_) async => buildRedeem(isJoined: false, outcome: 'noop'));

    await pumpInvite(tester, observer: observer);

    await tapJoin(tester);
    await tester.pumpAndSettle();

    expect(find.text("Couldn't join. Please try again."), findsOneWidget);
    expect(find.text("You're in Cool Community."), findsNothing);
    expect(find.text('Join'), findsOneWidget); // CTA still live
    expect(observer.replaced, isEmpty);
    expect(observer.popped, isEmpty);
    verifyNever(() => groupRepository.getGroupById(any()));
  });
}
