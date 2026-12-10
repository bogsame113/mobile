// lib/core/utils/system_ui_utils.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/theme_service.dart';

/// Utility class for configuring system UI overlays (status bar, navigation bar)
/// Ensures proper styling across different brightness modes
class SystemUIUtils {
  /// Configures the system UI overlay style based on current theme
  /// Call this in initState or when theme changes to update status/navigation bars
  ///
  /// Example:
  /// ```dart
  /// @override
  /// void initState() {
  ///   super.initState();
  ///   SystemUIUtils.configureSystemUI();
  /// }
  /// ```
  static void configureSystemUI() {
    final isDark = ThemeService.instance.isDarkMode;

    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        // Status bar (top)
        statusBarColor: Colors.transparent, // Transparent for immersive experience
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,

        // Navigation bar (bottom, Android only)
        systemNavigationBarColor: isDark ? const Color(0xFF121212) : const Color(0xFFFFFFFF),
        systemNavigationBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        systemNavigationBarDividerColor: Colors.transparent,
      ),
    );
  }

  /// Configures system UI for a specific brightness (useful for specific screens)
  /// Use this when you need to override the default theme-based configuration
  ///
  /// Example:
  /// ```dart
  /// // Force light status bar icons on a dark splash screen
  /// SystemUIUtils.configureSystemUIForBrightness(Brightness.dark);
  /// ```
  static void configureSystemUIForBrightness(Brightness brightness) {
    final isDark = brightness == Brightness.dark;

    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: isDark ? const Color(0xFF121212) : const Color(0xFFFFFFFF),
        systemNavigationBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        systemNavigationBarDividerColor: Colors.transparent,
      ),
    );
  }

  /// Enables edge-to-edge mode (immersive mode)
  /// Makes the app draw behind the system bars for a more immersive experience
  static void enableEdgeToEdge() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  /// Restores default system UI mode
  static void restoreSystemUI() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: SystemUiOverlay.values);
  }
}
