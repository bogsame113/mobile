import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:veryfyd/shared/media/repositories/multimedia_repository.dart';
import 'package:veryfyd/shared/image/widgets/app_image.dart';

class MockImageRepository extends Mock implements ImageRepository {}

class MockMultimediaRepository extends Mock implements MultimediaRepository {}

void main() {
  testWidgets(
    'video thumbnail is retained across fullscreen return and parent rebuilds',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'veryfyd_thumbnail_return_',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      const thumbnailChannel = MethodChannel(
        'plugins.justsoft.xyz/video_thumbnail',
      );
      var generations = 0;
      messenger.setMockMethodCallHandler(
        pathChannel,
        (_) async => directory.path,
      );
      messenger.setMockMethodCallHandler(thumbnailChannel, (_) async {
        generations++;
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(pathChannel, null);
        messenger.setMockMethodCallHandler(thumbnailChannel, null);
        assert(
          directory.absolute.path.startsWith(
            Directory.systemTemp.absolute.path,
          ),
        );
        directory.deleteSync(recursive: true);
      });
      final repository = MockMultimediaRepository();
      when(
        () => repository.getVideoPlaybackState(
          'user',
          any(),
          forceRegenerate: false,
        ),
      ).thenAnswer((invocation) async {
        final file = invocation.positionalArguments[1];
        return VideoPlaybackState(
          status: VideoPlaybackStatus.ready,
          playbackUrl: 'https://cdn.example.com/$file/index.m3u8',
          previewUrl: 'https://cdn.example.com/$file',
        );
      });
      final navigator = GlobalKey<NavigatorState>();
      late StateSetter rebuild;
      var fileId = 'first.mp4';
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return AppImage(
                  fileId: fileId,
                  width: 80,
                  height: 80,
                  multimediaRepository: repository,
                  enableFullscreenView: false,
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(generations, 1);
      rebuild(() {});
      await tester.pump();
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Fullscreen')),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      rebuild(() {});
      await tester.pump();
      expect(generations, 1);
      verify(
        () => repository.getVideoPlaybackState(
          'user',
          'first.mp4',
          forceRegenerate: false,
        ),
      ).called(1);
      rebuild(() {
        fileId = 'second.mp4';
      });
      await tester.pump();
      await tester.pump();
      expect(generations, 2);
      await tester.pumpWidget(const SizedBox());
    },
  );
  group('AppImage circle presentation', () {
    testWidgets('keeps loading placeholder clipped to a square circle frame', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppImage(
              fileId: '',
              width: 40,
              height: 60,
              shape: ImageShape.circle,
              placeholder: ColoredBox(color: Colors.blue),
              errorWidget: ColoredBox(color: Colors.red),
              enableFullscreenView: false,
            ),
          ),
        ),
      );

      expect(find.byType(ClipOval), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ClipOval),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is SizedBox && widget.width == 40 && widget.height == 40,
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('keeps error fallback clipped to a square circle frame', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppImage(
              fileId: '',
              width: 40,
              height: 60,
              shape: ImageShape.circle,
              placeholder: ColoredBox(color: Colors.blue),
              errorWidget: ColoredBox(color: Colors.red),
              enableFullscreenView: false,
            ),
          ),
        ),
      );

      await tester.pump();

      expect(find.byType(ClipOval), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ClipOval),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is SizedBox && widget.width == 40 && widget.height == 40,
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (widget) => widget is ColoredBox && widget.color == Colors.red,
        ),
        findsOneWidget,
      );
    });

    testWidgets('video media resolves preview via multimedia repository only', (
      tester,
    ) async {
      final imageRepository = MockImageRepository();
      final multimediaRepository = MockMultimediaRepository();

      when(
        () => multimediaRepository.getVideoPlaybackState(
          'user',
          'user-1/video.mp4',
          forceRegenerate: false,
        ),
      ).thenAnswer(
        (_) async => const VideoPlaybackState(
          status: VideoPlaybackStatus.ready,
          playbackUrl:
              'https://cdn.example.com/hls/index.m3u8?container=user&file_id=user-1%2Fvideo.mp4',
          previewUrl: 'https://cdn.example.com/video.mp4?sig=preview',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppImage(
              containerName: 'user',
              fileId: '{"id":"user-1/video.mp4","type":"video/mp4"}',
              width: 40,
              height: 60,
              shape: ImageShape.circle,
              enableFullscreenView: false,
              imageRepository: imageRepository,
              multimediaRepository: multimediaRepository,
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      verify(
        () => multimediaRepository.getVideoPlaybackState(
          'user',
          'user-1/video.mp4',
          forceRegenerate: false,
        ),
      ).called(1);
      verifyNever(
        () => imageRepository.getImageFileUrl(
          any(),
          any(),
          width: any(named: 'width'),
          isWanted: any(named: 'isWanted'),
        ),
      );
    });

    testWidgets(
      'processing video media stays inline and does not open fullscreen',
      (tester) async {
        final imageRepository = MockImageRepository();
        final multimediaRepository = MockMultimediaRepository();

        when(
          () => multimediaRepository.getVideoPlaybackState(
            'user',
            'user-1/video.mp4',
            forceRegenerate: false,
          ),
        ).thenAnswer(
          (_) async => const VideoPlaybackState(
            status: VideoPlaybackStatus.processing,
            previewUrl: 'https://cdn.example.com/video-preview.jpg?sig=preview',
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AppImage(
                containerName: 'user',
                fileId: '{"id":"user-1/video.mp4","type":"video/mp4"}',
                width: 120,
                height: 120,
                enableFullscreenView: true,
                imageRepository: imageRepository,
                multimediaRepository: multimediaRepository,
              ),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('Processing video'), findsOneWidget);

        await tester.tap(find.byType(GestureDetector).first);
        await tester.pump();

        expect(
          find.text('Video is still processing for streaming.'),
          findsOneWidget,
        );
      },
    );
  });
}
