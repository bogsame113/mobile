import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/profile/utils/pending_profile_link.dart';

void main() {
  var now = DateTime(2026, 10, 30, 12);
  late PendingProfileLink pending;

  setUp(() {
    now = DateTime(2026, 10, 30, 12);
    pending = PendingProfileLink(
      ttl: const Duration(minutes: 10),
      now: () => now,
    );
  });

  test('a fresh link is resumed once', () {
    pending.store('a');
    expect(pending.hasPending, isTrue);
    expect(pending.consume(), 'a');
    expect(pending.consume(), isNull);
  });

  test('the newest link wins', () {
    pending.store('a');
    pending.store('b');
    expect(pending.consume(), 'b');
  });

  test('a link older than the ttl is dropped', () {
    pending.store('a');
    now = now.add(const Duration(minutes: 11));
    expect(pending.hasPending, isFalse);
    expect(pending.consume(), isNull);
  });

  test('a link seen as pending is still returned if it expires right after',
      () {
    pending.store('a');
    now = now.add(const Duration(minutes: 10));
    expect(pending.hasPending, isTrue);
    now = now.add(const Duration(seconds: 1));
    expect(pending.consume(), 'a');
  });

  test('clear drops the pending link', () {
    pending.store('a');
    pending.clear();
    expect(pending.hasPending, isFalse);
    expect(pending.consume(), isNull);
  });

  test('sign-out and a newer stored link each change the generation', () {
    final before = pending.generation;
    pending.clear();
    expect(pending.generation, isNot(before));
    final afterClear = pending.generation;
    pending.store('b');
    expect(pending.generation, isNot(afterClear));
  });

  test('resuming a link does not make a check in flight stale', () {
    pending.store('a');
    final generation = pending.generation;
    pending.consume();
    expect(pending.generation, generation);
  });

  test('an ended session makes checks stale but keeps a stored link', () {
    pending.store('a');
    final generation = pending.generation;
    pending.endSession();
    expect(pending.generation, isNot(generation));
    expect(pending.consume(), 'a');
  });
}
