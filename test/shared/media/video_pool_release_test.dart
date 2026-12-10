import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/media/video_pool_release.dart';

void main() {
  test('asks every registered pool to let go', () {
    var first = 0;
    var second = 0;
    void a() => first++;
    void b() => second++;
    VideoPoolRelease.register(a);
    VideoPoolRelease.register(b);

    VideoPoolRelease.releaseAll();

    expect(first, 1);
    expect(second, 1);
  });

  test('a pool registered twice is released once', () {
    var calls = 0;
    void hook() => calls++;
    VideoPoolRelease.register(hook);
    VideoPoolRelease.register(hook);

    VideoPoolRelease.releaseAll();

    expect(calls, 1);
  });

  test('a pool that fails does not stop the others', () {
    var released = 0;
    void failing() => throw StateError('already disposed');
    void working() => released++;
    VideoPoolRelease.register(failing);
    VideoPoolRelease.register(working);

    expect(VideoPoolRelease.releaseAll, returnsNormally);
    expect(released, greaterThanOrEqualTo(1));
  });
}
