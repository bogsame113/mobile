import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/media/video_init_gate.dart';

void main() {
  test('runs at most maxConcurrent tasks at once', () async {
    var running = 0;
    var peak = 0;
    final gates = List.generate(6, (_) => Completer<void>());

    final futures = <Future<int?>>[
      for (var i = 0; i < gates.length; i++)
        VideoInitGate.run(() async {
          running++;
          if (running > peak) peak = running;
          await gates[i].future;
          running--;
          return i;
        }),
    ];

    await Future<void>.delayed(Duration.zero);
    expect(running, VideoInitGate.maxConcurrent);

    for (final gate in gates) {
      gate.complete();
      await Future<void>.delayed(Duration.zero);
    }

    expect(await Future.wait(futures), [0, 1, 2, 3, 4, 5]);
    expect(peak, VideoInitGate.maxConcurrent);
    expect(VideoInitGate.running, 0);
  });

  test('drops a task whose card scrolled away while it waited', () async {
    final blockers = List.generate(
      VideoInitGate.maxConcurrent,
      (_) => Completer<void>(),
    );
    final blocking = [
      for (final blocker in blockers)
        VideoInitGate.run(() => blocker.future.then((_) => 1)),
    ];

    var stillVisible = true;
    var created = false;
    final waiting = VideoInitGate.run(() async {
      created = true;
      return 2;
    }, shouldRun: () => stillVisible);

    await Future<void>.delayed(Duration.zero);
    stillVisible = false;
    for (final blocker in blockers) {
      blocker.complete();
    }
    await Future.wait(blocking);

    expect(await waiting, isNull);
    expect(created, isFalse);
    expect(VideoInitGate.running, 0);
  });

  test('releases the slot when a task throws', () async {
    await expectLater(
      VideoInitGate.run<int>(() async => throw StateError('boom')),
      throwsStateError,
    );

    expect(VideoInitGate.running, 0);
    expect(await VideoInitGate.run(() async => 7), 7);
  });

  test('does not start when shouldRun is already false', () async {
    var created = false;
    final result = await VideoInitGate.run(() async {
      created = true;
      return 1;
    }, shouldRun: () => false);

    expect(result, isNull);
    expect(created, isFalse);
    expect(VideoInitGate.running, 0);
  });

  test('warm-ups never take a slot from on-screen videos', () async {
    final warm = <Completer<void>>[
      for (var i = 0; i < 3; i++) Completer<void>(),
    ];
    final warmups = [
      for (final gate in warm)
        VideoInitGate.runWarmup(() => gate.future.then((_) => 1)),
    ];
    await Future<void>.delayed(Duration.zero);

    expect(VideoInitGate.runningWarmups, VideoInitGate.maxConcurrentWarmups);

    // The warm-up lane is full; an on-screen video still starts at once.
    var started = false;
    final visible = VideoInitGate.run(() async {
      started = true;
      return 2;
    });
    await Future<void>.delayed(Duration.zero);
    expect(started, isTrue);
    expect(await visible, 2);

    for (final gate in warm) {
      gate.complete();
      await Future<void>.delayed(Duration.zero);
    }
    await Future.wait(warmups);
    expect(VideoInitGate.runningWarmups, 0);
  });
}
