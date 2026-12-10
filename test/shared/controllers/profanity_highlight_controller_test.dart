import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safe_text/safe_text.dart';
import 'package:veryfyd/features/post/widgets/mention_text_field.dart';
import 'package:veryfyd/shared/controllers/profanity_highlight_controller.dart';

void main() {
  setUpAll(() async {
    await SafeTextFilter.init(languages: [Language.english, Language.filipino]);
  });

  group('ProfanityHighlightController.containsProfanity', () {
    test('does not flag pure numeric tokens', () {
      expect(ProfanityHighlightController.containsProfanity('1'), isFalse);
      expect(
        ProfanityHighlightController.containsProfanity('Community 1'),
        isFalse,
      );
      expect(
        ProfanityHighlightController.containsProfanity('Phase 1 description'),
        isFalse,
      );
      expect(
        ProfanityHighlightController.containsProfanity('Room 101 updates'),
        isFalse,
      );
    });

    test('still checks tokens that contain letters', () {
      expect(
        ProfanityHighlightController.containsProfanity('safe community name'),
        isFalse,
      );
    });

    test('does not flag incomplete short leetspeak tokens', () {
      expect(ProfanityHighlightController.containsProfanity('f'), isFalse);
      expect(ProfanityHighlightController.containsProfanity('b'), isFalse);
      expect(ProfanityHighlightController.containsProfanity('f4'), isFalse);
      expect(
        ProfanityHighlightController.containsProfanity('typing f4 now'),
        isFalse,
      );
      expect(ProfanityHighlightController.containsProfanity('fu'), isTrue);
    });

    test('flags common leetspeak substitutions', () {
      expect(ProfanityHighlightController.containsProfanity('sh1t'), isTrue);
      expect(ProfanityHighlightController.containsProfanity('sh!t'), isTrue);
      expect(ProfanityHighlightController.containsProfanity('s#it'), isTrue);
      expect(ProfanityHighlightController.containsProfanity('di(k'), isTrue);
      expect(ProfanityHighlightController.containsProfanity('#shit'), isTrue);
      expect(ProfanityHighlightController.containsProfanity('shit('), isTrue);
      expect(ProfanityHighlightController.containsProfanity('(dick'), isTrue);
    });
  });

  List<TextSpan> leavesOf(TextSpan span) {
    final leaves = <TextSpan>[];
    span.visitChildren((child) {
      if (child is TextSpan && child.text != null) leaves.add(child);
      return true;
    });
    return leaves;
  }

  // Posts and comments use MentionHighlightingController and no longer
  // filter or highlight profanity.
  testWidgets('mention controller does not highlight profanity', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final controller = MentionHighlightingController(
      text: '@Ana One says sh1t',
    );
    addTearDown(controller.dispose);
    controller.highlightedUsers = [
      MentionableUser(id: 'user-1', firstName: 'Ana', lastName: 'One'),
    ];

    final span = controller.buildTextSpan(
      context: tester.element(find.byType(Scaffold)),
      style: const TextStyle(color: Colors.black),
      withComposing: false,
    );
    final leaves = leavesOf(span);

    final mention = leaves.singleWhere((leaf) => leaf.text == '@Ana One');
    expect(mention.style?.fontWeight, FontWeight.w600);
    for (final leaf in leaves.where((leaf) => leaf != mention)) {
      expect(leaf.style?.color, isNot(const Color(0xFFE53935)));
      expect(leaf.style?.backgroundColor, isNull);
    }
  });

  testWidgets('mention controller keeps the IME composing underline', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final controller = MentionHighlightingController(text: '@Ana One hi');
    addTearDown(controller.dispose);
    controller.highlightedUsers = [
      MentionableUser(id: 'user-1', firstName: 'Ana', lastName: 'One'),
    ];
    controller.value = const TextEditingValue(
      text: '@Ana One sh1t',
      selection: TextSelection.collapsed(offset: 13),
      composing: TextRange(start: 9, end: 13),
    );

    final span = controller.buildTextSpan(
      context: tester.element(find.byType(Scaffold)),
      style: const TextStyle(color: Colors.black),
      withComposing: true,
    );

    final composing = leavesOf(span).singleWhere((leaf) => leaf.text == 'sh1t');
    expect(composing.style?.decoration, TextDecoration.underline);
    expect(composing.style?.color, Colors.black);
  });
}
