import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/core/constants/colors.dart';

void main() {
  test('yellow snackbar text meets enhanced contrast in both palettes', () {
    const yellowBackgrounds = <Color>[
      AppColors.primary,
      Color(0xFFFFD54F),
    ];

    for (final background in yellowBackgrounds) {
      expect(
        _contrastRatio(AppColors.snackBarTextOnYellow, background),
        greaterThanOrEqualTo(7),
      );
    }
  });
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
