import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/image-picker/services/custom_media_picker_service.dart';

void main() {
  group('mosaicChunks', () {
    test('splits indices into chunks of six and keeps their order', () {
      final chunks = mosaicChunks(List.generate(14, (i) => i + 100));

      expect(chunks.length, 3);
      expect(chunks[0], [100, 101, 102, 103, 104, 105]);
      expect(chunks[1], [106, 107, 108, 109, 110, 111]);
      expect(chunks[2], [112, 113]);
    });

    test('has no chunk for an empty month', () {
      expect(mosaicChunks(const []), isEmpty);
    });

    test('keeps every index exactly once', () {
      final indices = List.generate(80, (i) => i);
      final flattened = mosaicChunks(indices).expand((c) => c).toList();

      expect(flattened, indices);
    });

    test('honours a custom chunk size', () {
      expect(mosaicChunks([1, 2, 3, 4, 5], chunkSize: 2), [
        [1, 2],
        [3, 4],
        [5],
      ]);
    });
  });
}
