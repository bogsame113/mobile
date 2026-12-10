import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image_gallery_saver_plus/image_gallery_saver_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

/// Saves [bytes] to the device photo gallery under [name] and reports the
/// plugin's raw result map.
typedef GallerySaver = Future<Map> Function(Uint8List bytes, {String name});

/// Opens the OS share sheet with [files] attached.
typedef FileSharer = Future<void> Function(List<XFile> files);

/// Writes [bytes] to a temp file named [filename] and returns its path.
typedef TempFileWriter = Future<String> Function(
  String filename,
  Uint8List bytes,
);

/// Renders an invite URL to a QR PNG and performs the gallery-save /
/// share-sheet actions for it.
///
/// All plugin/IO work is injected via function typedefs (with real defaults)
/// so tests can substitute fakes instead of touching real plugins.
class InviteQrService {
  InviteQrService({
    GallerySaver? gallerySaver,
    FileSharer? fileSharer,
    TempFileWriter? tempFileWriter,
  })  : _gallerySaver = gallerySaver ?? _defaultGallerySaver,
        _fileSharer = fileSharer,
        _tempFileWriter = tempFileWriter ?? _defaultTempFileWriter;

  final GallerySaver _gallerySaver;
  // Nullable: the real default needs the invite [url] (for the share-sheet
  // caption), which is only known at `shareImage` call time, not here.
  final FileSharer? _fileSharer;
  final TempFileWriter _tempFileWriter;

  /// Renders [url] to a square PNG of [size] logical px (default 1024).
  /// Black modules on a white background (fixed, for scan reliability).
  Future<Uint8List> buildPng(String url, {double size = 1024}) async {
    final painter = QrPainter(
      data: url,
      version: QrVersions.auto,
      gapless: true,
    );

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    // White background regardless of app theme; QrPainter's own defaults
    // already paint black modules, but it leaves unpainted modules
    // transparent, so the background must be drawn explicitly.
    canvas.drawRect(
      ui.Rect.fromLTWH(0, 0, size, size),
      ui.Paint()..color = const ui.Color(0xFFFFFFFF),
    );
    painter.paint(canvas, ui.Size(size, size));

    final picture = recorder.endRecording();
    final image = await picture.toImage(size.round(), size.round());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    return data!.buffer.asUint8List();
  }

  /// Renders and saves the QR PNG to the device photo gallery.
  /// Returns true on success (result['isSuccess'] == true).
  Future<bool> saveToGallery(String url) async {
    final bytes = await buildPng(url);
    final result = await _gallerySaver(
      bytes,
      name: 'veryfyd_invite_${DateTime.now().millisecondsSinceEpoch}',
    );
    return result['isSuccess'] == true;
  }

  /// Renders the QR PNG, writes it to a temp file, and opens the OS share
  /// sheet with the image attached (text set to [url] as a fallback/caption).
  Future<void> shareImage(String url) async {
    final bytes = await buildPng(url);
    final path = await _tempFileWriter('veryfyd_invite_qr.png', bytes);
    final sharer = _fileSharer ??
        (files) => SharePlus.instance.share(
              ShareParams(files: files, text: url),
            );
    await sharer([XFile(path)]);
  }

  static Future<Map> _defaultGallerySaver(
    Uint8List bytes, {
    String name = '',
  }) async {
    final result = await ImageGallerySaverPlus.saveImage(bytes, name: name);
    return result as Map;
  }

  static Future<String> _defaultTempFileWriter(
    String filename,
    Uint8List bytes,
  ) async {
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/$filename';
    await File(path).writeAsBytes(bytes);
    return path;
  }
}
