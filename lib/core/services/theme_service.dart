import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppTheme { yellow }

class ThemeService extends ChangeNotifier {
  static const String _themeModeKey = 'theme_mode';
  static ThemeService? _instance;
  static ThemeService get instance => _instance ??= ThemeService._();

  ThemeService._();

  SharedPreferences? _prefs;
  AppTheme _currentTheme = AppTheme.yellow;
  ThemeMode _themeMode = ThemeMode.dark;

  AppTheme get currentTheme => _currentTheme;
  ThemeMode get themeMode => _themeMode;

  /// Returns true if dark mode is currently active
  /// Resolves system theme when ThemeMode.system is selected
  bool get isDarkMode {
    if (_themeMode == ThemeMode.system) {
      final brightness =
          SchedulerBinding.instance.platformDispatcher.platformBrightness;
      return brightness == Brightness.dark;
    }
    return _themeMode == ThemeMode.dark;
  }

  Future<void> initialize() async {
    _prefs = await _loadPrefsWithRetry();

    // Color theme is now fixed to yellow - no need to load from preferences
    _currentTheme = AppTheme.yellow;

    // Load brightness mode preference with migration logic
    final savedThemeMode = _prefs?.getString(_themeModeKey);
    if (savedThemeMode != null) {
      // Parse saved theme mode
      _themeMode = _parseThemeMode(savedThemeMode);
    } else {
      // Default to dark mode for new users
      _themeMode = ThemeMode.dark;
      await _prefs?.setString(_themeModeKey, 'dark');
    }

    notifyListeners();
  }

  Future<SharedPreferences?> _loadPrefsWithRetry() async {
    const maxAttempts = 3;

    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        return await SharedPreferences.getInstance();
      } on PlatformException catch (error) {
        final isChannelError =
            error.code == 'channel-error' ||
            (error.message?.contains(
                  'Unable to establish connection on channel',
                ) ??
                false);
        if (!isChannelError || attempt == maxAttempts) {
          return null;
        }
      } on MissingPluginException {
        if (attempt == maxAttempts) {
          return null;
        }
      } catch (_) {
        return null;
      }

      await Future<void>.delayed(Duration(milliseconds: 150 * attempt));
    }

    return null;
  }

  /// Sets the brightness mode (light, dark, or system)
  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode != mode) {
      _themeMode = mode;
      await _prefs?.setString(_themeModeKey, _themeModeToString(mode));
      notifyListeners();
      // Note: System UI will be updated automatically by the app when it rebuilds
      // due to the theme change notification
    }
  }

  /// Toggles between light and dark mode
  /// If currently in system mode, switches to light mode first
  Future<void> toggleBrightness() async {
    ThemeMode newMode;
    if (_themeMode == ThemeMode.system || _themeMode == ThemeMode.dark) {
      newMode = ThemeMode.light;
    } else {
      newMode = ThemeMode.dark;
    }
    await setThemeMode(newMode);
  }

  /// Converts ThemeMode enum to string for storage
  String _themeModeToString(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return 'light';
      case ThemeMode.dark:
        return 'dark';
      case ThemeMode.system:
        return 'system';
    }
  }

  /// Parses string to ThemeMode enum
  ThemeMode _parseThemeMode(String mode) {
    switch (mode) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      case 'system':
        return ThemeMode.system;
      default:
        return ThemeMode.dark;
    }
  }
}
