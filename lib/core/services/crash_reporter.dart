import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

/// Crashlytics behind one switch: every call is a no-op until [install] has
/// finished in a release build with Firebase configured. A developer build
/// records nothing, and a build without config, or without the plugin linked,
/// never fails at startup or on each error.
///
/// Never pass tokens, cookies, request bodies or e-mail addresses to any of
/// these methods (CLAUDE.md). Error text is passed through [scrub] first, and
/// the framework's own report (`FlutterErrorDetails`, whose context and
/// information text carry the full message) never reaches Crashlytics.
class CrashReporter {
  CrashReporter._();

  /// Debug builds record nothing. Tests set this to false to reach the release
  /// paths; production reads [kDebugMode].
  @visibleForTesting
  static bool isDebug = kDebugMode;

  /// True once [install] has run to its end in a release build. If it throws
  /// (the plugin is not linked, say) or runs in a debug build, this stays false
  /// and every call below does nothing instead of throwing on each error.
  static bool _installed = false;

  @visibleForTesting
  static void resetForTesting() {
    isDebug = kDebugMode;
    _installed = false;
  }

  /// `?` and the rest of a URL query string, up to whitespace, a double quote or
  /// an angle bracket. A single quote or a parenthesis does not end it: both are
  /// legal inside a query (`?name=it's&sig=...`) and the signature may follow.
  /// Prose is cut too (`why?because` becomes `why?<redacted>`): a missed
  /// signature costs more than a clipped sentence.
  static final RegExp _queryString = RegExp(r'\?[^\s"<>]+');

  static final RegExp _bearerToken = RegExp(r'Bearer\s+[A-Za-z0-9._~+/=-]+', caseSensitive: false);

  /// A JWT with no `Bearer` or query in front of it: three base64url parts, the
  /// first one starting with `eyJ` (the encoding of `{"`). The signature may be empty.
  static final RegExp _jsonWebToken = RegExp(r'eyJ[\w-]+\.[\w-]+\.[\w-]*');

  /// Removes what must not leave the phone from error text: URL query strings
  /// (signed image links carry their signature there), bearer tokens and bare
  /// JWTs. Scrubbing twice gives the same text as scrubbing once.
  static String scrub(String text) {
    return text
        .replaceAll(_queryString, '?<redacted>')
        .replaceAll(_bearerToken, 'Bearer <redacted>')
        .replaceAll(_jsonWebToken, '<redacted>');
  }

  /// Routes uncaught asynchronous errors to Crashlytics. Call once, after
  /// `Firebase.initializeApp()`. Framework errors go through
  /// [recordFlutterError] from `FlutterError.onError`.
  ///
  /// A debug build records nothing: collection is switched off and whatever
  /// Crashlytics already stored (it keeps fatals recorded while collection was
  /// off and uploads them once collection is on for the same install) is deleted.
  static Future<void> install() async {
    _installed = false;
    if (Firebase.apps.isEmpty) return;
    final crashlytics = FirebaseCrashlytics.instance;
    if (isDebug) {
      await crashlytics.setCrashlyticsCollectionEnabled(false);
      await crashlytics.deleteUnsentReports();
      return;
    }
    await crashlytics.setCrashlyticsCollectionEnabled(true);
    PlatformDispatcher.instance.onError = (error, stack) {
      _record(scrub(error.toString()), stack);
      return true;
    };
    _installed = true;
  }

  /// Presents a framework error, and records it when Crashlytics is on. Call
  /// after local filtering in `FlutterError.onError`, in place of
  /// `FlutterError.presentError`.
  ///
  /// Only the scrubbed message and the stack go to Crashlytics. Its own
  /// `recordFlutterFatalError(details)` would upload the context and the
  /// information text verbatim, and image-load failures carry the full signed
  /// URL there.
  static void recordFlutterError(FlutterErrorDetails details) {
    FlutterError.presentError(details);
    if (!_installed) return;
    final context = details.context;
    _record(
      scrub(details.exceptionAsString()),
      details.stack,
      reason: context == null ? null : scrub(context.toDescription()),
    );
  }

  static void setKey(String key, String value) {
    if (!_installed) return;
    _fireAndForget(FirebaseCrashlytics.instance.setCustomKey(key, value));
  }

  static void _record(String message, StackTrace? stack, {String? reason}) {
    _fireAndForget(
      FirebaseCrashlytics.instance.recordError(
        message,
        stack,
        reason: reason,
        fatal: true,
        printDetails: false,
      ),
    );
  }

  /// A failing Crashlytics call is logged and dropped. Left unhandled it would
  /// come back through the async error hook and be recorded again, each time.
  static void _fireAndForget(Future<void> call) {
    unawaited(call.catchError((Object error) => debugPrint('Crashlytics: ${scrub('$error')}')));
  }
}
