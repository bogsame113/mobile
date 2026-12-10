import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/widgets/facebook_style_media_container.dart';

void main() {
  group('feedVideoFitInBlock', () {
    test(
      'the whole video fits in the block, even before its shape is known',
      () {
        for (final aspect in [16 / 9, 4 / 3, 1.0, 0.8, 9 / 16, null]) {
          expect(
            feedVideoFitInBlock(aspect),
            BoxFit.contain,
            reason: 'aspect $aspect',
          );
        }
      },
    );

    test('landscape, square and portrait frames retain their full source', () {
      const block = Size(360, 450);
      for (final aspect in [16 / 9, 1.0, 9 / 16, 3.0]) {
        final source = Size(1000 * aspect, 1000);
        final fitted = applyBoxFit(feedVideoFitInBlock(aspect), source, block);
        expect(fitted.source, source);
        expect(fitted.destination.aspectRatio, closeTo(aspect, 0.0001));
        expect(fitted.destination.width, lessThanOrEqualTo(block.width));
        expect(fitted.destination.height, lessThanOrEqualTo(block.height));
      }
    });
  });
}
