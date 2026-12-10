import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:wechat_assets_picker/wechat_assets_picker.dart';

/// Shrinks very large photos before they are uploaded.
///
/// Phone photos are 3-12 MB and thousands of pixels wide, but the app never shows more than
/// ~1080 px, so uploading the original only costs the user's data plan and every later download.
/// Only still photos (JPEG/HEIC) are touched: PNG may carry transparency, GIF/WebP may be
/// animated, and videos are not images. Any failure falls back to the original file.
class UploadImageResizer {
  const UploadImageResizer._();

  static const int maxDimension = 1600;
  static const int jpegQuality = 85;
  static const Duration resizeTimeout = Duration(seconds: 20);
  static const _resizableMimeTypes = {
    'image/jpeg',
    'image/jpg',
    'image/heic',
    'image/heif',
  };

  /// Size to resize to (largest side [max], aspect ratio kept), or null when the image is already
  /// small enough or the size is unknown.
  @visibleForTesting
  static ({int width, int height})? targetSize(
    int width,
    int height, {
    int max = maxDimension,
  }) {
    if (width <= 0 || height <= 0) return null;
    final largest = width > height ? width : height;
    if (largest <= max) return null;
    final scale = max / largest;
    return (
      width: (width * scale).round().clamp(1, max),
      height: (height * scale).round().clamp(1, max),
    );
  }

  @visibleForTesting
  static bool isResizableMimeType(String? mimeType) =>
      _resizableMimeTypes.contains(mimeType?.toLowerCase());

  /// The file to upload for [asset]: a resized JPEG copy when it is a large photo, else the original.
  static Future<File?> fileFor(AssetEntity asset) async {
    // A video is taken as it was recorded. `file` would have the photo library
    // export (transcode) it first, which is slow and heavy for large videos,
    // and the video is re-encoded for upload afterwards anyway.
    if (asset.type == AssetType.video) {
      return await asset.originFile ?? await asset.file;
    }

    final original = await asset.file;
    if (original == null || asset.type != AssetType.image) return original;

    try {
      final target = targetSize(asset.orientatedWidth, asset.orientatedHeight);
      if (target == null) return original;
      if (!isResizableMimeType(await asset.mimeTypeAsync)) return original;

      // iOS may wait on an iCloud download here; never let that stall the upload flow.
      final bytes = await asset
          .thumbnailDataWithSize(
            ThumbnailSize(target.width, target.height),
            format: ThumbnailFormat.jpeg,
            quality: jpegQuality,
          )
          .timeout(resizeTimeout);
      if (bytes == null || bytes.isEmpty) return original;
      // Keep the saving honest: never replace a smaller original with a bigger copy.
      if (bytes.length >= await original.length()) return original;

      final directory = await getTemporaryDirectory();
      final resized = File(
        '${directory.path}/upload_${asset.id.hashCode.toUnsigned(32)}_${DateTime.now().microsecondsSinceEpoch}.jpg',
      );
      await resized.writeAsBytes(bytes, flush: true);
      return resized;
    } catch (_) {
      return original;
    }
  }
}
