import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/post/services/video_upload_compressor.dart';

void main() {
  const mb = 1024 * 1024;

  group('VideoUploadCompressor.plan', () {
    test('targets about 40% of the source size (60% smaller)', () {
      // 30 MB over a minute is ~4 Mbit/s, so 40% stays under the cap.
      const sourceBytes = 30 * mb;
      const durationSeconds = 60.0;

      final plan = VideoUploadCompressor.plan(
        sourceBytes: sourceBytes,
        durationSeconds: durationSeconds,
        hasAudio: true,
      );

      expect(plan, isNotNull);
      final projectedBytes =
          (plan!.videoBitrate + plan.audioBitrate) * durationSeconds / 8;
      expect(projectedBytes / sourceBytes, closeTo(0.4, 0.01));
      expect(plan.audioBitrate, VideoUploadCompressor.audioBitrate);
    });

    test('gives the whole budget to video when there is no audio', () {
      final plan = VideoUploadCompressor.plan(
        sourceBytes: 30 * mb,
        durationSeconds: 60,
        hasAudio: false,
      );

      expect(plan!.audioBitrate, 0);
      expect(plan.videoBitrate, (30 * mb * 8 * 0.4 / 60).round());
    });

    test('never asks for more than the bitrate cap', () {
      // A minute of 4K recording: 40% of it would still be ~250 MB.
      final plan = VideoUploadCompressor.plan(
        sourceBytes: 400 * mb,
        durationSeconds: 60,
        hasAudio: true,
      );

      expect(plan!.videoBitrate, VideoUploadCompressor.maxVideoBitrate);
      final projectedMb = (plan.videoBitrate + plan.audioBitrate) * 60 / 8 / mb;
      expect(projectedMb, lessThan(30));
    });

    test('leaves small videos alone', () {
      expect(
        VideoUploadCompressor.plan(
          sourceBytes: VideoUploadCompressor.minSourceBytes - 1,
          durationSeconds: 5,
          hasAudio: true,
        ),
        isNull,
      );
    });

    test('rejects unusable durations', () {
      for (final duration in [0.0, -1.0, double.nan, double.infinity]) {
        expect(
          VideoUploadCompressor.plan(
            sourceBytes: 50 * mb,
            durationSeconds: duration,
            hasAudio: true,
          ),
          isNull,
          reason: 'duration $duration',
        );
      }
    });

    test('skips videos already near the minimum bitrate', () {
      // 4 MB over 120 s is ~280 kbit/s: the 300 kbit/s floor plus audio
      // would make the output bigger than the source.
      final plan = VideoUploadCompressor.plan(
        sourceBytes: 4 * mb,
        durationSeconds: 120,
        hasAudio: true,
      );

      expect(plan, isNull);
    });

    test('applies the minimum bitrate when it still saves enough', () {
      // 4 MB over 60 s: 40% of the source is below the floor, but the floor
      // still cuts about a quarter of the file.
      final plan = VideoUploadCompressor.plan(
        sourceBytes: 4 * mb,
        durationSeconds: 60,
        hasAudio: true,
      );

      expect(plan, isNotNull);
      expect(plan!.videoBitrate, VideoUploadCompressor.minVideoBitrate);
    });

    test('skips very long low-bitrate videos', () {
      final plan = VideoUploadCompressor.plan(
        sourceBytes: 40 * mb,
        durationSeconds: 3600,
        hasAudio: true,
      );

      expect(plan, isNull);
    });
  });

  test('leaves very large videos alone', () {
    expect(
      VideoUploadCompressor.plan(
        sourceBytes: VideoUploadCompressor.maxSourceBytes + 1,
        durationSeconds: 600,
        hasAudio: true,
      ),
      isNull,
    );
  });

  group('VideoUploadCompressor.buildArguments', () {
    const plan = VideoCompressionPlan(
      videoBitrate: 2000000,
      audioBitrate: 128000,
      maxLongSide: 1280,
    );

    test('encodes H.264 + AAC with the planned bitrates', () {
      final args = VideoUploadCompressor.buildArguments(
        inputPath: '/in/video.mov',
        outputPath: '/out/video.mp4',
        plan: plan,
      );

      expect(args, containsAllInOrder(['-i', '/in/video.mov']));
      expect(args, containsAllInOrder(['-c:v', 'libx264']));
      expect(args, containsAllInOrder(['-b:v', '2000000']));
      expect(args, containsAllInOrder(['-maxrate', '3000000']));
      expect(args, containsAllInOrder(['-c:a', 'aac', '-b:a', '128000']));
      expect(args, containsAllInOrder(['-pix_fmt', 'yuv420p']));
      expect(args, containsAllInOrder(['-movflags', '+faststart']));
      expect(args.last, '/out/video.mp4');
      expect(args, isNot(contains('-an')));
    });

    test('drops audio when the source has none', () {
      final args = VideoUploadCompressor.buildArguments(
        inputPath: '/in/video.mp4',
        outputPath: '/out/video.mp4',
        plan: const VideoCompressionPlan(
          videoBitrate: 1000000,
          audioBitrate: 0,
          maxLongSide: 1280,
        ),
      );

      expect(args, contains('-an'));
      expect(args, isNot(contains('aac')));
    });

    test('decodes with the platform decoder only when asked', () {
      final hardware = VideoUploadCompressor.buildArguments(
        inputPath: '/in/video.mov',
        outputPath: '/out/video.mp4',
        plan: plan,
        hardwareDecode: true,
      );
      final software = VideoUploadCompressor.buildArguments(
        inputPath: '/in/video.mov',
        outputPath: '/out/video.mp4',
        plan: plan,
      );

      expect(hardware, containsAllInOrder(['-hwaccel', 'videotoolbox', '-i']));
      expect(software, isNot(contains('-hwaccel')));
    });

    test('encodes with the phone encoder only when asked', () {
      final hardware = VideoUploadCompressor.buildArguments(
        inputPath: '/in/video.mov',
        outputPath: '/out/video.mp4',
        plan: plan,
        hardwareEncode: true,
      );
      final software = VideoUploadCompressor.buildArguments(
        inputPath: '/in/video.mov',
        outputPath: '/out/video.mp4',
        plan: plan,
      );

      expect(hardware, containsAllInOrder(['-c:v', 'h264_videotoolbox']));
      expect(hardware, containsAllInOrder(['-b:v', '2000000']));
      expect(hardware, isNot(contains('libx264')));
      expect(hardware, isNot(contains('-preset')));
      expect(software, containsAllInOrder(['-c:v', 'libx264']));
      expect(software, isNot(contains('h264_videotoolbox')));
    });

    test('caps the frame rate at 30 without raising a lower one', () {
      final args = VideoUploadCompressor.buildArguments(
        inputPath: '/in/video.mov',
        outputPath: '/out/video.mp4',
        plan: plan,
      );

      // -fpsmax only lowers a higher rate; -r would force every video to 30.
      expect(args, containsAllInOrder(['-fpsmax', '30']));
      expect(args, isNot(contains('-r')));
    });

    test('guards against muxing buffer failures', () {
      final args = VideoUploadCompressor.buildArguments(
        inputPath: '/in/video.mov',
        outputPath: '/out/video.mp4',
        plan: plan,
      );

      expect(args, containsAllInOrder(['-max_muxing_queue_size', '1024']));
    });

    test('scales only the long side and keeps even dimensions', () {
      final args = VideoUploadCompressor.buildArguments(
        inputPath: '/in/video.mp4',
        outputPath: '/out/video.mp4',
        plan: plan,
      );

      final filter = args[args.indexOf('-vf') + 1];
      expect(filter, contains('min(1280,iw)'));
      expect(filter, contains('min(1280,ih)'));
      expect(filter, contains('-2'));
    });
  });
}
