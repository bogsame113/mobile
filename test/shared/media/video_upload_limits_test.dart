import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/media/video_upload_limits.dart';

void main() {
  group('VideoUploadLimits weight', () {
    test('the limit is 1 GB, in decimal bytes', () {
      expect(VideoUploadLimits.maxBytes, 1000000000);
      // Stays under the signed 32-bit boundary some native code uses.
      expect(VideoUploadLimits.maxBytes, lessThan(2147483647));
    });

    test('a video under 1 GB is accepted, whatever its length', () {
      expect(VideoUploadLimits.isTooLarge(0), isFalse);
      expect(VideoUploadLimits.isTooLarge(1), isFalse);
      expect(VideoUploadLimits.isTooLarge(500 * 1024 * 1024), isFalse);
      expect(VideoUploadLimits.isTooLarge(999999999), isFalse);
    });

    test('1 GB and above is refused', () {
      expect(VideoUploadLimits.isTooLarge(1000000000), isTrue);
      expect(VideoUploadLimits.isTooLarge(1000000001), isTrue);
      expect(VideoUploadLimits.isTooLarge(5 * 1000 * 1000 * 1000), isTrue);
    });

    test('there is no limit on the length', () {
      // The length is not part of the limits at all.
      expect(VideoUploadLimits.tooLargeMessage, isNot(contains('minute')));
    });

    test('the composer warns from 100 MB', () {
      expect(VideoUploadLimits.shouldWarn(0), isFalse);
      expect(VideoUploadLimits.shouldWarn(99 * 1024 * 1024), isFalse);
      expect(VideoUploadLimits.shouldWarn(100 * 1024 * 1024), isTrue);
      expect(VideoUploadLimits.shouldWarn(900 * 1024 * 1024), isTrue);
    });

    test('compressing on the phone stops well below the limit', () {
      expect(
        VideoUploadLimits.compressMaxSourceBytes,
        lessThan(VideoUploadLimits.maxBytes),
      );
    });
  });

  group('VideoUploadLimits send timeout', () {
    test('a small file gets the minimum', () {
      expect(VideoUploadLimits.sendTimeoutFor(0), const Duration(minutes: 5));
      expect(
        VideoUploadLimits.sendTimeoutFor(10 * 1024 * 1024),
        const Duration(minutes: 5),
      );
    });

    test('it grows with the file: one minute for every 20 MB', () {
      expect(
        VideoUploadLimits.sendTimeoutFor(100 * 1024 * 1024),
        const Duration(minutes: 5),
      );
      expect(
        VideoUploadLimits.sendTimeoutFor(120 * 1024 * 1024),
        const Duration(minutes: 6),
      );
      expect(
        VideoUploadLimits.sendTimeoutFor(VideoUploadLimits.maxBytes - 1),
        const Duration(minutes: 48),
      );
    });
  });
}
