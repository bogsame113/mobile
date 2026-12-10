import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/features/group/pages/groups_page.dart';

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
    testWidgets('accepted invitation message has readable text contrast in '
        '${themeMode.name} mode', (tester) async {
      await themeService.setThemeMode(themeMode);
      late SnackBar snackBar;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              snackBar = buildCommunityInvitationResultSnackBar(
                context,
                message: 'You joined Community.',
                accepted: true,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      final text = snackBar.content as Text;
      final foreground = text.style!.color!;
      final background = snackBar.backgroundColor!;

      expect(_contrastRatio(foreground, background), greaterThanOrEqualTo(4.5));
    });
  }
}

double _contrastRatio(Color first, Color second) {
  final lighter =
      first.computeLuminance() > second.computeLuminance() ? first : second;
  final darker = identical(lighter, first) ? second : first;
  return (lighter.computeLuminance() + 0.05) /
      (darker.computeLuminance() + 0.05);
}
