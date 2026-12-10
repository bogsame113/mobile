import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/image-picker/services/upload_image_resizer.dart';

void main() {
  test('large photos are scaled so the largest side is 1600, keeping the aspect ratio', () {
    final landscape = UploadImageResizer.targetSize(4032, 3024);
    expect(landscape, (width: 1600, height: 1200));
    final portrait = UploadImageResizer.targetSize(3024, 4032);
    expect(portrait, (width: 1200, height: 1600));
  });

  test('photos that are already small enough or of unknown size are left alone', () {
    expect(UploadImageResizer.targetSize(1600, 1200), isNull);
    expect(UploadImageResizer.targetSize(800, 600), isNull);
    expect(UploadImageResizer.targetSize(0, 0), isNull);
    expect(UploadImageResizer.targetSize(-5, 4000), isNull);
  });

  test('extreme aspect ratios never produce a zero side', () {
    final panorama = UploadImageResizer.targetSize(20000, 10)!;
    expect(panorama.width, 1600);
    expect(panorama.height, 1);
  });

  test('only still photo formats are resized', () {
    expect(UploadImageResizer.isResizableMimeType('image/jpeg'), isTrue);
    expect(UploadImageResizer.isResizableMimeType('IMAGE/HEIC'), isTrue);
    expect(UploadImageResizer.isResizableMimeType('image/png'), isFalse);
    expect(UploadImageResizer.isResizableMimeType('image/gif'), isFalse);
    expect(UploadImageResizer.isResizableMimeType('image/webp'), isFalse);
    expect(UploadImageResizer.isResizableMimeType(null), isFalse);
  });
}
