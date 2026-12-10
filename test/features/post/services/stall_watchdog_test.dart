import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/post/services/stall_watchdog.dart';

void main() {
  test('is not stalled while signs of life keep coming', () {
    var now = DateTime(2026, 10, 12, 12);
    final watchdog = StallWatchdog(
      stallTimeout: const Duration(seconds: 20),
      now: () => now,
    );

    for (var i = 0; i < 10; i++) {
      now = now.add(const Duration(seconds: 10));
      watchdog.touch();
      expect(watchdog.isStalled, isFalse);
    }
  });

  test('is stalled once it has been quiet for the whole timeout', () {
    var now = DateTime(2026, 10, 12, 12);
    final watchdog = StallWatchdog(
      stallTimeout: const Duration(seconds: 20),
      now: () => now,
    );

    now = now.add(const Duration(seconds: 19));
    expect(watchdog.isStalled, isFalse);
    now = now.add(const Duration(seconds: 1));
    expect(watchdog.isStalled, isTrue);
    expect(watchdog.quietFor, const Duration(seconds: 20));
  });

  test('a late sign of life clears the stall', () {
    var now = DateTime(2026, 10, 12, 12);
    final watchdog = StallWatchdog(
      stallTimeout: const Duration(seconds: 20),
      now: () => now,
    );

    now = now.add(const Duration(seconds: 30));
    expect(watchdog.isStalled, isTrue);
    watchdog.touch();
    expect(watchdog.isStalled, isFalse);
  });

  test('a job that never starts counts from when the watch began', () {
    var now = DateTime(2026, 10, 12, 12);
    final watchdog = StallWatchdog(
      stallTimeout: const Duration(seconds: 20),
      now: () => now,
    );

    now = now.add(const Duration(seconds: 25));
    expect(watchdog.isStalled, isTrue);
  });
}
