import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/widgets/video_transport_controls.dart';

void main() {
  Widget host({
    bool isPlaying = true,
    bool visible = true,
    VoidCallback? onRewind,
    VoidCallback? onTogglePlay,
    VoidCallback? onForward,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: VideoTransportControls(
          isPlaying: isPlaying,
          visible: visible,
          onRewind: onRewind ?? () {},
          onTogglePlay: onTogglePlay ?? () {},
          onForward: onForward ?? () {},
        ),
      ),
    );
  }

  testWidgets('shows pause while playing and play while paused', (
    tester,
  ) async {
    await tester.pumpWidget(host(isPlaying: true));
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);

    await tester.pumpWidget(host(isPlaying: false));
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    expect(find.byIcon(Icons.pause_rounded), findsNothing);
  });

  testWidgets('rewind, play/pause and forward call their handlers', (
    tester,
  ) async {
    final calls = <String>[];
    await tester.pumpWidget(
      host(
        onRewind: () => calls.add('rewind'),
        onTogglePlay: () => calls.add('toggle'),
        onForward: () => calls.add('forward'),
      ),
    );

    await tester.tap(find.byIcon(Icons.replay_10_rounded));
    await tester.tap(find.byIcon(Icons.pause_rounded));
    await tester.tap(find.byIcon(Icons.forward_10_rounded));

    expect(calls, ['rewind', 'toggle', 'forward']);
  });

  testWidgets('hidden controls ignore touches', (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(
      host(visible: false, onTogglePlay: () => calls.add('toggle')),
    );
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byIcon(Icons.pause_rounded), warnIfMissed: false);

    expect(calls, isEmpty);
    final opacity = tester.widget<AnimatedOpacity>(
      find.byType(AnimatedOpacity),
    );
    expect(opacity.opacity, 0);
  });

  testWidgets('buttons have accessible labels', (tester) async {
    await tester.pumpWidget(host());

    expect(find.bySemanticsLabel('Rewind 10 seconds'), findsOneWidget);
    expect(find.bySemanticsLabel('Forward 10 seconds'), findsOneWidget);
    expect(find.bySemanticsLabel('Pause'), findsOneWidget);
  });
}
