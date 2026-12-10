import 'dart:io';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';

/// Utility class for handling Android storage permissions based on SDK version.
///
/// Android's storage permission model has evolved:
/// - Android 9 and below (API ≤ 28): Requires WRITE_EXTERNAL_STORAGE permission
/// - Android 10+ (API ≥ 29): Uses scoped storage, no permission needed for MediaStore
///
/// This utility provides version-aware permission checking and requesting.
class AndroidStorageUtils {
  /// Check if image download permission is granted for current Android version.
  ///
  /// Returns `true` if:
  /// - Running on non-Android platform (iOS, etc.)
  /// - Running on Android 10+ (API 29+) - scoped storage, no permission needed
  /// - Running on Android 9 or below with WRITE_EXTERNAL_STORAGE granted
  ///
  /// Returns `false` if:
  /// - Running on Android 9 or below without WRITE_EXTERNAL_STORAGE permission
  static Future<bool> hasImageDownloadPermission() async {
    if (!Platform.isAndroid) return true;

    final androidInfo = await DeviceInfoPlugin().androidInfo;
    final sdkInt = androidInfo.version.sdkInt;

    // Android 10+ (API 29+): Scoped storage, no permission needed
    if (sdkInt >= 29) {
      return true;
    }

    // Android 9 and below (API ≤ 28): Need WRITE_EXTERNAL_STORAGE
    return await Permission.storage.isGranted;
  }

  /// Request image download permission if needed for current Android version.
  ///
  /// Returns `true` if:
  /// - Running on non-Android platform (iOS, etc.)
  /// - Running on Android 10+ (API 29+) - scoped storage, no permission needed
  /// - Running on Android 9 or below and user grants WRITE_EXTERNAL_STORAGE
  ///
  /// Returns `false` if:
  /// - Running on Android 9 or below and user denies WRITE_EXTERNAL_STORAGE
  static Future<bool> requestImageDownloadPermission() async {
    if (!Platform.isAndroid) return true;

    final androidInfo = await DeviceInfoPlugin().androidInfo;
    final sdkInt = androidInfo.version.sdkInt;

    // Android 10+ (API 29+): No permission needed
    if (sdkInt >= 29) {
      return true;
    }

    // Android 9 and below (API ≤ 28): Request WRITE_EXTERNAL_STORAGE
    final status = await Permission.storage.request();
    return status.isGranted;
  }
}
