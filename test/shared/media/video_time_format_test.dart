import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/media/video_time_format.dart';

void main() {
  group('formatVideoTime', () {
    test('shows minutes and seconds', () {
      expect(formatVideoTime(Duration.zero), '0:00');
      expect(formatVideoTime(const Duration(seconds: 7)), '0:07');
      expect(formatVideoTime(const Duration(seconds: 59)), '0:59');
      expect(formatVideoTime(const Duration(minutes: 1)), '1:00');
      expect(
        formatVideoTime(const Duration(minutes: 12, seconds: 45)),
        '12:45',
      );
    });

    test('keeps counting minutes below one hour', () {
      expect(
        formatVideoTime(const Duration(minutes: 59, seconds: 59)),
        '59:59',
      );
    });

    test('adds hours from one hour, so long videos stay readable', () {
      expect(formatVideoTime(const Duration(hours: 1)), '1:00:00');
      expect(
        formatVideoTime(const Duration(hours: 2, minutes: 5, seconds: 9)),
        '2:05:09',
      );
    });

    test('drops fractions of a second', () {
      expect(formatVideoTime(const Duration(milliseconds: 1999)), '0:01');
    });

    test('a negative time is shown as zero', () {
      expect(formatVideoTime(const Duration(seconds: -5)), '0:00');
    });
  });
}
