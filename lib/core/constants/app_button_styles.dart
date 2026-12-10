import 'package:flutter/material.dart';
import 'colors.dart';

/// Colors and interaction states for solid yellow action buttons.
/// Merge layout styles into this style so local colors cannot override these.
abstract final class AppButtonStyles {
  static const Color foreground = AppColors.buttonForeground;
  static const Color disabledForeground = AppColors.buttonDisabledForeground;

  /// Fade the original yellow instead of replacing it with a neutral surface.
  /// Retains readable dark content even when the button sits over black.
  static Color disabledBackground(Color background) =>
      background.withValues(alpha: AppColors.buttonDisabledOpacity);

  static final WidgetStateProperty<Color?> overlay =
      WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return Colors.transparent;
        if (states.contains(WidgetState.pressed)) {
          return Colors.black.withValues(alpha: 0.12);
        }
        if (states.contains(WidgetState.focused)) {
          return Colors.black.withValues(alpha: 0.10);
        }
        if (states.contains(WidgetState.hovered)) {
          return Colors.black.withValues(alpha: 0.06);
        }
        return Colors.transparent;
      });

  static ButtonStyle primary(BuildContext context) =>
      yellow(AppColors.getPrimary(context));

  static ButtonStyle circularPrimary(BuildContext context) =>
      primary(context).copyWith(
        shape: const WidgetStatePropertyAll<OutlinedBorder>(CircleBorder()),
      );

  /// Scope to legacy yellow MaterialButtons with an explicit background fill.
  /// Keeps their inherited labels/icons on the shared foreground token.
  static ButtonThemeData yellowMaterialTheme(ThemeData theme) =>
      theme.buttonTheme.copyWith(
        textTheme: ButtonTextTheme.accent,
        colorScheme: theme.colorScheme.copyWith(secondary: foreground),
      );

  /// Also supports the amber background of timeout retry buttons.
  static ButtonStyle yellow(Color background) => ButtonStyle(
    backgroundColor: WidgetStateProperty.resolveWith(
      (states) =>
          states.contains(WidgetState.disabled)
              ? disabledBackground(background)
              : background,
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) =>
          states.contains(WidgetState.disabled)
              ? disabledForeground
              : foreground,
    ),
    overlayColor: overlay,
  );
}
