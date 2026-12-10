import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsBinding;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:veryfyd/core/config/environment.dart';
import 'package:veryfyd/features/post/pages/create_post_page.dart';
import 'package:veryfyd/features/post/widgets/post_card.dart';
import 'package:veryfyd/features/profile/pages/user_profile_view.dart';
import 'package:veryfyd/main.dart' as app;

import 'support/e2e.dart';

// Passed by run.sh with --dart-define. They are never printed and never written to a report.
const _email = String.fromEnvironment('E2E_EMAIL');
const _password = String.fromEnvironment('E2E_PASSWORD');
const _only = String.fromEnvironment('E2E_ONLY');
const _budgetsPath = String.fromEnvironment('E2E_BUDGETS');
const _stamp = String.fromEnvironment('E2E_STAMP');
const _timeline = String.fromEnvironment('E2E_TIMELINE');

/// `testWidgets` holds a semantics handle by default (`semanticsEnabled: true`), so the accessibility tree was built in every earlier run;
/// a normal user has it off unless VoiceOver or TalkBack is on. It is now off by default so frames are measured the way most users see the
/// app; `E2E_SEMANTICS=on` brings the old behavior back.
const _semantics = String.fromEnvironment('E2E_SEMANTICS');
const _semanticsOn = _semantics == 'on';

/// F5 writes to production (a post, a comment, a reply, all "Only me" and prefixed "[e2e]"); it only runs with `./run.sh --writes`.
const _writes = String.fromEnvironment('E2E_WRITES') == '1';
const _marker = '[e2e] $_stamp';

bool _wanted(String flow) => (_only.isEmpty || _only == flow) && (flow != 'f5' || _writes);

/// Four read-only flows of the mobile app against the real API: what is requested (per endpoint) and how
/// the frames go, per step. A flow with nothing on screen to measure is SKIPPED, never passed.
/// Reads only: nothing is created, edited, deleted, reacted to or uploaded.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('mobile e2e performance flows', (tester) async {
    // The app's main() replaces FlutterError.onError. The test binding gets its own back before the test ends
    // (a failure reported while the app's handler is in place would hang the run).
    final bindingOnError = FlutterError.onError;
    addTearDown(() => FlutterError.onError = bindingOnError);
    String firstLine(Object e) => e.toString().split('\n').first;

    // Phase 0 of the frame plan: with a list of steps (`f4/open_profile,...`) their timeline is recorded and widgets are profiled by name.
    final timelineSteps = {for (final s in _timeline.split(',')) if (s.trim().isNotEmpty) s.trim()};
    if (timelineSteps.isNotEmpty) debugProfileBuildsEnabled = true;
    final e2e = E2e(binding, tester, budgets: E2e.loadBudgets(_budgetsPath), secrets: [_email, _password], timelineSteps: timelineSteps);
    if (!_semanticsOn) {
      binding.platformDispatcher.semanticsEnabledTestValue = false;
      addTearDown(binding.platformDispatcher.clearSemanticsEnabledTestValue);
      await tester.pump();
    }
    // ignore: avoid_print
    print('E2E_SEMANTICS enabled=${SemanticsBinding.instance.semanticsEnabled} handles=${SemanticsBinding.instance.debugOutstandingSemanticsHandles} dispatcher=${SemanticsBinding.instance.platformDispatcher.semanticsEnabled} (on requested: $_semanticsOn)');
    final login = find.text('Sign in to your account');
    final posts = find.byType(PostCard);

    Future<void> backToFeed() async {
      // an "Action unavailable" dialog (the account level does not allow it) is closed first: it blocks everything under it
      final ok = find.text('OK');
      if (ok.evaluate().isNotEmpty) {
        await tester.tap(ok.first);
        await tester.pump(const Duration(milliseconds: 500));
      }
      for (var i = 0; i < 5 && posts.evaluate().isEmpty; i++) {
        try {
          await tester.pageBack();
        } catch (_) {
          break;
        }
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    /// Closes the screen on top (the comments of F3) the way the back button does.
    Future<void> closeTopRoute() async {
      final navigators = find.byType(Navigator);
      if (navigators.evaluate().isEmpty) return;
      await tester.state<NavigatorState>(navigators.last).maybePop();
      await tester.pump(const Duration(milliseconds: 800));
    }

    /// Scrolls the feed back to its top, where the tab bar is.
    Future<void> toTop() async {
      for (var i = 0; i < 12 && find.byType(Tab).hitTestable().evaluate().length < 3 && posts.evaluate().isNotEmpty; i++) {
        await tester.drag(posts.first, const Offset(0, 700));
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    /// One flow: anything it throws is a failed step in the report, never an unhandled error.
    Future<void> flow(String name, Future<void> Function() body) async {
      try {
        await body();
      } catch (error) {
        e2e.fail(name, 'unexpected', '${error.runtimeType}: ${firstLine(error)}');
      }
    }

    await flow('f1', () async {
      await e2e.measure('f1', 'start', () async {
        runZonedGuarded(app.main, (error, stack) {
          // ignore: avoid_print
          print('E2E_APP_ERR ${error.runtimeType}: ${firstLine(error)}');
        });
        final end = DateTime.now().add(const Duration(seconds: 90));
        while (DateTime.now().isBefore(end) && login.evaluate().isEmpty && posts.evaluate().isEmpty) {
          await tester.pump(const Duration(milliseconds: 250));
        }
        return login.evaluate().isNotEmpty ? 'login screen shown' : posts.evaluate().isNotEmpty ? 'saved session, feed shown' : 'nothing shown in 90 s';
      });

      if (login.evaluate().isNotEmpty) {
        // The credentials go nowhere but production: stop before typing them if the app points anywhere else.
        expect(Environment.isInitialized && Environment.instance.apiBaseUrl == 'https://api.veryfyd.com/v1', isTrue,
            reason: 'the app is not pointed at https://api.veryfyd.com/v1; refusing to log in');
        await e2e.measure('f1', 'login_to_feed', () async {
          final fields = find.byType(TextFormField);
          await tester.enterText(fields.at(0), _email);
          await tester.enterText(fields.at(1), _password);
          await tester.pump(const Duration(milliseconds: 300));
          // Connect is disabled until the End User License Agreement box (the second box, after "Remember me") is ticked.
          final eula = find.byType(Checkbox).last;
          if (tester.widget<Checkbox>(eula).value != true) {
            await tester.ensureVisible(eula);
            await tester.pump(const Duration(milliseconds: 300));
            await tester.tap(eula);
            await tester.pump(const Duration(milliseconds: 300));
          }
          final connect = find.text('Connect');
          await tester.ensureVisible(connect);
          await tester.pump(const Duration(milliseconds: 300));
          await tester.tap(connect);
          await e2e.waitFor(posts, timeout: const Duration(seconds: 60));
          if (posts.evaluate().isEmpty && login.evaluate().isNotEmpty) {
            throw StateError('still on the login screen after Connect; screen: ${e2e.visibleTexts()}');
          }
          return posts.evaluate().isNotEmpty ? 'first post shown' : 'logged in, no post shown';
        });
      }

      if (posts.evaluate().isEmpty) await e2e.waitFor(posts, timeout: const Duration(seconds: 30));
      if (posts.evaluate().isEmpty) e2e.skip('f1', 'first_post', 'no post on screen: the feed is empty or did not load');
    });

    if (posts.evaluate().isEmpty) {
      for (final f in ['f2', 'f3', 'f4']) {
        e2e.skip(f, 'all', 'no feed data');
      }
    } else {
      // ---------- F2: Popular and back (the tab bar is in view right after login), then scroll the Recent feed
      if (_wanted('f2')) {
        await flow('f2', () async {
          final tabs = find.byType(Tab).hitTestable();
          if (tabs.evaluate().length < 3) {
            e2e.skip('f2', 'popular_tab', 'the feed tabs are not in view; screen: ${e2e.visibleTexts(max: 12)}');
          } else {
            await e2e.measure('f2', 'popular_tab', () async {
              await tester.tap(tabs.at(2));
              await e2e.waitFor(posts, timeout: const Duration(seconds: 30));
              return posts.evaluate().isEmpty ? 'popular tab shows no post' : 'popular tab shown';
            });
            await e2e.measure('f2', 'back_to_recent', () async {
              final again = find.byType(Tab).hitTestable();
              if (again.evaluate().isEmpty) throw const NoData('the feed tabs are not in view after Popular');
              await tester.tap(again.at(0));
              await e2e.waitFor(posts, timeout: const Duration(seconds: 30));
              return 'recent tab shown';
            });
          }
          await e2e.measure('f2', 'scroll_recent', () async {
            for (var i = 0; i < 5; i++) {
              await tester.drag(posts.first, const Offset(0, -520));
              await tester.pump(const Duration(milliseconds: 700));
            }
            return 'scrolled 5 screens';
          });
        });
      }

      // ---------- F3: open a post's comments
      if (_wanted('f3')) {
        await flow('f3', () async {
          await backToFeed();
          if (posts.evaluate().isEmpty) {
            e2e.skip('f3', 'open_comments', 'no post on screen');
            return;
          }
          final button = find.descendant(of: posts.first, matching: find.byIcon(Icons.chat_bubble_outline_rounded));
          if (button.evaluate().isEmpty) {
            e2e.skip('f3', 'open_comments', 'the first post has no comment button (comments off or not found)');
            return;
          }
          await e2e.measure('f3', 'open_comments', () async {
            await tester.ensureVisible(button.first);
            await tester.pump(const Duration(milliseconds: 300));
            await tester.tap(button.first);
            await e2e.waitFor(find.byType(TextField), timeout: const Duration(seconds: 12));
            if (find.byType(TextField).evaluate().isEmpty) {
              throw NoData('comments screen not detected (this account may not be allowed to comment); screen: ${e2e.visibleTexts(max: 12)}');
            }
            return 'comments opened';
          });
          await closeTopRoute();
        });
      }

      // ---------- F4: own profile and its Posts tab
      if (_wanted('f4')) {
        await flow('f4', () async {
          await backToFeed();
          await toTop();
          // The side menu is the end drawer of the home page.
          final scaffolds = tester.stateList<ScaffoldState>(find.byType(Scaffold)).where((s) => s.hasEndDrawer).toList();
          if (scaffolds.isEmpty) {
            e2e.skip('f4', 'open_profile', 'no side menu found; screen: ${e2e.visibleTexts(max: 12)}');
            return;
          }
          // The side menu and the profile page are measured apart: opening the drawer is its own cost.
          await e2e.measure('f4', 'open_menu', () async {
            scaffolds.first.openEndDrawer();
            await tester.pump(const Duration(milliseconds: 600));
            final profile = find.text('Profile');
            if (!await e2e.waitFor(profile, timeout: const Duration(seconds: 10))) {
              throw StateError('no Profile item in the side menu; screen: ${e2e.visibleTexts(max: 12)}');
            }
            // the side menu is a long list: scroll Profile into view so the tap lands on it
            await tester.ensureVisible(profile.first);
            await tester.pump(const Duration(milliseconds: 400));
            return 'side menu opened';
          });
          await e2e.measure('f4', 'open_profile', () async {
            await tester.tap(find.text('Profile').first);
            final opened = await e2e.waitFor(find.byType(UserProfileViewPage), timeout: const Duration(seconds: 20));
            await e2e.waitFor(find.text('Posts'), timeout: const Duration(seconds: 20));
            if (find.text('Posts').evaluate().isEmpty) {
              throw NoData('profile page ${opened ? 'opened' : 'did not open'} but no Posts tab found; screen: ${e2e.visibleTexts(max: 30)}');
            }
            return 'profile opened';
          });
          if (find.text('Posts').evaluate().isNotEmpty) {
            await e2e.measure('f4', 'posts_tab', () async {
              await tester.tap(find.text('Posts').first);
              await tester.pump(const Duration(seconds: 1));
              return 'posts tab opened';
            });
          }
        });
      }

      // ---------- F5 (only with --writes): create an "Only me" post, comment on it, reply. Everything is deleted afterwards by tools/cleanup.py.
      if (_wanted('f5')) {
        await flow('f5', () async {
          if (find.byType(UserProfileViewPage).evaluate().isNotEmpty) await closeTopRoute();
          await backToFeed();
          await toTop();
          final fab = find.byIcon(Icons.add).hitTestable();
          if (fab.evaluate().isEmpty) {
            e2e.skip('f5', 'create_post', 'no create button in view; screen: ${e2e.visibleTexts(max: 12)}');
            return;
          }
          final page = find.byType(CreatePostPage);
          final privateOnly = find.descendant(of: page, matching: find.text('Only Me'));
          var safeToSubmit = false;
          await e2e.measure('f5', 'create_post', () async {
            await tester.tap(fab.first);
            if (!await e2e.waitFor(page, timeout: const Duration(seconds: 20))) throw const NoData('the create post page did not open');
            await tester.enterText(find.descendant(of: page, matching: find.byType(TextField)).first, '$_marker check');
            await tester.pump(const Duration(milliseconds: 400));
            // The post must be "Only Me". If that cannot be proven, nothing is sent.
            await tester.tap(find.descendant(of: page, matching: find.text('Public')).first);
            await tester.pump(const Duration(milliseconds: 700));
            final tile = find.text('Only Me');
            if (tile.evaluate().isEmpty) throw NoData('privacy options not found; screen: ${e2e.visibleTexts(max: 12)}');
            await tester.tap(tile.first);
            await tester.pump(const Duration(milliseconds: 700));
            if (privateOnly.evaluate().isEmpty) throw const NoData('privacy is not "Only Me": the post was NOT sent');
            safeToSubmit = true;
            await tester.tap(find.byIcon(Icons.send_rounded).first);
            // The page closes at once and the upload goes on in the background. If it stays open the app refused the post
            // (for example its own word filter: "Post contains inappropriate words"), and nothing was created.
            final end = DateTime.now().add(const Duration(seconds: 8));
            while (DateTime.now().isBefore(end) && page.evaluate().isNotEmpty) {
              await tester.pump(const Duration(milliseconds: 250));
            }
            if (page.evaluate().isNotEmpty) throw StateError('the create page stayed open, nothing was created; screen: ${e2e.visibleTexts(max: 12)}');
            // The post must be seen as a post of the feed (not as the text of a field).
            final inFeed = find.descendant(of: find.byType(PostCard), matching: find.textContaining(_marker, findRichText: true));
            await e2e.waitFor(inFeed, timeout: const Duration(seconds: 40));
            return inFeed.evaluate().isEmpty ? 'post sent; not in the feed yet' : 'post created, shown in the feed';
          });
          if (!safeToSubmit) return;
          final mine = find.ancestor(of: find.textContaining(_marker, findRichText: true), matching: find.byType(PostCard));
          if (mine.evaluate().isEmpty) {
            e2e.skip('f5', 'open_own_post_comments', 'the new post is not in the feed; screen: ${e2e.visibleTexts(max: 12)}');
            return;
          }
          await e2e.measure('f5', 'open_own_post_comments', () async {
            final button = find.descendant(of: mine.first, matching: find.byIcon(Icons.chat_bubble_outline_rounded));
            if (button.evaluate().isEmpty) throw NoData('no comment button on the new post; screen: ${e2e.visibleTexts(max: 12)}');
            await tester.ensureVisible(button.first);
            await tester.pump(const Duration(milliseconds: 300));
            await tester.tap(button.first);
            await e2e.waitFor(find.byType(TextField), timeout: const Duration(seconds: 15));
            if (find.byType(TextField).evaluate().isEmpty) throw NoData('comments screen not detected; screen: ${e2e.visibleTexts(max: 12)}');
            return 'comments opened';
          });
          await e2e.measure('f5', 'add_comment', () async {
            await tester.enterText(find.byType(TextField).last, '$_marker comment');
            await tester.pump(const Duration(milliseconds: 400));
            await tester.tap(find.byIcon(Icons.send).last);
            await e2e.waitFor(find.textContaining('$_marker comment', findRichText: true), timeout: const Duration(seconds: 20));
            if (find.textContaining('$_marker comment', findRichText: true).evaluate().isEmpty) {
              throw NoData('the comment did not appear; screen: ${e2e.visibleTexts(max: 12)}');
            }
            return 'comment added';
          });
          await e2e.measure('f5', 'reply_to_comment', () async {
            final reply = find.text('Reply');
            if (reply.evaluate().isEmpty) throw NoData('no Reply button; screen: ${e2e.visibleTexts(max: 12)}');
            await tester.ensureVisible(reply.first);
            await tester.pump(const Duration(milliseconds: 300));
            await tester.tap(reply.first);
            await tester.pump(const Duration(milliseconds: 700));
            await tester.enterText(find.byType(TextField).last, '$_marker reply');
            await tester.pump(const Duration(milliseconds: 400));
            await tester.tap(find.byIcon(Icons.send).last);
            await e2e.waitFor(find.textContaining('$_marker reply', findRichText: true), timeout: const Duration(seconds: 20));
            if (find.textContaining('$_marker reply', findRichText: true).evaluate().isEmpty) {
              throw NoData('the reply did not appear; screen: ${e2e.visibleTexts(max: 12)}');
            }
            return 'reply added';
          });
          await closeTopRoute();
        });
      }
    }

    FlutterError.onError = bindingOnError;
    binding.platformDispatcher.clearSemanticsEnabledTestValue();
    debugProfileBuildsEnabled = false; // the test binding checks that a test leaves the widget debug flags as it found them
    // The report is always written; the driver (on the Mac) exits non-zero when a step failed or a budget was exceeded.
    e2e.publish();
  }, timeout: const Timeout(Duration(minutes: 8)), semanticsEnabled: _semanticsOn);
}
