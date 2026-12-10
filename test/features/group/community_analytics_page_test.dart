import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/features/group/models/group_analytics_model.dart';
import 'package:veryfyd/features/group/models/group_top_member_model.dart';
import 'package:veryfyd/features/group/pages/community_analytics_page.dart';
import 'package:veryfyd/features/group/repositories/group_repository.dart';
import 'package:veryfyd/features/group/widgets/reputation_badges.dart';
import 'package:veryfyd/features/profile/repositories/verification_repository.dart';

class MockGroupRepository extends Mock implements GroupRepository {}

class MockVerificationRepository extends Mock implements VerificationRepository {}

MemberGrowthAnalytics _growth() => MemberGrowthAnalytics(
  organizationId: 'g1',
  generatedAt: DateTime.utc(2026, 6, 16),
  windowDays: 90,
  granularity: 'weekly',
  totalMembers: 128,
  newMembersInWindow: 34,
  growthRatePct: 36.2,
  series: [
    GrowthPoint(periodStart: DateTime.utc(2026, 3, 1), newMembers: 5, cumulativeMembers: 99),
    GrowthPoint(periodStart: DateTime.utc(2026, 3, 8), newMembers: 7, cumulativeMembers: 106),
  ],
);

GroupEngagementAnalytics _engagement() => GroupEngagementAnalytics(
  groupId: 'g1',
  generatedAt: DateTime.utc(2026, 6, 16),
  windowDays: 90,
  totalPosts: 240,
  totalReactions: 1820,
  totalComments: 540,
  totalViews: 30210,
  avgEngagementPerPost: 9.8,
  activeAuthors: 22,
  trend: [
    EngagementPoint(periodStart: DateTime.utc(2026, 3, 1), posts: 12, reactions: 90, comments: 30),
  ],
);

GroupTrustAnalytics _trust() => GroupTrustAnalytics(
  organizationId: 'g1',
  generatedAt: DateTime.utc(2026, 6, 16),
  memberCount: 128,
  verifiedMemberCount: 86,
  trustScorePct: 67.2,
  partial: false,
  breakdown: const TrustBreakdown(emailVerified: 110, identityVerified: 86, unverified: 18),
);

GroupTopMembersResponse _topMembers() => GroupTopMembersResponse(
  groupId: 'g1',
  generatedAt: DateTime.utc(2026, 6, 16),
  members: const [
    GroupTopMember(
      userId: 'u1',
      firstName: 'Ava',
      lastName: 'Mendoza',
      profilePic: '',
      likeCount: 130,
      dislikeCount: 2,
      netScore: 128,
      postCount: 9,
    ),
  ],
);

void main() {
  late MockGroupRepository repo;
  late MockVerificationRepository verifyRepo;

  setUp(() {
    repo = MockGroupRepository();
    verifyRepo = MockVerificationRepository();
    // Default: no users resolve as verified. Individual tests can override.
    when(() => verifyRepo.getBulkVerification(any())).thenAnswer((_) async => <String, bool>{});
  });

  Widget page() => MaterialApp(
    home: CommunityAnalyticsPage(
      groupId: 'g1',
      repository: repo,
      verificationRepository: verifyRepo,
    ),
  );

  // Tall surface so the lazy ListView materializes all four sections on-stage
  // (the default 800x600 test viewport leaves lower sections offstage).
  void useTallSurface(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('shows a spinner while loading', (tester) async {
    final completer = Completer<GroupTrustAnalytics?>();
    when(() => repo.getGroupTrust(groupId: 'g1')).thenAnswer((_) => completer.future);
    when(() => repo.getMemberGrowth(groupId: 'g1')).thenAnswer((_) async => _growth());
    when(() => repo.getGroupEngagement(groupId: 'g1')).thenAnswer((_) async => _engagement());
    when(() => repo.getGroupTopMembers(groupId: 'g1')).thenAnswer((_) async => _topMembers());

    await tester.pumpWidget(page());
    await tester.pump(); // start the futures, don't settle

    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    completer.complete(_trust());
    await tester.pumpAndSettle();
  });

  testWidgets('renders all four sections on full success', (tester) async {
    useTallSurface(tester);
    when(() => repo.getGroupTrust(groupId: 'g1')).thenAnswer((_) async => _trust());
    when(() => repo.getMemberGrowth(groupId: 'g1')).thenAnswer((_) async => _growth());
    when(() => repo.getGroupEngagement(groupId: 'g1')).thenAnswer((_) async => _engagement());
    when(() => repo.getGroupTopMembers(groupId: 'g1')).thenAnswer((_) async => _topMembers());

    await tester.pumpWidget(page());
    await tester.pumpAndSettle();

    expect(find.text('Trust score'), findsOneWidget);
    expect(find.text('Member growth'), findsOneWidget);
    expect(find.text('Post engagement'), findsOneWidget);
    expect(find.text('Top contributors'), findsOneWidget);
    expect(find.text('67%'), findsOneWidget); // gauge label
  });

  testWidgets('one section failing does not blank the page', (tester) async {
    useTallSurface(tester);
    // Engagement throws; the page must swallow it and still render others.
    when(() => repo.getGroupTrust(groupId: 'g1')).thenAnswer((_) async => _trust());
    when(() => repo.getMemberGrowth(groupId: 'g1')).thenAnswer((_) async => _growth());
    when(
      () => repo.getGroupEngagement(groupId: 'g1'),
    ).thenThrow(const GroupNetworkException('boom', 'getGroupEngagement'));
    when(() => repo.getGroupTopMembers(groupId: 'g1')).thenAnswer((_) async => _topMembers());

    await tester.pumpWidget(page());
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Trust score'), findsOneWidget);
    expect(find.text('Member growth'), findsOneWidget);
    // Engagement section shows its soft-failure affordance.
    expect(find.text("Couldn't load this section."), findsOneWidget);
  });

  testWidgets('refresh does not blank the page when data is already present', (tester) async {
    useTallSurface(tester);
    when(() => repo.getGroupTrust(groupId: 'g1')).thenAnswer((_) async => _trust());
    when(() => repo.getMemberGrowth(groupId: 'g1')).thenAnswer((_) async => _growth());
    when(() => repo.getGroupEngagement(groupId: 'g1')).thenAnswer((_) async => _engagement());
    when(() => repo.getGroupTopMembers(groupId: 'g1')).thenAnswer((_) async => _topMembers());

    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(find.text('Trust score'), findsOneWidget);

    // Make the next load hang so the page is in the "refreshing" state with a
    // pending future while we assert. Content must remain visible.
    final completer = Completer<GroupTrustAnalytics?>();
    when(() => repo.getGroupTrust(groupId: 'g1')).thenAnswer((_) => completer.future);

    // Trigger pull-to-refresh.
    await tester.fling(find.text('Trust score'), const Offset(0, 300), 1000);
    await tester.pump(); // start the refresh future
    await tester.pump(const Duration(milliseconds: 100));

    // Existing sections stay on screen; no full-page blanking.
    expect(find.text('Trust score'), findsOneWidget);
    expect(find.text('Member growth'), findsOneWidget);
    expect(find.text('Post engagement'), findsOneWidget);

    completer.complete(_trust());
    await tester.pumpAndSettle();
    expect(find.text('Trust score'), findsOneWidget);
  });

  testWidgets('verified ticks render for verified top members', (tester) async {
    useTallSurface(tester);
    when(() => repo.getGroupTrust(groupId: 'g1')).thenAnswer((_) async => _trust());
    when(() => repo.getMemberGrowth(groupId: 'g1')).thenAnswer((_) async => _growth());
    when(() => repo.getGroupEngagement(groupId: 'g1')).thenAnswer((_) async => _engagement());
    when(() => repo.getGroupTopMembers(groupId: 'g1')).thenAnswer((_) async => _topMembers());
    when(
      () => verifyRepo.getBulkVerification(any()),
    ).thenAnswer((_) async => <String, bool>{'u1': true});

    await tester.pumpWidget(page());
    await tester.pumpAndSettle();

    // The fetched verification map is queried for the top members' ids.
    final captured = verify(() => verifyRepo.getBulkVerification(captureAny())).captured.single;
    expect(captured, contains('u1'));
    expect(find.byType(VerifiedTick), findsOneWidget);
  });

  testWidgets('null top members hides the Top contributors card', (tester) async {
    useTallSurface(tester);
    when(() => repo.getGroupTrust(groupId: 'g1')).thenAnswer((_) async => _trust());
    when(() => repo.getMemberGrowth(groupId: 'g1')).thenAnswer((_) async => _growth());
    when(() => repo.getGroupEngagement(groupId: 'g1')).thenAnswer((_) async => _engagement());
    // 503 -> repository returns null -> the whole card should be hidden.
    when(() => repo.getGroupTopMembers(groupId: 'g1')).thenAnswer((_) async => null);

    await tester.pumpWidget(page());
    await tester.pumpAndSettle();

    expect(find.text('Trust score'), findsOneWidget);
    expect(find.text('Top contributors'), findsNothing);
    // No soft-failure notice for the hidden card; other sections are healthy.
    expect(find.text("Couldn't load this section."), findsNothing);
    // No verification fetch when there are no top members.
    verifyNever(() => verifyRepo.getBulkVerification(any()));
  });

  testWidgets('shows owner-only message when every section is permission denied', (tester) async {
    useTallSurface(tester);
    const denied = GroupNetworkException('forbidden', 'getGroupTrust', null, 403);
    when(() => repo.getGroupTrust(groupId: 'g1')).thenThrow(denied);
    when(
      () => repo.getMemberGrowth(groupId: 'g1'),
    ).thenThrow(const GroupNetworkException('forbidden', 'getMemberGrowth', null, 403));
    when(
      () => repo.getGroupEngagement(groupId: 'g1'),
    ).thenThrow(const GroupNetworkException('forbidden', 'getGroupEngagement', null, 401));
    when(
      () => repo.getGroupTopMembers(groupId: 'g1'),
    ).thenThrow(const GroupNetworkException('forbidden', 'getGroupTopMembers', null, 403));

    await tester.pumpWidget(page());
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Only the group owner can view analytics.'), findsOneWidget);
    expect(find.text('Trust score'), findsNothing);
  });
}
