import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/media/video_stream_support.dart';
import 'package:video_player/video_player.dart';

void main() {
  group('VideoStreamSupport.isLikelyLowResolutionDimensions', () {
    test('returns true for clearly soft playback sizes', () {
      expect(
        VideoStreamSupport.isLikelyLowResolutionDimensions(480, 360),
        isTrue,
      );
      expect(
        VideoStreamSupport.isLikelyLowResolutionDimensions(480, 854),
        isTrue,
      );
    });

    test('returns false for HD-sized playback', () {
      expect(
        VideoStreamSupport.isLikelyLowResolutionDimensions(720, 1280),
        isFalse,
      );
      expect(
        VideoStreamSupport.isLikelyLowResolutionDimensions(1080, 1920),
        isFalse,
      );
    });
  });

  group('VideoStreamSupport.preferredFeedBoxFitForDimensions', () {
    test('uses contain for landscape video to avoid unnecessary zooming', () {
      expect(
        VideoStreamSupport.preferredFeedBoxFitForDimensions(1280, 720),
        BoxFit.contain,
      );
    });

    test('uses contain for low-resolution portrait playback', () {
      expect(
        VideoStreamSupport.preferredFeedBoxFitForDimensions(480, 854),
        BoxFit.contain,
      );
    });

    test(
      'keeps cover for portrait HD playback unless aspect ratio is forced',
      () {
        expect(
          VideoStreamSupport.preferredFeedBoxFitForDimensions(720, 1280),
          BoxFit.cover,
        );
        expect(
          VideoStreamSupport.preferredFeedBoxFitForDimensions(
            720,
            1280,
            preserveAspectRatio: true,
          ),
          BoxFit.contain,
        );
      },
    );
  });

  group('VideoStreamSupport.shouldPromoteCandidatePlayback', () {
    const lowBaseline = VideoPlayerValue(
      duration: Duration(seconds: 10),
      size: Size(133, 240),
      isInitialized: true,
    );

    test('promotes a clearly sharper candidate', () {
      const sharperCandidate = VideoPlayerValue(
        duration: Duration(seconds: 10),
        size: Size(720, 1280),
        isInitialized: true,
      );

      expect(
        VideoStreamSupport.shouldPromoteCandidatePlayback(
          candidate: sharperCandidate,
          baseline: lowBaseline,
        ),
        isTrue,
      );
    });

    test('rejects a candidate that is still worse than the current source', () {
      const softerCandidate = VideoPlayerValue(
        duration: Duration(seconds: 10),
        size: Size(120, 216),
        isInitialized: true,
      );

      expect(
        VideoStreamSupport.shouldPromoteCandidatePlayback(
          candidate: softerCandidate,
          baseline: lowBaseline,
        ),
        isFalse,
      );
    });

    test('keeps current source when candidate improvement is negligible', () {
      const marginalCandidate = VideoPlayerValue(
        duration: Duration(seconds: 10),
        size: Size(150, 270),
        isInitialized: true,
      );

      expect(
        VideoStreamSupport.shouldPromoteCandidatePlayback(
          candidate: marginalCandidate,
          baseline: lowBaseline,
        ),
        isFalse,
      );
    });
  });
}
