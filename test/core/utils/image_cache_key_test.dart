import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/core/utils/image_cache_key.dart';

void main() {
  const base = 'https://dev-blob.veryfyd.com/user/abc/def';

  test('signed URLs with different signatures share one cache key', () {
    final first = stableImageCacheKey(
      '$base?sv=2024-11-04&se=2026-10-09T10%3A00%3A00Z&sp=r&sig=AAA',
    );
    final second = stableImageCacheKey(
      '$base?sv=2024-11-04&se=2026-10-09T11%3A00%3A00Z&sp=r&sig=BBB',
    );
    expect(first, second);
    expect(first, base);
  });

  test('different images keep different keys', () {
    expect(
      stableImageCacheKey('$base?sv=1&sig=1'),
      isNot(
        stableImageCacheKey(
          'https://dev-blob.veryfyd.com/user/abc/other?sv=1&sig=1',
        ),
      ),
    );
  });

  test('URLs without a signature keep their full URL, query included', () {
    const external = 'https://example.com/image.php?id=1';
    expect(stableImageCacheKey(external), external);
    expect(
      stableImageCacheKey('https://example.com/image.php?id=2'),
      isNot(stableImageCacheKey(external)),
    );
  });

  test('plain and unparsable inputs are returned unchanged', () {
    expect(stableImageCacheKey(base), base);
    expect(stableImageCacheKey('not a url'), 'not a url');
    expect(stableImageCacheKey(''), '');
  });

  test('a non-Azure URL that merely has a sig parameter keeps its full URL', () {
    const one = 'https://img.example.com/render?id=1&sig=abc';
    const two = 'https://img.example.com/render?id=2&sig=abc';
    expect(stableImageCacheKey(one), one);
    expect(stableImageCacheKey(one), isNot(stableImageCacheKey(two)));
  });

  test('non-SAS query parameters next to a SAS stay in the key', () {
    expect(
      stableImageCacheKey('$base?v=1&sv=2024-11-04&sig=a'),
      '$base?v=1',
    );
    expect(
      stableImageCacheKey('$base?v=1&sv=2024-11-04&sig=a'),
      isNot(stableImageCacheKey('$base?v=2&sv=2024-11-04&sig=b')),
    );
  });

  test('a malformed percent sequence in the query never throws', () {
    const legacy = 'https://x.com/a.png?name=caf%E9';
    expect(stableImageCacheKey(legacy), legacy);
    const bad = 'https://x.com/a.png?name=%zz&sv=1&sig=2';
    expect(() => stableImageCacheKey(bad), returnsNormally);
  });
}
