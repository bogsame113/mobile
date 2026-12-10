import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/widgets/circular_profile_picture.dart';

void main() {
  Future<void> pumpAvatar(WidgetTester tester, int? userLevel) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: CircularProfilePicture(
            imageUrl: null,
            radius: 20,
            userLevel: userLevel,
          ),
        ),
      ),
    );
  }

  Finder levelBorder(int level, {int? asset}) {
    final assetLevel = asset ?? level;
    return find.byWidgetPredicate((widget) {
      if (widget is! Image ||
          widget.key != ValueKey<String>('user-level-border-$level')) {
        return false;
      }

      final provider = widget.image;
      final assetProvider =
          provider is ResizeImage ? provider.imageProvider : provider;
      return assetProvider == AssetImage('assets/images/border$assetLevel.png');
    });
  }

  testWidgets('maps user levels one through six to matching border assets', (
    tester,
  ) async {
    for (var level = 1; level <= 6; level++) {
      await pumpAvatar(tester, level);

      expect(levelBorder(level), findsOneWidget);
      expect(
        tester.getSize(find.byType(CircularProfilePicture)),
        const Size(25, 40),
      );
    }
  });

  testWidgets('uses the level 6 border for any level above five', (
    tester,
  ) async {
    for (final level in [7, 10]) {
      await pumpAvatar(tester, level);

      expect(levelBorder(level, asset: 6), findsOneWidget);
    }
  });

  testWidgets('renders no level border for missing or unsupported levels', (
    tester,
  ) async {
    for (final level in <int?>[null, 0, -1]) {
      await pumpAvatar(tester, level);

      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Image &&
              widget.key.toString().contains('user-level-border-'),
        ),
        findsNothing,
      );
      expect(
        tester.getSize(find.byType(CircularProfilePicture)),
        const Size(40, 40),
      );
    }
  });

  testWidgets('decodes a level border near its rendered pixel size', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpAvatar(tester, 5);

    final image = tester.widget<Image>(levelBorder(5));
    expect(image.image, isA<ResizeImage>());
    final resizedProvider = image.image as ResizeImage;
    expect(resizedProvider.width, 186);
    expect(resizedProvider.height, isNull);
    expect(tester.getSize(levelBorder(5)), const Size(62, 62));
  });
}
