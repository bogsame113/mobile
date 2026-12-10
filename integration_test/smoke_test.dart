import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:veryfyd/main.dart' as app;

/// The app starts on the simulator and shows either the login screen or, when a
/// session is already saved on the device, a scrolling screen (the feed).
/// Nothing is typed, nothing is sent except what the app does by itself on start.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('app starts and shows the login screen or a saved session', (tester) async {
    app.main();
    final login = find.text('Sign in to your account');
    final scrolling = find.byType(Scrollable);
    final deadline = DateTime.now().add(const Duration(seconds: 90));
    while (DateTime.now().isBefore(deadline) && login.evaluate().isEmpty && scrolling.evaluate().isEmpty) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    final onLogin = login.evaluate().isNotEmpty;
    final onFeed = scrolling.evaluate().isNotEmpty;
    // ignore: avoid_print
    print('E2E_SMOKE screen=${onLogin ? 'login' : onFeed ? 'saved-session' : 'none'}');
    expect(onLogin || onFeed, isTrue, reason: 'neither the login screen nor a saved session appeared within 90 s');
  });
}
