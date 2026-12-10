import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/profile/models/profile_visibility.dart';
import 'package:veryfyd/features/profile/widgets/profile_preview_banner.dart';

void main() {
  testWidgets('shows the public audience and exits preview', (tester) async {
    var exited = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfilePreviewBanner(
            audience: ProfilePreviewAudience.public,
            onExit: () => exited = true,
          ),
        ),
      ),
    );

    expect(find.text('Viewing as Public'), findsOneWidget);

    await tester.tap(find.text('Exit preview'));

    expect(exited, isTrue);
  });

  testWidgets('shows the friend audience', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfilePreviewBanner(
            audience: ProfilePreviewAudience.friend,
            onExit: () {},
          ),
        ),
      ),
    );

    expect(find.text('Viewing as Friend'), findsOneWidget);
  });

  testWidgets('returns the audience selected by the owner', (tester) async {
    ProfilePreviewAudience? selectedAudience;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfilePreviewAudiencePicker(
            onSelected: (audience) => selectedAudience = audience,
          ),
        ),
      ),
    );

    expect(find.text('Public'), findsOneWidget);
    expect(find.text('Friend'), findsOneWidget);

    await tester.tap(find.text('Public'));

    expect(selectedAudience, ProfilePreviewAudience.public);
  });
}
