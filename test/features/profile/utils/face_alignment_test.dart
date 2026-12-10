import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/profile/utils/face_alignment.dart';

void main() {
  group('faceOvalRect', () {
    test('a phone area gets a centred 1.3 oval at 72% of the width', () {
      final oval = faceOvalRect(const Size(390, 600));

      expect(oval.width, closeTo(280.8, 0.01));
      expect(oval.height / oval.width, closeTo(1.3, 0.001));
      expect(oval.center.dx, closeTo(195, 0.01));
      expect(oval.center.dy, closeTo(270, 0.01));
    });

    test('a short, wide area caps the oval by height and keeps it inside', () {
      const area = Size(800, 500);
      final oval = faceOvalRect(area);

      expect(oval.height, closeTo(310, 0.01));
      expect(oval.height / oval.width, closeTo(1.3, 0.001));
      expect((Offset.zero & area).contains(oval.topLeft), isTrue);
      expect((Offset.zero & area).contains(oval.bottomRight), isTrue);
    });
  });

  group('classifyFace', () {
    // The camera image exactly fills the area, so image and screen points match.
    const area = Size(300, 400);
    const image = Size(300, 400);
    final oval = Rect.fromCenter(
      center: const Offset(150, 180),
      width: 200,
      height: 260,
    );

    FaceGuideState classify(
      List<Rect> faces, {
      double brightness = 120,
      Size imageSize = image,
    }) => classifyFace(
      faces: faces,
      imageSize: imageSize,
      area: area,
      oval: oval,
      brightness: brightness,
    );

    Rect faceAt(double centerX, double centerY, double width) =>
        Rect.fromCenter(
          center: Offset(centerX, centerY),
          width: width,
          height: width * 1.2,
        );

    test('a dark frame asks for light before anything else', () {
      expect(
        classify([faceAt(150, 180, 150)], brightness: 40),
        FaceGuideState.tooDark,
      );
    });

    test('no face and two faces both ask to centre the face', () {
      expect(classify([]), FaceGuideState.noFace);
      expect(
        classify([faceAt(120, 180, 150), faceAt(180, 180, 150)]),
        FaceGuideState.noFace,
      );
    });

    test('a face well away from the oval centre is off centre', () {
      expect(classify([faceAt(240, 180, 150)]), FaceGuideState.offCenter);
      // Its mirror image: the front camera's flip does not change the result.
      expect(classify([faceAt(60, 180, 150)]), FaceGuideState.offCenter);
    });

    test('a small face is too far and a huge face is too close', () {
      expect(classify([faceAt(150, 180, 90)]), FaceGuideState.tooFar);
      expect(classify([faceAt(150, 180, 200)]), FaceGuideState.tooClose);
    });

    test('a centred face of the right size is aligned', () {
      expect(classify([faceAt(150, 180, 150)]), FaceGuideState.aligned);
    });

    test('a wider camera image is cropped at the sides, as on screen', () {
      // 600x400 covers 300x400 at scale 1, cropping 150 on each side.
      expect(
        classify([faceAt(300, 180, 150)], imageSize: const Size(600, 400)),
        FaceGuideState.aligned,
      );
      expect(
        classify([faceAt(150, 180, 150)], imageSize: const Size(600, 400)),
        FaceGuideState.offCenter,
      );
    });

    test('a smaller camera image is scaled up to cover the area', () {
      // 150x200 covers 300x400 at scale 2.
      expect(
        classify([faceAt(75, 90, 75)], imageSize: const Size(150, 200)),
        FaceGuideState.aligned,
      );
    });
  });

  group('faceGuideMessage', () {
    test('every state has its instruction', () {
      expect(
        faceGuideMessage(null),
        'Center your head in the oval and keep your face well lit.',
      );
      expect(
        faceGuideMessage(FaceGuideState.tooDark),
        'Keep your face well lit.',
      );
      expect(
        faceGuideMessage(FaceGuideState.noFace),
        'Center your face in the oval.',
      );
      expect(
        faceGuideMessage(FaceGuideState.offCenter),
        'Center your face in the oval.',
      );
      expect(
        faceGuideMessage(FaceGuideState.tooFar),
        'Move closer to the camera.',
      );
      expect(faceGuideMessage(FaceGuideState.tooClose), 'Move back a little.');
      expect(faceGuideMessage(FaceGuideState.aligned), 'Perfect, now smile!');
    });
  });

  test('faceGuideColor: yellow when off, green when aligned, else white70', () {
    expect(faceGuideColor(null), const Color(0xFFFFC629));
    expect(faceGuideColor(FaceGuideState.aligned), const Color(0xFF00C853));
    expect(faceGuideColor(FaceGuideState.tooFar), const Color(0xB3FFFFFF));
  });

  group('grayThumbnail', () {
    test('samples the luma plane of a YUV frame, skipping row padding', () {
      // 4x4 frame, 6 bytes per row (2 padding bytes), then chroma bytes.
      // Step 2 samples rows 0 and 2, so the row offset is exercised too.
      final bytes = Uint8List.fromList([
        10, 20, 30, 40, 0, 0, //
        50, 60, 70, 80, 0, 0, //
        90, 100, 110, 120, 0, 0, //
        130, 140, 150, 160, 0, 0, //
        99, 99, 99, 99, 99, 99,
      ]);

      final thumb = grayThumbnail(
        bytes: bytes,
        width: 4,
        height: 4,
        bytesPerRow: 6,
        bgra: false,
        step: 2,
      );

      expect(thumb.width, 2);
      expect(thumb.height, 2);
      expect(thumb.pixels, [10, 30, 90, 110]);
    });

    test('turns BGRA pixels into luma', () {
      // One white, one pure blue, one pure green, one pure red pixel.
      final bytes = Uint8List.fromList([
        255, 255, 255, 255, //
        255, 0, 0, 255, //
        0, 255, 0, 255, //
        0, 0, 255, 255,
      ]);

      final thumb = grayThumbnail(
        bytes: bytes,
        width: 4,
        height: 1,
        bytesPerRow: 16,
        bgra: true,
        step: 1,
      );

      expect(thumb.pixels, [255, 29, 150, 76]);
    });
  });

  group('grayThumbnail BGRA stepping', () {
    test('samples later rows and columns of a padded BGRA frame', () {
      // 4x4 frame, 20 bytes per row (4 padding bytes). Each pixel is a gray
      // of 10 * (row * 4 + column), so the luma equals that value.
      final bytes = Uint8List(4 * 20);
      for (var r = 0; r < 4; r++) {
        for (var c = 0; c < 4; c++) {
          final v = 10 * (r * 4 + c);
          final i = r * 20 + c * 4;
          bytes.setRange(i, i + 4, [v, v, v, 255]);
        }
      }

      final thumb = grayThumbnail(
        bytes: bytes,
        width: 4,
        height: 4,
        bytesPerRow: 20,
        bgra: true,
        step: 2,
      );

      expect((thumb.width, thumb.height), (2, 2));
      // Pixels (0,0), (0,2), (2,0), (2,2) as (row, column).
      expect(thumb.pixels, [0, 20, 80, 100]);
    });
  });

  group('rotateGray', () {
    // 3 wide, 2 tall:
    // 1 2 3
    // 4 5 6
    final image = (
      pixels: Uint8List.fromList([1, 2, 3, 4, 5, 6]),
      width: 3,
      height: 2,
    );

    test('90 degrees clockwise', () {
      final turned = rotateGray(image, 90);

      expect((turned.width, turned.height), (2, 3));
      expect(turned.pixels, [4, 1, 5, 2, 6, 3]);
    });

    test('270 degrees clockwise', () {
      final turned = rotateGray(image, 270);

      expect((turned.width, turned.height), (2, 3));
      expect(turned.pixels, [3, 6, 2, 5, 1, 4]);
    });

    test('180 degrees and no turn', () {
      expect(rotateGray(image, 180).pixels, [6, 5, 4, 3, 2, 1]);
      expect(identical(rotateGray(image, 0), image), isTrue);
    });
  });

  test('meanBrightness averages the pixels; empty is dark', () {
    expect(meanBrightness(Uint8List.fromList([0, 100, 200])), 100);
    expect(meanBrightness(Uint8List(0)), 0);
  });

  group('FaceGuideStabilizer', () {
    test('the first state shows at once', () {
      expect(
        FaceGuideStabilizer().add(FaceGuideState.tooFar),
        FaceGuideState.tooFar,
      );
    });

    test('a single different result is ignored', () {
      final stabilizer = FaceGuideStabilizer()..add(FaceGuideState.aligned);

      expect(stabilizer.add(FaceGuideState.noFace), FaceGuideState.aligned);
      expect(stabilizer.add(FaceGuideState.aligned), FaceGuideState.aligned);
      expect(stabilizer.add(FaceGuideState.noFace), FaceGuideState.aligned);
    });

    test('the same new result twice in a row switches', () {
      final stabilizer = FaceGuideStabilizer()..add(FaceGuideState.aligned);

      stabilizer.add(FaceGuideState.tooClose);

      expect(stabilizer.add(FaceGuideState.tooClose), FaceGuideState.tooClose);
    });
  });
}
