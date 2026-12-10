import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/features/profile/utils/profile_photo_focus.dart';

class _Finder implements FaceCenterFinder {
  _Finder(this.answer);

  PhotoFocus? answer;
  Object? error;
  int calls = 0;

  @override
  Future<PhotoFocus?> find(File file) async {
    calls++;
    if (error != null) throw error!;
    return answer;
  }
}

void main() {
  group('PhotoFocus.alignmentFor', () {
    // A 4:5 portrait photo in the wide box of the profile header.
    const box = Size(334, 215);

    test('a face near the top keeps the top of the photo in view', () {
      const focus = PhotoFocus(centerX: 0.5, centerY: 0.25, imageAspect: 0.8);
      final alignment = focus.alignmentFor(box);

      expect(alignment.x, 0);
      expect(alignment.y, closeTo(-0.86, 0.01));
    });

    test('a face low in the photo moves the crop down to it', () {
      const focus = PhotoFocus(centerX: 0.5, centerY: 0.7, imageAspect: 0.8);

      expect(focus.alignmentFor(box).y, closeTo(1, 0.01));
    });

    test('centred crop is not forced when the whole photo fits the box', () {
      const focus = PhotoFocus(centerX: 0.3, centerY: 0.3, imageAspect: 1.55);

      expect(focus.alignmentFor(box), Alignment.center);
    });

    test('a wide photo in a tall box is moved sideways to the face', () {
      const focus = PhotoFocus(centerX: 0.2, centerY: 0.5, imageAspect: 2);
      final alignment = focus.alignmentFor(const Size(200, 300));

      expect(alignment.y, 0);
      expect(alignment.x, lessThan(-0.5));
    });

    test('the alignment always stays within -1 to 1', () {
      for (final y in [0.0, 0.1, 0.5, 0.9, 1.0]) {
        for (final x in [0.0, 0.5, 1.0]) {
          final alignment = PhotoFocus(
            centerX: x,
            centerY: y,
            imageAspect: 0.6,
          ).alignmentFor(box);
          expect(alignment.x, inInclusiveRange(-1, 1));
          expect(alignment.y, inInclusiveRange(-1, 1));
        }
      }
    });

    test('an unusable box or aspect gives the centre', () {
      const focus = PhotoFocus(centerX: 0.5, centerY: 0.2, imageAspect: 0.8);

      expect(focus.alignmentFor(Size.zero), Alignment.center);
      expect(
        const PhotoFocus(
          centerX: 0.5,
          centerY: 0.2,
          imageAspect: 0,
        ).alignmentFor(box),
        Alignment.center,
      );
    });

    test('is stored and read back', () {
      const focus = PhotoFocus(centerX: 0.4, centerY: 0.3, imageAspect: 0.75);
      final decoded = PhotoFocus.tryDecode(focus.encode())!;

      expect(decoded.centerX, 0.4);
      expect(decoded.centerY, 0.3);
      expect(decoded.imageAspect, 0.75);
      expect(PhotoFocus.tryDecode('garbage'), isNull);
      expect(PhotoFocus.tryDecode('a,b,c'), isNull);
    });
  });

  group('PlatformFaceCenterFinder', () {
    const channel = MethodChannel('veryfyd/face_focus');
    const finder = PlatformFaceCenterFinder();

    setUp(TestWidgetsFlutterBinding.ensureInitialized);

    void answer(Future<Object?> Function(MethodCall call) handler) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, handler);
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
    }

    test('asks the phone about the file and reads the face', () async {
      MethodCall? asked;
      answer((call) async {
        asked = call;
        return {
          'centerX': 0.5,
          'centerY': 0.16,
          'faceWidth': 0.17,
          'imageAspect': 0.79,
        };
      });

      final focus = await finder.find(File('/photos/me.jpg'));

      expect(asked?.method, 'detect');
      expect(asked?.arguments, {'path': '/photos/me.jpg'});
      expect(focus?.centerX, 0.5);
      expect(focus?.centerY, 0.16);
      expect(focus?.imageAspect, 0.79);
    });

    test('no face is null', () async {
      answer((_) async => null);

      expect(await finder.find(File('a.jpg')), isNull);
    });

    test('a face too small to frame is ignored', () async {
      answer(
        (_) async => {
          'centerX': 0.5,
          'centerY': 0.5,
          'faceWidth': 0.03,
          'imageAspect': 1.0,
        },
      );

      expect(await finder.find(File('a.jpg')), isNull);
    });

    test('a position outside the picture is held inside it', () async {
      answer(
        (_) async => {
          'centerX': 1.2,
          'centerY': -0.1,
          'faceWidth': 0.2,
          'imageAspect': 1.0,
        },
      );

      final focus = await finder.find(File('a.jpg'));

      expect(focus?.centerX, 1.0);
      expect(focus?.centerY, 0.0);
    });

    test('an incomplete answer is an error, not "no face"', () async {
      answer((_) async => {'centerX': 0.5});

      await expectLater(
        finder.find(File('a.jpg')),
        throwsA(isA<FormatException>()),
      );
    });

    test('a failed check is an error, not "no face"', () async {
      answer((_) async => throw PlatformException(code: 'detect_failed'));

      await expectLater(
        finder.find(File('a.jpg')),
        throwsA(isA<PlatformException>()),
      );
    });

    test('a phone without the channel is an error', () async {
      await expectLater(
        finder.find(File('a.jpg')),
        throwsA(isA<MissingPluginException>()),
      );
    });
  });

  group('ProfilePhotoFocusService', () {
    late _Finder finder;
    late int downloads;
    late ProfilePhotoFocusService service;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      finder = _Finder(
        const PhotoFocus(centerX: 0.5, centerY: 0.3, imageAspect: 0.8),
      );
      downloads = 0;
      service = _service(finder, () => downloads++);
    });

    test('checks a photo once and remembers the answer', () async {
      final first = await service.focusFor(
        fileId: 'a',
        imageUrl: 'https://x/a',
      );
      final second = await service.focusFor(
        fileId: 'a',
        imageUrl: 'https://x/a?sig=new',
      );

      expect(first?.centerY, 0.3);
      expect(second, same(first));
      expect(finder.calls, 1);
      expect(downloads, 1);
      expect(service.isKnown('a'), isTrue);
    });

    test('asks once when two screens ask at the same time', () async {
      final both = await Future.wait([
        service.focusFor(fileId: 'a', imageUrl: 'https://x/a'),
        service.focusFor(fileId: 'a', imageUrl: 'https://x/a'),
      ]);

      expect(both.first, same(both.last));
      expect(finder.calls, 1);
    });

    test('a photo with no face is remembered as that', () async {
      finder.answer = null;

      expect(
        await service.focusFor(fileId: 'a', imageUrl: 'https://x/a'),
        isNull,
      );
      expect(
        await service.focusFor(fileId: 'a', imageUrl: 'https://x/a'),
        isNull,
      );

      expect(service.isKnown('a'), isTrue);
      expect(service.knownFocus('a'), isNull);
      expect(finder.calls, 1);
    });

    test('the answer survives a restart without checking again', () async {
      await service.focusFor(fileId: 'a', imageUrl: 'https://x/a');

      final restarted = _service(finder, () => downloads++);
      final focus = await restarted.focusFor(
        fileId: 'a',
        imageUrl: 'https://x/a',
      );

      expect(focus?.centerY, 0.3);
      expect(finder.calls, 1);
      expect(downloads, 1);
    });

    test(
      'a failed check is not repeated and is not remembered as "no face"',
      () async {
        finder.error = Exception('no plugin');

        expect(
          await service.focusFor(fileId: 'a', imageUrl: 'https://x/a'),
          isNull,
        );
        expect(
          await service.focusFor(fileId: 'a', imageUrl: 'https://x/a'),
          isNull,
        );
        expect(finder.calls, 1);
        expect(service.isKnown('a'), isFalse);

        final restarted = _service(finder, () => downloads++);
        finder.error = null;
        expect(
          (await restarted.focusFor(
            fileId: 'a',
            imageUrl: 'https://x/a',
          ))?.centerY,
          0.3,
        );
      },
    );

    test('nothing is checked without a photo', () async {
      expect(
        await service.focusFor(fileId: '', imageUrl: 'https://x/a'),
        isNull,
      );
      expect(await service.focusFor(fileId: 'a', imageUrl: ''), isNull);
      expect(finder.calls, 0);
    });
  });
}

ProfilePhotoFocusService _service(_Finder finder, void Function() onDownload) {
  return ProfilePhotoFocusService(
    finder: finder,
    loadFile: (url) async {
      onDownload();
      return File('unused');
    },
  );
}
