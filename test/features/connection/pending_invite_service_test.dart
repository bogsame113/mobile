import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/connection/services/pending_invite_service.dart';

void main() {
  group('PendingInviteService', () {
    late PendingInviteService service;

    setUp(() {
      service = PendingInviteService();
    });

    test('starts with nothing pending', () {
      expect(service.hasPending, isFalse);
      expect(service.consume(), isNull);
    });

    test('store makes a token pending', () {
      service.store('tok-1');
      expect(service.hasPending, isTrue);
    });

    test('consume returns the stored token and clears it', () {
      service.store('tok-1');
      expect(service.consume(), 'tok-1');
      expect(service.hasPending, isFalse);
      expect(service.consume(), isNull);
    });

    test('store overwrites a previously pending token (newest wins)', () {
      service.store('tok-1');
      service.store('tok-2');
      expect(service.consume(), 'tok-2');
      expect(service.hasPending, isFalse);
    });
  });
}
