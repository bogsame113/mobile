import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/core/services/vchat_launcher.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  final calls = <Uri>[];
  late Future<bool> Function(Uri) launch;

  setUp(() {
    calls.clear();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    launch = (_) async => true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'launch');
          final args = call.arguments as Map;
          expect(args['useSafariVC'], false);
          expect(args['useWebView'], false);
          final uri = Uri.parse(args['url'] as String);
          calls.add(uri);
          return launch(uri);
        });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('installed VChat receives the user without opening the store', () async {
    expect(await VChatLauncher.open('user & +/=?'), true);
    expect(calls, hasLength(1));
    expect(calls.single.scheme, 'veryfyd-messenger');
    expect(calls.single.host, 'open-chat');
    expect(calls.single.queryParameters['currentUserId'], 'user & +/=?');
    expect(calls.single.queryParameters['userId'], '');
  });

  test('false launch result opens the exact Android listing', () async {
    launch = (uri) async => uri.scheme == 'market';
    expect(await VChatLauncher.open('user'), true);
    expect(calls, hasLength(2));
    expect(
      calls.last.toString(),
      'market://details?id=com.veryfyd.veryfyd_chat',
    );
  });

  test('platform exceptions fall back to the exact browser listing', () async {
    launch = (uri) async {
      if (uri.scheme != 'https') {
        throw PlatformException(code: 'not_available');
      }
      return true;
    };
    expect(await VChatLauncher.open('user'), true);
    expect(calls, hasLength(3));
    expect(
      calls.last.toString(),
      'https://play.google.com/store/apps/details?id=com.veryfyd.veryfyd_chat',
    );
  });

  test('failure of app and both store handlers reports failure', () async {
    launch = (_) async => false;
    expect(await VChatLauncher.open('user'), false);
    expect(calls, hasLength(3));
  });

  test('missing iOS app opens the default VChat TestFlight invitation', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    launch = (uri) async => uri.scheme == 'https';
    expect(await VChatLauncher.open('user'), true);
    expect(calls, hasLength(2));
    expect(calls.last.toString(), 'https://testflight.apple.com/join/wb6P4Ffm');
  });

  test('missing iOS app opens the configured TestFlight invitation', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    launch = (uri) async => uri.scheme == 'https';
    expect(
      await VChatLauncher.open(
        'user',
        testFlightUrl: 'https://testflight.apple.com/join/TestCode',
      ),
      true,
    );
    expect(calls, hasLength(2));
    expect(calls.last.toString(), 'https://testflight.apple.com/join/TestCode');
  });

  test('installed iOS app opens without visiting TestFlight', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(
      await VChatLauncher.open(
        'user',
        testFlightUrl: 'https://testflight.apple.com/join/TestCode',
      ),
      true,
    );
    expect(calls, hasLength(1));
  });

  test(
    'missing or invalid invitation never opens another app listing',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      launch = (_) async => false;
      for (final url in [
        '',
        'https://example.com/join/TestCode',
        'https://testflight.apple.com/join/',
      ]) {
        calls.clear();
        expect(await VChatLauncher.open('user', testFlightUrl: url), false);
        expect(calls, hasLength(1));
      }
    },
  );
}
