import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/config/runtime_flags.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    RuntimeFlags.resetForTesting();
  });

  test('every flag is on by default', () {
    expect(RuntimeFlags.isEnabled(RuntimeFlags.connectionStream), isTrue);
    expect(RuntimeFlags.isEnabled(RuntimeFlags.videoPrefetch), isTrue);
    expect(RuntimeFlags.isEnabled(RuntimeFlags.playbackPoll), isTrue);
    expect(RuntimeFlags.isEnabled(RuntimeFlags.frameTelemetry), isTrue);
    expect(RuntimeFlags.isEnabled('something-new'), isTrue);
  });

  test('a flag can be turned off and is kept', () async {
    await RuntimeFlags.set(RuntimeFlags.videoPrefetch, false);
    expect(RuntimeFlags.isEnabled(RuntimeFlags.videoPrefetch), isFalse);

    RuntimeFlags.resetForTesting();
    expect(RuntimeFlags.isEnabled(RuntimeFlags.videoPrefetch), isTrue);
    await RuntimeFlags.load();
    expect(RuntimeFlags.isEnabled(RuntimeFlags.videoPrefetch), isFalse);
  });

  test('a remote map only applies booleans', () async {
    await RuntimeFlags.applyRemote({
      RuntimeFlags.connectionStream: false,
      RuntimeFlags.playbackPoll: 'no',
      'other': 1,
    });

    expect(RuntimeFlags.isEnabled(RuntimeFlags.connectionStream), isFalse);
    expect(RuntimeFlags.isEnabled(RuntimeFlags.playbackPoll), isTrue);
    expect(RuntimeFlags.isEnabled('other'), isTrue);
  });
}
