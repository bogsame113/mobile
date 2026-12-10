import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/features/group/pages/group_detail_page.dart';

void main() {
  final themeService = ThemeService.instance;
  late ThemeMode originalThemeMode;

  setUp(() {
    originalThemeMode = themeService.themeMode;
  });

  tearDown(() async {
    await themeService.setThemeMode(originalThemeMode);
  });

  for (final themeMode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('pending request Accept button has readable contrast in '
        '${themeMode.name} mode', (tester) async {
      await themeService.setThemeMode(themeMode);
      late ButtonStyle buttonStyle;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              buttonStyle = pendingJoinRequestAcceptButtonStyle(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      for (final states in <Set<WidgetState>>[
        const <WidgetState>{},
        const <WidgetState>{WidgetState.disabled},
      ]) {
        final foreground = buttonStyle.foregroundColor!.resolve(states)!;
        final background = buttonStyle.backgroundColor!.resolve(states)!;
        expect(
          _contrastRatio(foreground, background),
          greaterThanOrEqualTo(4.5),
          reason:
              states.contains(WidgetState.disabled)
                  ? 'loading/disabled state'
                  : 'enabled state',
        );
      }
    });

    testWidgets('accepted request message has readable contrast in '
        '${themeMode.name} mode', (tester) async {
      await themeService.setThemeMode(themeMode);
      late SnackBar snackBar;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              snackBar = buildPendingJoinRequestResultSnackBar(
                context,
                message: 'Member joined the community.',
                accepted: true,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      final text = snackBar.content as Text;
      expect(
        _contrastRatio(text.style!.color!, snackBar.backgroundColor!),
        greaterThanOrEqualTo(4.5),
      );
    });
  }
}

double _contrastRatio(Color first, Color second) {
  final firstLuminance = first.computeLuminance();
  final secondLuminance = second.computeLuminance();
  final lighter =
      firstLuminance > secondLuminance ? firstLuminance : secondLuminance;
  final darker =
      firstLuminance > secondLuminance ? secondLuminance : firstLuminance;
  return (lighter + 0.05) / (darker + 0.05);
}
