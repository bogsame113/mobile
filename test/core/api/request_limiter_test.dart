import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/core/api/request_limiter.dart';

void main() {
  test('no more than maxConcurrent jobs run together, the rest wait in order', () async {
    final limiter = RequestLimiter(maxConcurrent: 3);
    var running = 0;
    var peak = 0;
    final started = <int>[];
    final gates = List.generate(10, (_) => Completer<void>());

    final results = [
      for (var i = 0; i < 10; i++)
        limiter.run(() async {
          started.add(i);
          running++;
          if (running > peak) peak = running;
          await gates[i].future;
          running--;
          return i;
        }),
    ];
    await Future<void>.delayed(Duration.zero);

    expect(started, [0, 1, 2]);
    expect(limiter.running, 3);
    expect(limiter.waiting, 7);

    for (final gate in gates) {
      gate.complete();
      await Future<void>.delayed(Duration.zero);
    }

    expect(await Future.wait(results), [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]);
    expect(started, [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]);
    expect(peak, 3);
    expect(limiter.running, 0);
    expect(limiter.waiting, 0);
  });

  test('a job that throws gives its turn to the next one', () async {
    final limiter = RequestLimiter(maxConcurrent: 1);

    final failing = limiter.run<int>(() async => throw StateError('down'));
    final next = limiter.run(() async => 7);

    await expectLater(failing, throwsStateError);
    expect(await next, 7);
    expect(limiter.running, 0);
  });
  test('with newestFirst the latest to ask goes first once a turn is free', () async {
    final limiter = RequestLimiter(maxConcurrent: 1, newestFirst: true);
    final order = <int>[];
    final gate = Completer<void>();

    final first = limiter.run(() async {
      order.add(0);
      await gate.future;
    });
    final others = [
      for (var i = 1; i <= 4; i++) limiter.run(() async => order.add(i)),
    ];
    await Future<void>.delayed(Duration.zero);
    gate.complete();
    await Future.wait([first, ...others]);

    expect(order, [0, 4, 3, 2, 1]);
  });

  test('a job nobody wants any more is dropped when its turn comes, not run', () async {
    final limiter = RequestLimiter(maxConcurrent: 1);
    final gate = Completer<void>();
    var ran = <String>[];
    var wantedB = true;

    final a = limiter.run(() async {
      ran.add('a');
      await gate.future;
    });
    final b = limiter.run(() async => ran.add('b'), stillWanted: () => wantedB);
    final c = limiter.run(() async => ran.add('c'), stillWanted: () => true);
    await Future<void>.delayed(Duration.zero);
    wantedB = false;
    gate.complete();

    await a;
    await expectLater(b, throwsA(isA<RequestSkipped>()));
    await c;

    expect(ran, ['a', 'c']);
    expect(limiter.running, 0);
    expect(limiter.waiting, 0);
  });
  test('a stillWanted check that throws counts as wanted and does not hang the queue', () async {
    final limiter = RequestLimiter(maxConcurrent: 1);
    final gate = Completer<void>();

    final a = limiter.run(() async => gate.future);
    final b = limiter.run(() async => 'b', stillWanted: () => throw StateError('boom'));
    await Future<void>.delayed(Duration.zero);
    gate.complete();

    await a;
    expect(await b.timeout(const Duration(seconds: 2)), 'b');
    expect(limiter.running, 0);
  });
}
