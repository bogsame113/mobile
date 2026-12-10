import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/home/utils/feed_header_visibility.dart';

void main() {
  group('feedHeaderVisibleAfterScroll', () {
    test('keeps the header on a feed too short to scroll once it is hidden', () {
      // Two posts: the list overflows a 556 px viewport by only 150 px.
      final isVisible = feedHeaderVisibleAfterScroll(
        isVisible: true,
        pixels: 130,
        previousPixels: 100,
        maxScrollExtent: 150,
        viewportDimension: 556,
      );

      expect(isVisible, isTrue);
    });

    test('keeps the header on a feed that scrolls less than one screen', () {
      final isVisible = feedHeaderVisibleAfterScroll(
        isVisible: true,
        pixels: 130,
        previousPixels: 100,
        maxScrollExtent: 400,
        viewportDimension: 556,
      );

      expect(isVisible, isTrue);
    });

    test('hides the header on a feed that scrolls more than one screen', () {
      final isVisible = feedHeaderVisibleAfterScroll(
        isVisible: true,
        pixels: 130,
        previousPixels: 100,
        maxScrollExtent: 700,
        viewportDimension: 556,
      );

      expect(isVisible, isFalse);
    });

    test('hides the header when scrolling down near the end of a long feed', () {
      final isVisible = feedHeaderVisibleAfterScroll(
        isVisible: true,
        pixels: 4950,
        previousPixels: 4900,
        maxScrollExtent: 5000,
        viewportDimension: 556,
      );

      expect(isVisible, isFalse);
    });

    test('hides the header when scrolling down a long feed', () {
      final isVisible = feedHeaderVisibleAfterScroll(
        isVisible: true,
        pixels: 400,
        previousPixels: 370,
        maxScrollExtent: 5000,
        viewportDimension: 556,
      );

      expect(isVisible, isFalse);
    });

    test('stays hidden while scrolling further down with the header hidden', () {
      // With the header hidden the viewport is taller, so the remaining
      // scroll extent can drop below it without the feed being short.
      final isVisible = feedHeaderVisibleAfterScroll(
        isVisible: false,
        pixels: 300,
        previousPixels: 270,
        maxScrollExtent: 390,
        viewportDimension: 766,
      );

      expect(isVisible, isFalse);
    });

    test('shows the header again when scrolling up', () {
      final isVisible = feedHeaderVisibleAfterScroll(
        isVisible: false,
        pixels: 370,
        previousPixels: 400,
        maxScrollExtent: 4790,
        viewportDimension: 766,
      );

      expect(isVisible, isTrue);
    });

    test('shows the header when scrolling up with little left to scroll', () {
      // Four posts with the header hidden: less than one screen left to scroll.
      final isVisible = feedHeaderVisibleAfterScroll(
        isVisible: false,
        pixels: 250,
        previousPixels: 300,
        maxScrollExtent: 483,
        viewportDimension: 767,
      );

      expect(isVisible, isTrue);
    });

    test('shows the header at the top of the list', () {
      final isVisible = feedHeaderVisibleAfterScroll(
        isVisible: false,
        pixels: 0,
        previousPixels: 5,
        maxScrollExtent: 4790,
        viewportDimension: 766,
      );

      expect(isVisible, isTrue);
    });

    test('ignores small scroll movements', () {
      final afterSmallScrollDown = feedHeaderVisibleAfterScroll(
        isVisible: true,
        pixels: 405,
        previousPixels: 400,
        maxScrollExtent: 5000,
        viewportDimension: 556,
      );
      final afterSmallScrollUp = feedHeaderVisibleAfterScroll(
        isVisible: false,
        pixels: 395,
        previousPixels: 400,
        maxScrollExtent: 4790,
        viewportDimension: 766,
      );

      expect(afterSmallScrollDown, isTrue);
      expect(afterSmallScrollUp, isFalse);
    });

    test('acts on a move of more than 15 px but not on one of exactly 15 px', () {
      bool afterScrollDownBy(double delta) => feedHeaderVisibleAfterScroll(
        isVisible: true,
        pixels: 400 + delta,
        previousPixels: 400,
        maxScrollExtent: 5000,
        viewportDimension: 556,
      );

      expect(afterScrollDownBy(15), isTrue);
      expect(afterScrollDownBy(16), isFalse);
    });
  });
}
