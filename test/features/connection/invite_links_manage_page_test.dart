import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:veryfyd/features/connection/models/invite_link_models.dart';
import 'package:veryfyd/features/connection/pages/invite_links_manage_page.dart';
import 'package:veryfyd/features/connection/repositories/invite_link_repository.dart';
import 'package:veryfyd/features/group/models/group_model.dart';

class MockInviteLinkRepository extends Mock implements InviteLinkRepository {}

Group _testGroup() => Group.fromJson(const {'id': 'org-1', 'name': 'Acme Co'});

InviteLinkMinted _minted({
  String id = 'l-new',
  String token = 'tok_x',
  DateTime? expiresAt,
  int? maxUses,
  int useCount = 0,
}) {
  return InviteLinkMinted(
    id: id,
    token: token,
    expiresAt: expiresAt,
    maxUses: maxUses,
    useCount: useCount,
    createdAt: DateTime.utc(2026, 9, 11),
  );
}

InviteLinkListItem _item({
  required String id,
  String? token,
  int useCount = 0,
  int? maxUses,
  DateTime? expiresAt,
  DateTime? revokedAt,
}) {
  return InviteLinkListItem(
    id: id,
    token: token,
    useCount: useCount,
    maxUses: maxUses,
    expiresAt: expiresAt,
    revokedAt: revokedAt,
    createdByUserId: 'u1',
    createdAt: DateTime.utc(2026, 9, 1),
  );
}

void main() {
  late MockInviteLinkRepository repo;

  setUp(() {
    repo = MockInviteLinkRepository();
    // Default: empty list load unless a test overrides it.
    when(() => repo.listInviteLinks(any())).thenAnswer((_) async => const []);
  });

  Future<void> pumpPage(WidgetTester tester, {DateTime Function()? now}) async {
    // Tall surface so all lazily-built list rows are laid out and findable.
    tester.view.physicalSize = const Size(1000, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: InviteLinksManagePage(
          group: _testGroup(),
          repository: repo,
          now: now,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  ChoiceChip chipByLabel(WidgetTester tester, String label) {
    return tester.widget<ChoiceChip>(
      find.ancestor(of: find.text(label), matching: find.byType(ChoiceChip)),
    );
  }

  testWidgets(
    'create defaults: Never + Unlimited selected, Custom reveals field, '
    'default create mints with (null, null)',
    (tester) async {
      when(
        () => repo.mintInviteLink(
          'org-1',
          expiresAt: any(named: 'expiresAt'),
          maxUses: any(named: 'maxUses'),
        ),
      ).thenAnswer((_) async => _minted());

      await pumpPage(tester);

      expect(chipByLabel(tester, 'Never').selected, isTrue);
      expect(chipByLabel(tester, 'Unlimited').selected, isTrue);

      // Custom field hidden until Custom is chosen.
      expect(find.widgetWithText(TextField, 'Max uses'), findsNothing);
      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Max uses'), findsOneWidget);

      // Back to Unlimited so the default create path is exercised.
      await tester.tap(find.text('Unlimited'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Max uses'), findsNothing);

      await tester.tap(find.text('Create link'));
      await tester.pumpAndSettle();

      verify(
        () => repo.mintInviteLink('org-1', expiresAt: null, maxUses: null),
      ).called(1);
    },
  );

  testWidgets(
    'custom usage validation: 0/empty/non-numeric rejected, 5 mints maxUses:5',
    (tester) async {
      when(
        () => repo.mintInviteLink(
          'org-1',
          expiresAt: any(named: 'expiresAt'),
          maxUses: any(named: 'maxUses'),
        ),
      ).thenAnswer((_) async => _minted(maxUses: 5));

      await pumpPage(tester);

      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();

      // Empty → rejected.
      await tester.tap(find.text('Create link'));
      await tester.pumpAndSettle();
      verifyNever(
        () => repo.mintInviteLink(
          any(),
          expiresAt: any(named: 'expiresAt'),
          maxUses: any(named: 'maxUses'),
        ),
      );

      // 0 → rejected.
      await tester.enterText(find.widgetWithText(TextField, 'Max uses'), '0');
      await tester.tap(find.text('Create link'));
      await tester.pumpAndSettle();
      verifyNever(
        () => repo.mintInviteLink(
          any(),
          expiresAt: any(named: 'expiresAt'),
          maxUses: any(named: 'maxUses'),
        ),
      );

      // Non-numeric → rejected. The digitsOnly input formatter strips the
      // letters, leaving the field empty, which the ≥1 validation then rejects.
      await tester.enterText(find.widgetWithText(TextField, 'Max uses'), 'abc');
      expect(
        find.widgetWithText(TextField, 'abc'),
        findsNothing,
        reason: 'digitsOnly formatter should strip non-numeric input',
      );
      await tester.tap(find.text('Create link'));
      await tester.pumpAndSettle();
      verifyNever(
        () => repo.mintInviteLink(
          any(),
          expiresAt: any(named: 'expiresAt'),
          maxUses: any(named: 'maxUses'),
        ),
      );

      // 5 → mints with maxUses:5.
      await tester.enterText(find.widgetWithText(TextField, 'Max uses'), '5');
      await tester.tap(find.text('Create link'));
      await tester.pumpAndSettle();
      verify(
        () => repo.mintInviteLink('org-1', expiresAt: null, maxUses: 5),
      ).called(1);
    },
  );

  testWidgets(
    'mint success shows "Your new link" card with URL, Copy, Share, caution + prepended row',
    (tester) async {
      when(
        () => repo.mintInviteLink(
          'org-1',
          expiresAt: any(named: 'expiresAt'),
          maxUses: any(named: 'maxUses'),
        ),
      ).thenAnswer((_) async => _minted(token: 'tok_x'));

      await pumpPage(tester);
      expect(find.text('No invite links yet.'), findsOneWidget);

      await tester.tap(find.text('Create link'));
      await tester.pumpAndSettle();

      expect(find.text('Your new link'), findsOneWidget);
      expect(
        find.textContaining('https://veryfyd.com/invite/tok_x'),
        findsOneWidget,
      );
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);
      expect(find.textContaining('reopen any active link'), findsOneWidget);
      // New row prepended → list no longer empty, Active chip present.
      expect(find.text('No invite links yet.'), findsNothing);
      expect(find.text('Active'), findsOneWidget);
    },
  );

  testWidgets('mint success shows a QR code button on the fresh-link card', (
    tester,
  ) async {
    when(
      () => repo.mintInviteLink(
        'org-1',
        expiresAt: any(named: 'expiresAt'),
        maxUses: any(named: 'maxUses'),
      ),
    ).thenAnswer((_) async => _minted(token: 'tok_x'));

    await pumpPage(tester);
    await tester.tap(find.text('Create link'));
    await tester.pumpAndSettle();

    expect(find.text('QR code'), findsOneWidget);
  });

  testWidgets('tapping QR code opens the invite QR sheet', (tester) async {
    when(
      () => repo.mintInviteLink(
        'org-1',
        expiresAt: any(named: 'expiresAt'),
        maxUses: any(named: 'maxUses'),
      ),
    ).thenAnswer((_) async => _minted(token: 'tok_x'));

    await pumpPage(tester);
    await tester.tap(find.text('Create link'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('QR code'));
    await tester.pumpAndSettle();

    expect(find.text('Invite QR code'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('invite-qr-veryfyd://invite/tok_x')),
      findsOneWidget,
    );
    expect(find.byType(QrImageView), findsOneWidget);
  });

  testWidgets(
    'mint network failure shows retryable snackbar, re-enables Create, no card',
    (tester) async {
      when(
        () => repo.mintInviteLink(
          'org-1',
          expiresAt: any(named: 'expiresAt'),
          maxUses: any(named: 'maxUses'),
        ),
      ).thenThrow(InviteLinkException('network', 'offline'));

      await pumpPage(tester);

      await tester.tap(find.text('Create link'));
      await tester.pump(); // start mint + process throw
      await tester.pump(const Duration(milliseconds: 300)); // show snackbar

      expect(find.textContaining('Please try again'), findsOneWidget);
      expect(find.text('Your new link'), findsNothing);

      // Create button re-enabled.
      final button = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Create link'),
      );
      expect(button.onPressed, isNotNull);
    },
  );

  testWidgets('list renders status chips; Revoke shown only on Active rows', (
    tester,
  ) async {
    when(() => repo.listInviteLinks('org-1')).thenAnswer(
      (_) async => [
        _item(id: 'active', maxUses: 10, useCount: 1),
        _item(id: 'expired', expiresAt: DateTime.utc(2000, 1, 1)),
        _item(id: 'exhausted', maxUses: 5, useCount: 5),
        _item(id: 'revoked', revokedAt: DateTime.utc(2026, 2, 1)),
      ],
    );

    await pumpPage(tester);

    expect(find.text('Active'), findsOneWidget);
    // "Expired" appears twice: the status chip and the expiry label.
    expect(find.text('Expired'), findsWidgets);
    expect(find.text('Exhausted'), findsOneWidget);
    expect(find.text('Revoked'), findsOneWidget);

    // Only the single Active row exposes a Revoke control.
    expect(find.text('Revoke'), findsOneWidget);
  });

  testWidgets('tapping an active row shows its link and QR actions', (
    tester,
  ) async {
    when(
      () => repo.listInviteLinks('org-1'),
    ).thenAnswer((_) async => [_item(id: 'active', token: 'tok_active')]);

    await pumpPage(tester);
    await tester.tap(find.text('Active'));
    await tester.pumpAndSettle();

    expect(find.text('Invite link'), findsOneWidget);
    expect(find.text('https://veryfyd.com/invite/tok_active'), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Show QR code'), findsOneWidget);

    await tester.tap(find.text('Show QR code'));
    await tester.pumpAndSettle();

    expect(find.text('Invite QR code'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('invite-qr-veryfyd://invite/tok_active')),
      findsOneWidget,
    );
  });

  testWidgets('a link that expires while the page is open cannot be shared', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 9, 24, 12);
    when(() => repo.listInviteLinks('org-1')).thenAnswer(
      (_) async => [
        _item(
          id: 'expiring',
          token: 'tok_expiring',
          expiresAt: now.add(const Duration(seconds: 1)),
        ),
      ],
    );

    await pumpPage(tester, now: () => now);
    expect(find.text('Active'), findsOneWidget);

    now = now.add(const Duration(seconds: 1));
    await tester.tap(find.text('Active'));
    await tester.pump();

    expect(find.text('This invite link is no longer active.'), findsOneWidget);
    expect(find.text('Invite link'), findsNothing);
    expect(find.text('Expired'), findsWidgets);
  });

  testWidgets('revoking a fresh link clears its share card and cached token', (
    tester,
  ) async {
    var listCalls = 0;
    when(() => repo.listInviteLinks('org-1')).thenAnswer((_) async {
      listCalls++;
      if (listCalls == 1) return const [];
      return [_item(id: 'l-new', revokedAt: DateTime.utc(2026, 9, 24))];
    });
    when(
      () => repo.mintInviteLink(
        'org-1',
        expiresAt: any(named: 'expiresAt'),
        maxUses: any(named: 'maxUses'),
      ),
    ).thenAnswer((_) async => _minted(token: 'tok_x'));
    when(
      () => repo.revokeInviteLink('org-1', 'l-new'),
    ).thenAnswer((_) async {});

    await pumpPage(tester);
    await tester.tap(find.text('Create link'));
    await tester.pumpAndSettle();
    expect(find.text('Your new link'), findsOneWidget);

    await tester.tap(find.text('Revoke'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Turn off'));
    await tester.pumpAndSettle();

    expect(find.text('Your new link'), findsNothing);
    expect(find.text('Revoked'), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);
  });

  testWidgets('fresh-link actions reject a link that has just expired', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 9, 24, 12);
    when(
      () => repo.mintInviteLink(
        'org-1',
        expiresAt: any(named: 'expiresAt'),
        maxUses: any(named: 'maxUses'),
      ),
    ).thenAnswer(
      (_) async => _minted(
        token: 'tok_x',
        expiresAt: now.add(const Duration(seconds: 1)),
      ),
    );

    await pumpPage(tester, now: () => now);
    await tester.tap(find.text('Create link'));
    await tester.pumpAndSettle();
    now = now.add(const Duration(seconds: 1));

    await tester.tap(find.widgetWithText(OutlinedButton, 'Copy'));
    await tester.pump();

    expect(find.text('This invite link is no longer active.'), findsOneWidget);
    expect(find.text('Your new link'), findsNothing);
  });

  testWidgets('successful revoke stays local when the refresh fails', (
    tester,
  ) async {
    var listCalls = 0;
    when(() => repo.listInviteLinks('org-1')).thenAnswer((_) async {
      listCalls++;
      if (listCalls == 1) return const [];
      throw InviteLinkException('network', 'offline');
    });
    when(
      () => repo.mintInviteLink(
        'org-1',
        expiresAt: any(named: 'expiresAt'),
        maxUses: any(named: 'maxUses'),
      ),
    ).thenAnswer((_) async => _minted(token: 'tok_x'));
    when(
      () => repo.revokeInviteLink('org-1', 'l-new'),
    ).thenAnswer((_) async {});

    await pumpPage(tester);
    await tester.tap(find.text('Create link'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revoke'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Turn off'));
    await tester.pumpAndSettle();

    expect(find.text('Your new link'), findsNothing);
    expect(find.text('Couldn\'t load invite links.'), findsOneWidget);
    expect(find.text('Revoke'), findsNothing);
  });

  testWidgets('details actions recheck expiry while the sheet is open', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 9, 24, 12);
    when(() => repo.listInviteLinks('org-1')).thenAnswer(
      (_) async => [
        _item(
          id: 'expiring',
          token: 'tok_expiring',
          expiresAt: now.add(const Duration(seconds: 1)),
        ),
      ],
    );

    await pumpPage(tester, now: () => now);
    await tester.tap(find.text('Active'));
    await tester.pumpAndSettle();
    now = now.add(const Duration(seconds: 1));

    await tester.tap(find.widgetWithText(OutlinedButton, 'Copy'));
    await tester.pump();

    expect(find.text('This invite link is no longer active.'), findsOneWidget);
    expect(find.text('Expired'), findsWidgets);
  });

  testWidgets(
    'revoke confirm → revoke called + list re-fetched; cancel → not called',
    (tester) async {
      when(() => repo.listInviteLinks('org-1')).thenAnswer(
        (_) async => [_item(id: 'active', maxUses: 10, useCount: 1)],
      );
      when(
        () => repo.revokeInviteLink('org-1', 'active'),
      ).thenAnswer((_) async {});

      // Cancel path.
      await pumpPage(tester);
      await tester.tap(find.text('Revoke'));
      await tester.pumpAndSettle();
      expect(find.text('Turn off this link?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      verifyNever(() => repo.revokeInviteLink(any(), any()));
      verify(() => repo.listInviteLinks('org-1')).called(1); // initial only

      // Confirm path.
      await tester.tap(find.text('Revoke'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Turn off'));
      await tester.pumpAndSettle();
      verify(() => repo.revokeInviteLink('org-1', 'active')).called(1);
      verify(
        () => repo.listInviteLinks('org-1'),
      ).called(1); // re-fetch after revoke
    },
  );

  testWidgets('empty list shows the empty state', (tester) async {
    await pumpPage(tester);
    expect(find.text('No invite links yet.'), findsOneWidget);
  });

  testWidgets('list load error shows error + Retry which re-invokes list', (
    tester,
  ) async {
    var callCount = 0;
    when(() => repo.listInviteLinks('org-1')).thenAnswer((_) async {
      callCount++;
      if (callCount == 1) throw InviteLinkException('network', 'offline');
      return const [];
    });

    await pumpPage(tester);

    expect(find.text('Couldn\'t load invite links.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(callCount, 2);
    expect(find.text('No invite links yet.'), findsOneWidget);
  });
}
