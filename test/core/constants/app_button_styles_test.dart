import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:veryfyd/core/constants/app_theme.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/core/services/theme_service.dart';

double contrast(Color foreground, Color background) {
  final painted = Color.alphaBlend(foreground, background).computeLuminance();
  final behind = background.computeLuminance();
  final lighter = painted > behind ? painted : behind;
  final darker = painted < behind ? painted : behind;
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  for (final theme in [
    AppThemeData.lightTheme(AppTheme.yellow),
    AppThemeData.darkTheme(AppTheme.yellow),
  ]) {
    testWidgets(
      '${theme.brightness.name} legacy settings action has readable inherited text',
      (tester) async {
        var opens = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: ButtonTheme(
                data: AppButtonStyles.yellowMaterialTheme(theme),
                child: MaterialButton(
                  color: theme.colorScheme.primary,
                  onPressed: () => opens++,
                  child: const Text('Go to system settings'),
                ),
              ),
            ),
          ),
        );
        final label = find.text('Go to system settings');
        final rich = tester.widget<RichText>(
          find.descendant(of: label, matching: find.byType(RichText)),
        );
        expect(rich.text.style!.color, AppButtonStyles.foreground);
        expect(
          contrast(rich.text.style!.color!, theme.colorScheme.primary),
          greaterThanOrEqualTo(4.5),
        );
        await tester.tap(label);
        expect(opens, 1);
      },
    );

    test(
      '${theme.brightness.name} yellow actions meet 4.5:1 in every state',
      () {
        final style = AppButtonStyles.yellow(theme.colorScheme.primary);
        final overlays = <Color>{};
        for (final state in <Set<WidgetState>>[
          {},
          {WidgetState.hovered},
          {WidgetState.focused},
          {WidgetState.pressed},
          {WidgetState.disabled},
          {WidgetState.disabled, WidgetState.hovered},
        ]) {
          final background = style.backgroundColor!.resolve(state)!;
          final overlay = style.overlayColor!.resolve(state)!;
          for (final surface in [
            theme.scaffoldBackgroundColor,
            Colors.black,
            Colors.white,
          ]) {
            final paintedBackground = Color.alphaBlend(
              overlay,
              Color.alphaBlend(background, surface),
            );
            expect(
              contrast(
                style.foregroundColor!.resolve(state)!,
                paintedBackground,
              ),
              greaterThanOrEqualTo(4.5),
              reason: '$state over $surface',
            );
          }
          if (!state.contains(WidgetState.disabled)) overlays.add(overlay);
        }
        expect(
          overlays,
          hasLength(4),
          reason: 'hover, focus and pressed are distinct',
        );
        expect(
          style.backgroundColor!.resolve({WidgetState.disabled}),
          isNot(style.backgroundColor!.resolve({})),
        );
        final disabled =
            style.backgroundColor!.resolve({WidgetState.disabled})!;
        expect(disabled.a, closeTo(AppColors.buttonDisabledOpacity, 0.001));
        expect(disabled.withValues(alpha: 1), theme.colorScheme.primary);
      },
    );
  }

  for (final mode in ThemeMode.values) {
    testWidgets(
      '${mode.name} defaults and local yellow actions remain readable and tappable',
      (tester) async {
        final originalMode = ThemeService.instance.themeMode;
        await ThemeService.instance.setThemeMode(mode);
        addTearDown(() => ThemeService.instance.setThemeMode(originalMode));
        tester.platformDispatcher.platformBrightnessTestValue =
            Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        var taps = 0;
        var enabled = true;
        late StateSetter rebuild;
        late BuildContext buttonContext;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppThemeData.lightTheme(AppTheme.yellow),
            darkTheme: AppThemeData.darkTheme(AppTheme.yellow),
            themeMode: mode,
            home: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                buttonContext = context;
                return Scaffold(
                  body: Column(
                    children: [
                      ElevatedButton(
                        onPressed: enabled ? () => taps++ : null,
                        child: const Text('Default elevated'),
                      ),
                      FilledButton.icon(
                        onPressed: enabled ? () => taps++ : null,
                        icon: const Icon(Icons.check),
                        label: const Text('Default filled'),
                      ),
                      ElevatedButton(
                        style: AppButtonStyles.primary(context).merge(
                          ElevatedButton.styleFrom(
                            foregroundColor: Colors.white,
                          ),
                        ),
                        onPressed: enabled ? () => taps++ : null,
                        child: const Text('Local yellow'),
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.black,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () {},
                        icon: const Icon(Icons.close),
                        label: const Text('Dark action'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );

        void expectForeground(String label, Color color) {
          final rich = tester.widget<RichText>(
            find.descendant(
              of: find.text(label),
              matching: find.byType(RichText),
            ),
          );
          expect(rich.text.style!.color, color, reason: label);
        }

        for (final label in [
          'Default elevated',
          'Default filled',
          'Local yellow',
        ]) {
          expectForeground(label, AppButtonStyles.foreground);
          await tester.tap(find.text(label));
        }
        expect(taps, 3);
        expect(
          AppButtonStyles.primary(buttonContext).backgroundColor!.resolve({}),
          Theme.of(buttonContext).colorScheme.primary,
        );
        expectForeground('Dark action', Colors.white);
        expect(
          IconTheme.of(tester.element(find.byIcon(Icons.close))).color,
          Colors.white,
        );
        expect(
          IconTheme.of(tester.element(find.byIcon(Icons.check))).color,
          AppButtonStyles.foreground,
        );
        tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
        await tester.pumpAndSettle();
        expect(
          Theme.of(buttonContext).brightness,
          mode == ThemeMode.light ? Brightness.light : Brightness.dark,
        );
        expectForeground('Default elevated', AppButtonStyles.foreground);
        expect(
          AppButtonStyles.primary(buttonContext).backgroundColor!.resolve({}),
          Theme.of(buttonContext).colorScheme.primary,
        );

        rebuild(() => enabled = false);
        await tester.pumpAndSettle();
        for (final label in [
          'Default elevated',
          'Default filled',
          'Local yellow',
        ]) {
          expectForeground(label, AppButtonStyles.disabledForeground);
          await tester.tap(find.text(label), warnIfMissed: false);
        }
        expect(
          taps,
          3,
          reason: 'disabled buttons do not invoke their handlers',
        );
        expect(
          IconTheme.of(tester.element(find.byIcon(Icons.check))).color,
          AppButtonStyles.disabledForeground,
        );
      },
    );
  }

  testWidgets(
    'a local Material theme cannot replace the branded yellow palette',
    (tester) async {
      late BuildContext actionContext;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              actionContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(
        AppButtonStyles.primary(actionContext).backgroundColor!.resolve({}),
        AppColors.getPrimary(actionContext),
      );
    },
  );
}
