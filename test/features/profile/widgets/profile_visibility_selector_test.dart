import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/profile/models/profile_visibility.dart';
import 'package:veryfyd/features/profile/widgets/profile_visibility_selector.dart';

void main() {
  testWidgets('shows all modes and changes selection when editable', (tester) async {
    ProfileVisibility? selected;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfileVisibilitySelector(
            value: ProfileVisibility.public,
            enabled: true,
            managedByAccountLevel: false,
            onChanged: (value) => selected = value,
          ),
        ),
      ),
    );

    expect(find.text('Public'), findsOneWidget);
    expect(find.text('Friends only'), findsOneWidget);
    expect(find.text('Private'), findsOneWidget);
    expect(
      find.text('Eligible adults can find and view your profile.'),
      findsOneWidget,
    );
    expect(
      find.text('People can find you, but only friends can view your full profile.'),
      findsOneWidget,
    );
    expect(
      find.text('Only you can find and view your full profile.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Private'));

    expect(selected, ProfileVisibility.private);
  });

  testWidgets('uses owner-only wording for the Private option', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfileVisibilitySelector(
            value: ProfileVisibility.private,
            enabled: true,
            managedByAccountLevel: false,
            onChanged: (_) {},
          ),
        ),
      ),
    );

    expect(
      find.text('Only you can find and view your full profile.'),
      findsOneWidget,
    );
  });

  testWidgets('explains level-managed privacy and cannot change it', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      ProfileVisibility? selected;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProfileVisibilitySelector(
              value: ProfileVisibility.public,
              enabled: false,
              managedByAccountLevel: true,
              onChanged: (value) => selected = value,
            ),
          ),
        ),
      );

      expect(find.text('Managed by your account level'), findsOneWidget);
      final privateRadio = find.byWidgetPredicate(
        (widget) =>
            widget is RadioListTile<ProfileVisibility> &&
            widget.value == ProfileVisibility.private,
      );
      expect(tester.widget<RadioListTile<ProfileVisibility>>(privateRadio).enabled, isFalse);
      expect(
        tester.getSemantics(privateRadio).getSemanticsData().flagsCollection.isEnabled,
        Tristate.isFalse,
      );

      await tester.tap(find.text('Private'));

      expect(selected, isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('exposes the selected value as the checked radio', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProfileVisibilitySelector(
              value: ProfileVisibility.friendsOnly,
              enabled: true,
              managedByAccountLevel: false,
              onChanged: (_) {},
            ),
          ),
        ),
      );

      final selectedTile = find.byWidgetPredicate(
        (widget) =>
            widget is RadioListTile<ProfileVisibility> &&
            widget.value == ProfileVisibility.friendsOnly,
      );
      final unselectedTile = find.byWidgetPredicate(
        (widget) =>
            widget is RadioListTile<ProfileVisibility> &&
            widget.value == ProfileVisibility.public,
      );
      final selectedRadio = find.descendant(
        of: selectedTile,
        matching: find.byType(Radio<ProfileVisibility>),
      );
      final unselectedRadio = find.descendant(
        of: unselectedTile,
        matching: find.byType(Radio<ProfileVisibility>),
      );

      expect(
        tester.getSemantics(selectedRadio).getSemanticsData().flagsCollection.isSelected,
        Tristate.isTrue,
      );
      expect(
        tester.getSemantics(unselectedRadio).getSemanticsData().flagsCollection.isSelected,
        Tristate.isFalse,
      );
    } finally {
      semantics.dispose();
    }
  });
}
