import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/core/services/crash_reporter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('scrub', () {
    test('removes the query string of a signed image URL and keeps the path', () {
      const text =
          'HTTP request failed, statusCode: 403, '
          'https://blob.example.net/media/user/abc.jpg?sv=2023-11-03&se=2026-01-01&sig=PROBE-SECRET%2Bxyz== '
          'while loading';

      final scrubbed = CrashReporter.scrub(text);

      expect(scrubbed, isNot(contains('PROBE-SECRET')));
      expect(scrubbed, isNot(contains('sig=')));
      expect(
        scrubbed,
        'HTTP request failed, statusCode: 403, '
        'https://blob.example.net/media/user/abc.jpg?<redacted> while loading',
      );
    });

    test('removes every query string in a text', () {
      final scrubbed = CrashReporter.scrub(
        'a https://h/x.jpg?sig=ONE then https://h/y.jpg?sig=TWO',
      );

      expect(scrubbed, 'a https://h/x.jpg?<redacted> then https://h/y.jpg?<redacted>');
    });

    test('stops at whitespace, a double quote or an angle bracket and keeps them', () {
      expect(
        CrashReporter.scrub('Image.network("https://h/x.jpg?sig=ABC") failed'),
        'Image.network("https://h/x.jpg?<redacted>") failed',
      );
      expect(
        CrashReporter.scrub('<img src=https://h/x.jpg?sig=ABC>'),
        '<img src=https://h/x.jpg?<redacted>>',
      );
    });

    test('a single quote or a parenthesis does not end a query, so what follows goes too', () {
      expect(
        CrashReporter.scrub("https://h/x.jpg?name=it's&sig=SECRET and more"),
        'https://h/x.jpg?<redacted> and more',
      );
      expect(
        CrashReporter.scrub('(https://h/y.jpg?sig=DEF) next'),
        '(https://h/y.jpg?<redacted> next',
      );
      expect(
        CrashReporter.scrub("url: 'https://h/z.jpg?sig=GHI' failed"),
        "url: 'https://h/z.jpg?<redacted> failed",
      );
    });

    test('removes a bearer token, whatever the case of the scheme', () {
      expect(
        CrashReporter.scrub('Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.PROBE.signature-part'),
        'Authorization: Bearer <redacted>',
      );
      expect(CrashReporter.scrub('sent bearer abc123 twice'), 'sent Bearer <redacted> twice');
    });

    test('removes a JWT that stands alone, signed or not', () {
      expect(
        CrashReporter.scrub('token eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjMifQ.c2ln-na_ture end'),
        'token <redacted> end',
      );
      expect(
        CrashReporter.scrub('none eyJhbGciOiJub25lIn0.eyJzdWIiOiIxIn0. end'),
        'none <redacted> end',
      );
      expect(CrashReporter.scrub('t=[eyJhbGciOiJIUzI1NiJ9.e30.sig]'), 't=[<redacted>]');
    });

    test('prose with a question mark loses the text up to the next space, no more', () {
      expect(CrashReporter.scrub('why?because'), 'why?<redacted>');
      expect(CrashReporter.scrub('a?.b'), 'a?<redacted>');
      expect(CrashReporter.scrub("type 'int?' in type cast"), "type 'int?<redacted> in type cast");
    });

    test('leaves text without URLs or tokens unchanged', () {
      const texts = [
        'Bad state: No element',
        'Why did this fail? Because.',
        'List<String?> is not a List<int>',
        'https://h/plain/path/without/query.jpg',
        'eyJ is not a token, nor is eyJ.x',
        '',
      ];

      for (final text in texts) {
        expect(CrashReporter.scrub(text), text);
      }
    });

    test('scrubbing twice gives the same text as scrubbing once', () {
      final once = CrashReporter.scrub(
        'a https://h/x.jpg?sig=ONE Bearer abc eyJhbGciOiJIUzI1NiJ9.e30.sig why?because',
      );

      expect(CrashReporter.scrub(once), once);
    });
  });

  // Without Firebase config the reporter does nothing, in a debug build and in a
  // release build alike: the Firebase-ready paths are in telemetry_with_firebase_test.
  for (final debug in [true, false]) {
    group('without Firebase, in a ${debug ? 'debug' : 'release'} build', () {
      setUp(() => CrashReporter.isDebug = debug);
      tearDown(CrashReporter.resetForTesting);

      test('a framework error is still presented', () {
        final presented = <FlutterErrorDetails>[];
        final original = FlutterError.presentError;
        FlutterError.presentError = presented.add;
        addTearDown(() => FlutterError.presentError = original);
        final details = FlutterErrorDetails(exception: StateError('boom'));

        CrashReporter.recordFlutterError(details);

        expect(presented, [details]);
      });

      test('install leaves the async error hook alone', () async {
        final before = PlatformDispatcher.instance.onError;

        await CrashReporter.install();

        expect(PlatformDispatcher.instance.onError, same(before));
      });

      test('setKey does nothing and never throws', () {
        expect(() => CrashReporter.setKey('screen', 'feed'), returnsNormally);
      });
    });
  }
}
