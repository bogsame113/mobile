import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/widgets/local_video_thumbnail.dart';

// A 1x1 transparent PNG.
final Uint8List _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('plugins.justsoft.xyz/video_thumbnail');
  late Future<Object?> Function(MethodCall call) handler;
  String? requestedVideo;

  setUp(() {
    requestedVideo = null;
    handler = (call) async => _pixel;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) {
          requestedVideo = (call.arguments as Map)['video'] as String?;
          return handler(call);
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Widget host(File file, {Duration? timeout}) => MaterialApp(
    home: SizedBox(
      width: 200,
      height: 200,
      child:
          timeout == null
              ? LocalVideoThumbnail(file: file)
              : LocalVideoThumbnail(file: file, timeout: timeout),
    ),
  );

  testWidgets('shows one frame of the video and no player', (tester) async {
    await tester.pumpWidget(host(File('/videos/clip.mov')));
    await tester.pump();
    await tester.pump();

    expect(requestedVideo, '/videos/clip.mov');
    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(Icons.videocam), findsNothing);
  });

  testWidgets('a frame that cannot be read leaves a placeholder', (
    tester,
  ) async {
    handler = (call) async => throw PlatformException(code: 'failed');

    await tester.pumpWidget(host(File('/videos/broken.mov')));
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.videocam), findsOneWidget);
  });

  testWidgets('no frame leaves a placeholder', (tester) async {
    handler = (call) async => null;

    await tester.pumpWidget(host(File('/videos/empty.mov')));
    await tester.pump();
    await tester.pump();

    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.videocam), findsOneWidget);
  });

  testWidgets('a frame that never comes does not wait forever', (tester) async {
    handler = (call) => Completer<Object?>().future;

    await tester.pumpWidget(
      host(File('/videos/slow.mov'), timeout: const Duration(seconds: 1)),
    );
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.videocam), findsOneWidget);
  });

  testWidgets('leaving the screen before the frame arrives is safe', (
    tester,
  ) async {
    final pending = Completer<Object?>();
    handler = (call) => pending.future;

    await tester.pumpWidget(host(File('/videos/late.mov')));
    await tester.pumpWidget(const SizedBox.shrink());
    pending.complete(_pixel);
    await tester.pump();

    expect(tester.takeException(), isNull);
  });
}
