import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/utils/image_cache_key.dart';

/// Where the main face is in a picture, as fractions of its width and height.
class PhotoFocus {
  const PhotoFocus({
    required this.centerX,
    required this.centerY,
    required this.imageAspect,
  });

  /// Centre of the face, 0 to 1 across and down the picture.
  final double centerX;
  final double centerY;

  /// Picture width divided by its height.
  final double imageAspect;

  /// The alignment that keeps the face in view when the picture is covered
  /// into a box of [box] (`BoxFit.cover`). The face is put at [faceAt] of the
  /// box's height (a little above the middle, to leave room for the hair)
  /// and halfway across.
  Alignment alignmentFor(Size box, {double faceAt = 0.42}) {
    if (box.width <= 0 || box.height <= 0 || imageAspect <= 0) {
      return Alignment.center;
    }
    // The picture laid out with a height of 1, then scaled to cover the box.
    final scale = math.max(box.width / imageAspect, box.height);
    final scaledWidth = imageAspect * scale;
    final scaledHeight = scale;
    return Alignment(
      _align(centerX * scaledWidth, box.width, scaledWidth, 0.5),
      _align(centerY * scaledHeight, box.height, scaledHeight, faceAt),
    );
  }

  /// One axis: where the window must start to put the face at [at] of the
  /// box, as an alignment from -1 (start) to 1 (end).
  static double _align(
    double face,
    double boxLength,
    double scaledLength,
    double at,
  ) {
    final overflow = scaledLength - boxLength;
    if (overflow <= 0.5) return 0;
    final offset = (face - boxLength * at).clamp(0.0, overflow);
    return 2 * offset / overflow - 1;
  }

  String encode() => '$centerX,$centerY,$imageAspect';

  static PhotoFocus? tryDecode(String value) {
    final parts = value.split(',');
    if (parts.length != 3) return null;
    final numbers = parts.map(double.tryParse).toList();
    if (numbers.any((n) => n == null || !n.isFinite)) return null;
    return PhotoFocus(
      centerX: numbers[0]!,
      centerY: numbers[1]!,
      imageAspect: numbers[2]!,
    );
  }
}

/// Finds the face in a picture file. Null when there is none.
abstract class FaceCenterFinder {
  Future<PhotoFocus?> find(File file);
}

/// Detection by the phone's own face finder (Vision on iOS, the framework's
/// `FaceDetector` on Android), through the `veryfyd/face_focus` channel.
/// Nothing leaves the phone, and no extra library is bundled.
///
/// The native side answers `{centerX, centerY, faceWidth, imageAspect}`, all as
/// fractions of the picture (the aspect as width over height), `null` when
/// there is no face, and an error when it could not check.
class PlatformFaceCenterFinder implements FaceCenterFinder {
  const PlatformFaceCenterFinder();

  static const MethodChannel _channel = MethodChannel('veryfyd/face_focus');

  /// Faces narrower than this share of the picture are too small to frame.
  static const double _minFaceShare = 0.08;

  @override
  Future<PhotoFocus?> find(File file) async {
    final result = await _channel.invokeMapMethod<String, Object?>('detect', {
      'path': file.path,
    });
    if (result == null) return null;

    double read(String key) {
      final value = result[key];
      if (value is! num || !value.isFinite) {
        throw FormatException('Face finder answered without "$key".');
      }
      return value.toDouble();
    }

    if (read('faceWidth') < _minFaceShare) return null;
    final aspect = read('imageAspect');
    if (aspect <= 0) return null;
    return PhotoFocus(
      centerX: read('centerX').clamp(0.0, 1.0),
      centerY: read('centerY').clamp(0.0, 1.0),
      imageAspect: aspect,
    );
  }
}

/// Keeps the face in view when a profile photo is cropped to fit its box.
///
/// The picture is checked once, on the device, the first time it is shown; the
/// result (a face position, or "no face") is remembered for the session and
/// across restarts. Until it is known, and for pictures with no face, the
/// photo is cropped towards the top, where the face usually is.
class ProfilePhotoFocusService {
  ProfilePhotoFocusService({
    FaceCenterFinder? finder,
    Future<File> Function(String url)? loadFile,
    Future<SharedPreferences> Function()? preferences,
  }) : _finder = finder ?? const PlatformFaceCenterFinder(),
       _loadFile = loadFile ?? _downloadFile,
       _preferences = preferences ?? SharedPreferences.getInstance;

  static final ProfilePhotoFocusService instance = ProfilePhotoFocusService();

  /// Used until the face is found, and when there is none.
  static const Alignment fallbackAlignment = Alignment(0, -0.6);

  static const String _storagePrefix = 'profile_photo_focus_v1/';
  static const String _noFace = 'none';

  final FaceCenterFinder _finder;
  final Future<File> Function(String url) _loadFile;
  final Future<SharedPreferences> Function() _preferences;

  /// A checked picture: null value means it has no usable face.
  final Map<String, PhotoFocus?> _known = <String, PhotoFocus?>{};
  final Map<String, Future<PhotoFocus?>> _inFlight =
      <String, Future<PhotoFocus?>>{};

  /// Pictures the check failed on (no network, no plugin); not tried again
  /// until the app restarts, so a failing check never repeats.
  final Set<String> _failed = <String>{};

  static Future<File> _downloadFile(String url) => CachedNetworkImageProvider
      .defaultCacheManager
      .getSingleFile(url, key: stableImageCacheKey(url));

  /// Whether [fileId] was already checked, and what was found.
  bool isKnown(String fileId) => _known.containsKey(fileId);

  PhotoFocus? knownFocus(String fileId) => _known[fileId];

  /// The face in [fileId]'s picture, which is at [imageUrl]; null when there
  /// is none or it could not be checked.
  Future<PhotoFocus?> focusFor({
    required String fileId,
    required String imageUrl,
  }) {
    if (fileId.isEmpty || imageUrl.isEmpty) return Future.value(null);
    if (_known.containsKey(fileId)) return Future.value(_known[fileId]);
    if (_failed.contains(fileId)) return Future.value(null);
    return _inFlight[fileId] ??= _resolve(fileId, imageUrl).whenComplete(() {
      // A block body: returning the removed future would make this wait for itself.
      _inFlight.remove(fileId);
    });
  }

  Future<PhotoFocus?> _resolve(String fileId, String imageUrl) async {
    try {
      final prefs = await _preferences();
      final stored = prefs.getString('$_storagePrefix$fileId');
      if (stored == _noFace) {
        _known[fileId] = null;
        return null;
      }
      final storedFocus = stored == null ? null : PhotoFocus.tryDecode(stored);
      if (storedFocus != null) {
        _known[fileId] = storedFocus;
        return storedFocus;
      }

      final focus = await _finder.find(await _loadFile(imageUrl));
      _known[fileId] = focus;
      await prefs.setString(
        '$_storagePrefix$fileId',
        focus == null ? _noFace : focus.encode(),
      );
      return focus;
    } catch (_) {
      _failed.add(fileId);
      return null;
    }
  }
}
