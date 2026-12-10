import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/connection/services/invite_link_coordinator.dart';
import 'package:veryfyd/features/connection/services/pending_invite_service.dart';

void main() {
  group('InviteLinkCoordinator', () {
    late PendingInviteService pending;
    late List<String> opened;
    late InviteLinkCoordinator coordinator;
    late DateTime now;

    setUp(() {
      pending = PendingInviteService();
      opened = <String>[];
      now = DateTime(2026, 9, 22, 12);
      coordinator = InviteLinkCoordinator(
        pending: pending,
        openPreview: opened.add,
        now: () => now,
      );
    });

    test(
      'logged-in incoming token opens Preview immediately, nothing stored',
      () {
        coordinator.handleIncomingToken('tok-1', isAuthenticated: true);

        expect(opened, ['tok-1']);
        expect(pending.hasPending, isFalse);
      },
    );

    test('logged-out incoming token is stored, Preview not opened', () {
      coordinator.handleIncomingToken('tok-1', isAuthenticated: false);

      expect(opened, isEmpty);
      expect(pending.hasPending, isTrue);
    });

    test('resumeAfterAuth opens the deferred token and clears it', () {
      coordinator.handleIncomingToken('tok-1', isAuthenticated: false);

      coordinator.resumeAfterAuth();

      expect(opened, ['tok-1']);
      expect(pending.hasPending, isFalse);
    });

    test('resumeAfterAuth with nothing pending is a no-op', () {
      coordinator.resumeAfterAuth();

      expect(opened, isEmpty);
    });

    test(
      'resumeAfterAuth twice does not re-open (guards double navigation)',
      () {
        coordinator.handleIncomingToken('tok-1', isAuthenticated: false);

        coordinator.resumeAfterAuth();
        coordinator.resumeAfterAuth();

        expect(opened, ['tok-1']);
      },
    );

    test('duplicate cold and warm delivery opens a token only once', () {
      coordinator.handleIncomingToken('tok-1', isAuthenticated: true);
      coordinator.handleIncomingToken('tok-1', isAuthenticated: true);

      expect(opened, ['tok-1']);
    });

    test(
      'deferred token is not reopened by a duplicate after authentication',
      () {
        coordinator.handleIncomingToken('tok-1', isAuthenticated: false);
        coordinator.resumeAfterAuth();
        coordinator.handleIncomingToken('tok-1', isAuthenticated: true);

        expect(opened, ['tok-1']);
      },
    );

    test('the same QR can be scanned again after the duplicate window', () {
      coordinator.handleIncomingToken('tok-1', isAuthenticated: true);
      now = now.add(const Duration(seconds: 3));
      coordinator.handleIncomingToken('tok-1', isAuthenticated: true);

      expect(opened, ['tok-1', 'tok-1']);
    });
  });
}
