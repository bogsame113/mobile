import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/profile/pages/verification_camera_capture_page.dart';
import 'package:veryfyd/features/profile/utils/face_alignment.dart';

void main() {
  Future<void> pumpGuide(
    WidgetTester tester, {
    VerificationCaptureMode mode = VerificationCaptureMode.videoSelfie,
    FaceGuideState? faceState,
    double? recordingProgress,
  }) => tester.pumpWidget(
    MaterialApp(
      home: SizedBox(
        width: 390,
        height: 600,
        child: VerificationCaptureGuide(
          mode: mode,
          faceState: faceState,
          recordingProgress: recordingProgress,
        ),
      ),
    ),
  );

  testWidgets('each face state shows its instruction', (tester) async {
    for (final state in FaceGuideState.values) {
      await pumpGuide(tester, faceState: state);
      await tester.pumpAndSettle();

      expect(find.text(faceGuideMessage(state)), findsOneWidget);
    }
  });

  testWidgets('with detection off the selfie keeps today\'s instruction', (
    tester,
  ) async {
    await pumpGuide(tester);

    expect(
      find.text('Center your head in the oval and keep your face well lit.'),
      findsOneWidget,
    );
  });

  testWidgets('the ID guide keeps its instruction', (tester) async {
    await pumpGuide(
      tester,
      mode: VerificationCaptureMode.idCard,
      faceState: FaceGuideState.aligned,
    );

    expect(
      find.text('Fit the full ID inside the frame. Keep all details visible.'),
      findsOneWidget,
    );
  });

  testWidgets('paints while recording without errors', (tester) async {
    await pumpGuide(
      tester,
      faceState: FaceGuideState.aligned,
      recordingProgress: 0.4,
    );
    await pumpGuide(
      tester,
      faceState: FaceGuideState.aligned,
      recordingProgress: 1,
    );

    expect(tester.takeException(), isNull);
  });

  Finder guidePainter() => find.descendant(
    of: find.byType(VerificationCaptureGuide),
    matching: find.byType(CustomPaint),
  );

  // flutter_test's paints matcher has no drawOval step, so match it by color.
  // Compare ARGB ints: Color == on the recorded Paint color is not reliable.
  bool Function(Symbol, List<dynamic>) ovalOutline(Color color) =>
      (name, args) =>
          name == #drawOval &&
          (args[1] as Paint).color.toARGB32() == color.toARGB32();

  testWidgets('while recording the oval is white and the ring is yellow', (
    tester,
  ) async {
    await pumpGuide(tester, faceState: null, recordingProgress: 0.4);

    expect(
      tester.renderObject(guidePainter()),
      paints
        ..path()
        ..something(ovalOutline(const Color(0xB3FFFFFF)))
        ..arc(color: const Color(0xFFFFC629)),
    );
  });

  testWidgets('aligned face outlines the oval green with no ring', (
    tester,
  ) async {
    await pumpGuide(tester, faceState: FaceGuideState.aligned);

    expect(
      tester.renderObject(guidePainter()),
      paints..something(ovalOutline(const Color(0xFF00C853))),
    );
    expect(tester.renderObject(guidePainter()), isNot(paints..arc()));
  });

  testWidgets('with detection off the oval outline is yellow', (tester) async {
    await pumpGuide(tester);

    expect(
      tester.renderObject(guidePainter()),
      paints..something(ovalOutline(const Color(0xFFFFC629))),
    );
  });
}
