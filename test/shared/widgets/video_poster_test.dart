import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/utils/image_cache_key.dart';
import 'package:veryfyd/shared/widgets/video_poster.dart';
import 'package:veryfyd/shared/widgets/video_thumbnail.dart';

class _ApiClient extends Mock implements ApiClient {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  // 1x1 transparent PNG; Image.file only needs bytes it can decode.
  final pngBytes = Uint8List.fromList(const [
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
    0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
    0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xFF, 0xFF, 0x3F,
    0x00, 0x05, 0xFE, 0x02, 0xFE, 0xA7, 0x35, 0x81, 0x84, 0x00, 0x00, 0x00,
    0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
  ]);

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('video_poster_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tempDir.path,
        );
    // The video_thumbnail plugin is absent in tests: fail the way it does
    // when a video cannot be decoded.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.justsoft.xyz/video_thumbnail'),
          (call) async => null,
        );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.justsoft.xyz/video_thumbnail'),
          null,
        );
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  Widget host(Widget child) => Directionality(
    textDirection: TextDirection.ltr,
    child: SizedBox(width: 200, height: 300, child: child),
  );

  testWidgets('stays black when there is no video url', (tester) async {
    await tester.pumpWidget(host(const VideoPoster(videoUrl: null)));
    await tester.pump();

    expect(find.byType(Image), findsNothing);
    final box = tester.widget<ColoredBox>(find.byType(ColoredBox));
    expect(box.color, Colors.black);
  });

  testWidgets('stays black when the thumbnail cannot be made', (tester) async {
    await tester.pumpWidget(
      host(const VideoPoster(videoUrl: 'https://cdn.example.com/a/b.m3u8')),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();

    expect(find.byType(Image), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows the cached thumbnail even when the signature changed', (
    tester,
  ) async {
    const signed =
        'https://blob.example.com/user/v1/master.m3u8?sv=2024&se=1&sig=aaa';
    const resigned =
        'https://blob.example.com/user/v1/master.m3u8?sv=2024&se=2&sig=bbb';
    expect(stableImageCacheKey(signed), stableImageCacheKey(resigned));

    final name = getUniqueFileName(
      '${stableImageCacheKey(signed)}|h${VideoPoster.posterHeight}',
    );
    File('${tempDir.path}/$name').writeAsBytesSync(pngBytes);

    await tester.pumpWidget(host(const VideoPoster(videoUrl: resigned)));
    // The load hops between the fake and the real event loop (platform
    // channel, file system), so alternate until the frame shows up.
    for (var i = 0; i < 20 && find.byType(Image).evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('tells its card the shape of the frame once it is ready', (
    tester,
  ) async {
    const url =
        'https://blob.example.com/user/shape-report/master.m3u8?sv=2024&se=1&sig=aaa';
    // A real 40 x 20 frame: the 1 x 1 bytes above are only enough to be listed.
    final frame = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 40, 20),
        Paint()..color = const Color(0xFF000000),
      );
      final image = await recorder.endRecording().toImage(40, 20);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    });
    final name = getUniqueFileName(
      '${stableImageCacheKey(url)}|h${VideoPoster.posterHeight}',
    );
    File('${tempDir.path}/$name').writeAsBytesSync(frame!);

    final shapes = <double>[];
    await tester.pumpWidget(
      host(VideoPoster(videoUrl: url, onAspect: shapes.add)),
    );
    for (var i = 0; i < 40 && shapes.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(shapes, [2.0]);
  });

  testWidgets('can be laid over a video without hiding it', (tester) async {
    await tester.pumpWidget(
      host(
        const VideoPoster(
          videoUrl: null,
          backgroundColor: Colors.transparent,
        ),
      ),
    );
    await tester.pump();

    final box = tester.widget<ColoredBox>(find.byType(ColoredBox));
    expect(box.color, Colors.transparent);
  });

  testWidgets('takes the frame from the original file of the video', (
    tester,
  ) async {
    final apiClient = _ApiClient();
    GetIt.instance.registerSingleton<ApiClient>(apiClient);
    addTearDown(() => GetIt.instance.reset());

    const original =
        'https://blob.example.com/user/clip-1.mp4?sv=2024&se=1&sig=aaa';
    when(
      () => apiClient.get(
        any(),
        queryParameters: any(named: 'queryParameters'),
      ),
    ).thenAnswer(
      (_) async => Response(
        requestOptions: RequestOptions(path: '/multimedia/get-image-url'),
        statusCode: 200,
        data: {'image_url': original},
      ),
    );

    final name = getUniqueFileName(
      '${stableImageCacheKey(original)}|h${VideoPoster.posterHeight}',
    );
    File('${tempDir.path}/$name').writeAsBytesSync(pngBytes);

    await tester.pumpWidget(
      host(
        const VideoPoster(
          containerName: 'user',
          fileId: 'clip-1',
          // The playlist cannot be thumbnailed; the original must be used.
          videoUrl: 'https://blob.example.com/hls/clip-1/master.m3u8',
        ),
      ),
    );
    for (var i = 0; i < 20 && find.byType(Image).evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.byType(Image), findsOneWidget);
    final query =
        verify(
              () => apiClient.get(
                '/multimedia/get-image-url',
                queryParameters: captureAny(named: 'queryParameters'),
              ),
            ).captured.single
            as Map<String, dynamic>;
    expect(query['container_name'], 'user');
    expect(query['file_id'], 'clip-1');
    expect(query['include_metadata'], false);
  });
}
