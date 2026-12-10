import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/media/asset_file_size.dart';
import 'package:wechat_assets_picker/wechat_assets_picker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.fluttercandies/photo_manager');
  var calls = 0;
  late Future<Object?> Function(MethodCall call) handler;

  AssetEntity video(String id) => AssetEntity(
    id: id,
    typeInt: AssetType.video.index,
    width: 1920,
    height: 1080,
    duration: 60,
  );

  setUp(() {
    calls = 0;
    handler = (call) async {
      calls++;
      return 123456789;
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) {
          if (call.method == 'getFileSize') return handler(call);
          return Future<Object?>.value(null);
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('reads the size of an asset without copying it', () async {
    expect(await AssetFileSize.of(video('size-a')), 123456789);
  });

  test('remembers the answer', () async {
    await AssetFileSize.of(video('size-b'));
    await AssetFileSize.of(video('size-b'));
    expect(calls, 1);
  });

  test('asks once for lookups that run together', () async {
    final asset = video('size-c');
    final results = await Future.wait([
      AssetFileSize.of(asset),
      AssetFileSize.of(asset),
      AssetFileSize.of(asset),
    ]);
    expect(results, everyElement(123456789));
    expect(calls, 1);
  });

  test('an unknown size is null, never an error', () async {
    handler = (call) async => throw PlatformException(code: 'unavailable');
    expect(await AssetFileSize.of(video('size-d')), isNull);

    handler = (call) async => 0;
    expect(await AssetFileSize.of(video('size-e')), isNull);
  });

  test('never runs more lookups at once than the limit', () async {
    var running = 0;
    var peak = 0;
    handler = (call) async {
      running++;
      if (running > peak) peak = running;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      running--;
      return 1000;
    };

    await Future.wait([
      for (var i = 0; i < 12; i++) AssetFileSize.of(video('size-many-$i')),
    ]);

    expect(peak, lessThanOrEqualTo(AssetFileSize.maxConcurrent));
  });
}
