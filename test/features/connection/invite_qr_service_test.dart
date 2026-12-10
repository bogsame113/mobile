import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:share_plus/share_plus.dart';
import 'package:veryfyd/features/connection/services/invite_qr_service.dart';

const _sampleUrl = 'https://veryfyd.com/invite/tok_abc';

// mocktail can't `implements` a function-type typedef directly, so each
// fake is a small callable contract that a Mock subclass implements; an
// instance is then assignable wherever the matching typedef is expected.
abstract class _GallerySaverContract {
  Future<Map> call(Uint8List bytes, {String name});
}

class MockGallerySaver extends Mock implements _GallerySaverContract {}

abstract class _FileSharerContract {
  Future<void> call(List<XFile> files);
}

class MockFileSharer extends Mock implements _FileSharerContract {}

abstract class _TempFileWriterContract {
  Future<String> call(String filename, Uint8List bytes);
}

class MockTempFileWriter extends Mock implements _TempFileWriterContract {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(Uint8List(0));
    registerFallbackValue(<XFile>[]);
  });

  group('InviteQrService.buildPng', () {
    test('returns non-empty PNG bytes for a sample URL', () async {
      final service = InviteQrService();
      final bytes = await service.buildPng(_sampleUrl);

      expect(bytes, isNotEmpty);
      expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]); // \x89PNG
    });

    test('decodes to a square image', () async {
      final service = InviteQrService();
      final bytes = await service.buildPng(_sampleUrl, size: 256);

      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final image = frame.image;

      expect(image.width, greaterThan(0));
      expect(image.width, image.height);
    });
  });

  group('InviteQrService.saveToGallery', () {
    test('passes the built PNG bytes to the injected gallerySaver and '
        'returns true on success', () async {
      final gallerySaver = MockGallerySaver();
      when(() => gallerySaver(any(), name: any(named: 'name')))
          .thenAnswer((_) async => {'isSuccess': true});
      final service = InviteQrService(gallerySaver: gallerySaver.call);

      final result = await service.saveToGallery(_sampleUrl);

      expect(result, isTrue);
      final captured = verify(
        () => gallerySaver(
          captureAny(),
          name: captureAny(named: 'name'),
        ),
      ).captured;
      final receivedBytes = captured[0] as Uint8List;
      final receivedName = captured[1] as String;
      expect(receivedBytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
      expect(receivedName, isNotEmpty);
    });

    test('returns false when the gallerySaver reports failure', () async {
      final gallerySaver = MockGallerySaver();
      when(() => gallerySaver(any(), name: any(named: 'name')))
          .thenAnswer((_) async => {'isSuccess': false});
      final service = InviteQrService(gallerySaver: gallerySaver.call);

      final result = await service.saveToGallery(_sampleUrl);

      expect(result, isFalse);
    });
  });

  group('InviteQrService.shareImage', () {
    test('writes a temp file then shares exactly one XFile at that path',
        () async {
      const tempPath = '/tmp/veryfyd_invite_qr.png';
      final tempFileWriter = MockTempFileWriter();
      final fileSharer = MockFileSharer();
      when(() => tempFileWriter(any(), any()))
          .thenAnswer((_) async => tempPath);
      when(() => fileSharer(any())).thenAnswer((_) async {});

      final service = InviteQrService(
        tempFileWriter: tempFileWriter.call,
        fileSharer: fileSharer.call,
      );

      await service.shareImage(_sampleUrl);

      final writerArgs = verify(
        () => tempFileWriter(captureAny(), captureAny()),
      ).captured;
      final writtenFilename = writerArgs[0] as String;
      final writtenBytes = writerArgs[1] as Uint8List;
      expect(writtenFilename, 'veryfyd_invite_qr.png');
      expect(writtenBytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);

      final sharedFiles = verify(
        () => fileSharer(captureAny()),
      ).captured.single as List<XFile>;
      expect(sharedFiles, hasLength(1));
      expect(sharedFiles.single.path, tempPath);
    });
  });
}
