import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/media/playback_buffering_gate.dart';

void main() {
  late DateTime clock;

  setUp(() {
    clock = DateTime(2026, 10, 12, 9);
    PlaybackBufferingGate.now = () => clock;
    PlaybackBufferingGate.reset();
  });

  tearDown(() {
    PlaybackBufferingGate.now = DateTime.now;
    PlaybackBufferingGate.reset();
  });

  test('is buffering while any player reports it', () {
    final first = Object();
    final second = Object();
    expect(PlaybackBufferingGate.isBuffering, isFalse);

    PlaybackBufferingGate.report(first, true);
    PlaybackBufferingGate.report(second, true);
    expect(PlaybackBufferingGate.isBuffering, isTrue);

    PlaybackBufferingGate.report(first, false);
    expect(PlaybackBufferingGate.isBuffering, isTrue);

    PlaybackBufferingGate.release(second);
    expect(PlaybackBufferingGate.isBuffering, isFalse);
  });

  test('a report that was never cleared goes stale', () {
    PlaybackBufferingGate.report(Object(), true);
    expect(PlaybackBufferingGate.isBuffering, isTrue);

    clock = clock.add(
      PlaybackBufferingGate.staleAfter + const Duration(seconds: 1),
    );
    expect(PlaybackBufferingGate.isBuffering, isFalse);
  });

  test('a repeated report keeps it fresh', () {
    final player = Object();
    PlaybackBufferingGate.report(player, true);

    clock = clock.add(const Duration(seconds: 10));
    PlaybackBufferingGate.report(player, true);
    clock = clock.add(const Duration(seconds: 10));

    expect(PlaybackBufferingGate.isBuffering, isTrue);
  });
}
