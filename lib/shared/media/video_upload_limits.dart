import 'dart:math' as math;

/// Limits for videos uploaded in a post.
///
/// A video is judged by its weight (file size), never by its length: the
/// length is not read at all. A video of [maxBytes] or more is not offered in
/// the picker and is refused if it still arrives.
class VideoUploadLimits {
  const VideoUploadLimits._();

  /// 1 GB. Decimal, and below 2^31 - 1, so no native library that keeps a
  /// file length in a signed 32-bit integer can overflow on a file under it.
  static const int maxBytes = 1000 * 1000 * 1000;

  /// From this size the composer warns that sending will take a while.
  static const int warnBytes = 100 * 1024 * 1024;

  /// A video above this size is sent as it was recorded: re-encoding it on the
  /// phone takes very long and a lot of memory, heat and battery, and the
  /// server prepares it for streaming anyway.
  static const int compressMaxSourceBytes = 500 * 1024 * 1024;

  /// Shortest time allowed to send a file, however small.
  static const Duration minSendTimeout = Duration(minutes: 5);

  static const int _bytesPerSendMinute = 20 * 1024 * 1024;

  static const String tooLargeMessage =
      'This video is 1 GB or more, which is too large to upload. '
      'Please choose a smaller video.';

  static const String largeVideoWarning =
      'This is a large video, so uploading it will take a while. Use Wi-Fi '
      'and keep the app open until it is done.';

  /// Shown on a video tile in the picker that cannot be selected.
  static const String pickerBadge = '1 GB or more';

  /// The weight is the only thing that decides: 1 GB and above is refused.
  static bool isTooLarge(int bytes) => bytes >= maxBytes;

  static bool shouldWarn(int bytes) => bytes >= warnBytes;

  /// How long sending [bytes] may take: one minute for every 20 MB, and never
  /// less than [minSendTimeout], so a big file on a slow connection is not cut
  /// off at a fixed five minutes.
  static Duration sendTimeoutFor(int bytes) {
    if (bytes <= 0) return minSendTimeout;
    final minutes = (bytes / _bytesPerSendMinute).ceil();
    return Duration(minutes: math.max(minSendTimeout.inMinutes, minutes));
  }
}
