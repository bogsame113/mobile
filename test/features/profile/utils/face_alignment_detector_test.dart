import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/profile/utils/face_alignment.dart';
import 'package:veryfyd/features/profile/utils/face_alignment_detector.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('platformFrameFaces', () {
    const channel = MethodChannel('veryfyd/face_focus');

    void answer(Future<Object?> Function(MethodCall call) handler) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, handler);
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
    }

    final frame = (
      pixels: Uint8List.fromList([1, 2, 3, 4, 5, 6]),
      width: 2,
      height: 3,
    );

    test('sends the frame and reads every face box', () async {
      MethodCall? asked;
      answer((call) async {
        asked = call;
        return [
          [0.25, 0.1, 0.5, 0.6],
          [0, 0, 0.1, 0.1],
        ];
      });

      final faces = await platformFrameFaces(frame);

      expect(asked?.method, 'detectFrame');
      expect(asked?.arguments, {
        'pixels': [1, 2, 3, 4, 5, 6],
        'width': 2,
        'height': 3,
      });
      expect(faces, [
        const Rect.fromLTWH(0.25, 0.1, 0.5, 0.6),
        const Rect.fromLTWH(0, 0, 0.1, 0.1),
      ]);
    });

    test('no answer and malformed boxes give no faces', () async {
      answer((_) async => null);
      expect(await platformFrameFaces(frame), isEmpty);

      answer(
        (_) async => [
          [0.1, 0.2],
          ['a', 0, 0, 0],
        ],
      );
      expect(await platformFrameFaces(frame), isEmpty);
    });

    test('a native error is thrown to the caller', () async {
      answer((_) async => throw PlatformException(code: 'detect_failed'));

      expect(platformFrameFaces(frame), throwsA(isA<PlatformException>()));
    });
  });

  group('FaceAlignmentDetector', () {
    // A 1280x720 YUV luma plane of mid gray, so it is never too dark.
    final grayFrame = Uint8List(1280 * 720)..fillRange(0, 1280 * 720, 128);

    late DateTime now;
    late List<FaceGuideState> states;
    late int unavailable;
    late List<GrayThumbnail> asked;
    late Completer<List<Rect>> pending;

    FaceAlignmentDetector detector({int rotation = 90}) {
      final created = FaceAlignmentDetector(
        onState: states.add,
        onUnavailable: () => unavailable++,
        findFaces: (frame) {
          asked.add(frame);
          return pending.future;
        },
        now: () => now,
      );
      // The 640x360 thumbnail turned upright is 360x640, matching this area.
      created
        ..area = const Size(360, 640)
        ..oval = Rect.fromCenter(
          center: const Offset(180, 288),
          width: 240,
          height: 312,
        )
        ..rotation = rotation;
      return created;
    }

    // [width] x [height] is the frame as the camera sends it.
    void addFrame(
      FaceAlignmentDetector detector, {
      int width = 1280,
      int height = 720,
    }) => detector.addFrame(
      bytes: grayFrame,
      width: width,
      height: height,
      bytesPerRow: width,
      bgra: false,
    );

    setUp(() {
      now = DateTime(2026, 10, 28, 12);
      states = [];
      unavailable = 0;
      asked = [];
      pending = Completer<List<Rect>>();
    });

    test('checks an upright thumbnail and reports the state', () async {
      final subject = detector();

      addFrame(subject);
      pending.complete([const Rect.fromLTWH(0.25, 0.25, 0.5, 0.4)]);
      await pumpEventQueue();

      expect(asked.single.width, 360);
      expect(asked.single.height, 640);
      expect(states, [FaceGuideState.aligned]);
    });

    test('a landscape frame and its portrait one give the same thumbnail', () {
      final landscape = detector();
      addFrame(landscape);
      final portrait = detector(rotation: 0);
      now = now.add(const Duration(seconds: 1));
      addFrame(portrait, width: 720, height: 1280);

      expect(asked, hasLength(2));
      expect((asked[1].width, asked[1].height), (360, 640));
      expect((asked[0].width, asked[0].height), (360, 640));
    });

    test('drops frames while a check runs and within 200 ms', () async {
      final subject = detector();

      addFrame(subject);
      now = now.add(const Duration(milliseconds: 300));
      addFrame(subject); // the first check is still running
      expect(asked, hasLength(1));

      pending.complete(const []);
      await pumpEventQueue();
      pending = Completer<List<Rect>>();
      addFrame(subject); // 300 ms after the first check
      expect(asked, hasLength(2));

      pending.complete(const []);
      await pumpEventQueue();
      now = now.add(const Duration(milliseconds: 100));
      addFrame(subject); // 100 ms after the second check
      expect(asked, hasLength(2));

      now = now.add(const Duration(milliseconds: 100));
      addFrame(subject);
      expect(asked, hasLength(3));
    });

    test('waits for the page layout before checking', () {
      final subject = detector()..area = Size.zero;

      addFrame(subject);

      expect(asked, isEmpty);
    });

    test('an error reports unavailable once and stops checking', () async {
      final subject = detector();

      addFrame(subject);
      pending.completeError(PlatformException(code: 'detect_failed'));
      await pumpEventQueue();
      now = now.add(const Duration(seconds: 1));
      addFrame(subject);

      expect(unavailable, 1);
      expect(asked, hasLength(1));
      expect(states, isEmpty);
    });

    test('a frame shorter than its size reports unavailable', () {
      final subject = detector();

      subject.addFrame(
        bytes: Uint8List(10),
        width: 1280,
        height: 720,
        bytesPerRow: 1280,
        bgra: false,
      );

      expect(unavailable, 1);
      expect(asked, isEmpty);
    });

    test('after stop, a late result is ignored', () async {
      final subject = detector();

      addFrame(subject);
      subject.stop();
      pending.complete(const []);
      await pumpEventQueue();

      expect(states, isEmpty);
      expect(unavailable, 0);
    });
  });
}
