import 'package:flutter_test/flutter_test.dart';
import 'package:safe_text/safe_text.dart';
import 'package:veryfyd/shared/controllers/profanity_highlight_controller.dart';

/// Which words of a test marker the app's own profanity filter rejects (it blocks a post before it is sent).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('probe', () async {
    await SafeTextFilter.init(languages: [Language.english, Language.filipino]);
    for (final t in ['[e2e] 2026-11-05-1453 check', '[e2e] 2026-11-05-1453 comment', '[e2e] 2026-11-05-1453 reply']) {
      // ignore: avoid_print
      print('PROBE ${ProfanityHighlightController.containsProfanity(t) ? 'BLOCKED' : 'ok     '} $t');
    }
  });
}
