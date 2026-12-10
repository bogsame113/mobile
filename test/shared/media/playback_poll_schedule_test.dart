import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/media/playback_poll_schedule.dart';

/// Always the middle of the spread, so waits are exactly the planned ones.
class _Middle implements Random {
  @override
  bool nextBool() => true;
  @override
  double nextDouble() => 0.5;
  @override
  int nextInt(int max) => max ~/ 2;
}

void main() {
  late DateTime now;
  late PlaybackPollSchedule schedule;

  setUp(() {
    now = DateTime(2026, 10, 26, 10);
    schedule = PlaybackPollSchedule(random: _Middle(), now: () => now);
  });

  test('never asks more often than every three seconds, whatever the server says', () {
    expect(schedule.next(const Duration(milliseconds: 1500)), const Duration(seconds: 3));
    expect(schedule.next(Duration.zero), const Duration(seconds: 6));
  });

  test('waits longer after each ask, up to fifteen seconds', () {
    final waits = [for (var i = 0; i < 8; i++) schedule.next(const Duration(milliseconds: 1500))!.inSeconds];

    expect(waits, [3, 6, 12, 15, 15, 15, 15, 15]);
  });

  test('a server that asks for a longer wait is followed', () {
    expect(schedule.next(const Duration(seconds: 10)), const Duration(seconds: 10));
    expect(schedule.next(const Duration(seconds: 10)), const Duration(seconds: 15));
  });

  test('a server that asks for more than fifteen seconds is not asked sooner', () {
    expect(schedule.next(const Duration(seconds: 30)), const Duration(seconds: 30));
    expect(schedule.next(const Duration(seconds: 30)), const Duration(seconds: 30));
  });

  test('the wait is spread by 20% either way so phones do not ask together', () {
    final low = PlaybackPollSchedule(random: _Fixed(0), now: () => now);
    final high = PlaybackPollSchedule(random: _Fixed(1), now: () => now);

    expect(low.next(Duration.zero), const Duration(milliseconds: 2400));
    expect(high.next(Duration.zero), const Duration(milliseconds: 3600));
  });

  test('stops after five minutes, and starts again after reset', () {
    expect(schedule.next(Duration.zero), isNotNull);
    now = now.add(PlaybackPollSchedule.maxDuration);
    expect(schedule.next(Duration.zero), isNull);

    schedule.reset();

    expect(schedule.next(Duration.zero), const Duration(seconds: 3));
  });

  test('about 20 asks in the first five minutes, not 200', () {
    var asks = 0;
    var elapsed = Duration.zero;
    while (true) {
      final wait = schedule.next(const Duration(milliseconds: 1500));
      if (wait == null) break;
      asks++;
      elapsed += wait;
      now = now.add(wait);
      if (elapsed > const Duration(minutes: 6)) fail('did not stop');
    }

    // Followed as the server suggests (every 1.5 s) it would be 200.
    expect(asks, lessThan(25));
  });
}

class _Fixed implements Random {
  _Fixed(this.value);
  final double value;
  @override
  bool nextBool() => true;
  @override
  double nextDouble() => value;
  @override
  int nextInt(int max) => 0;
}
