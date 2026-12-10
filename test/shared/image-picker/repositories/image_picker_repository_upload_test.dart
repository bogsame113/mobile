import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/shared/image-picker/repositories/image_picker_repository.dart';

void main() {
  late HttpServer server;
  late ImagePickerRepository repository;
  late Directory temp;
  late File video;
  late int requests;
  late int answeredBytes;

  // A request the server never reads: once the socket buffers are full the
  // phone cannot send another byte, which is what a stuck upload looks like.
  late bool stallFirstRequest;
  late List<Completer<void>> held;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    requests = 0;
    answeredBytes = 0;
    stallFirstRequest = true;
    held = [];
    temp = await Directory.systemTemp.createTemp('upload_stall_test');
    video = File('${temp.path}/clip.mp4')
      ..writeAsBytesSync(List.filled(24 * 1024 * 1024, 7));

    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      requests++;
      if (stallFirstRequest && requests == 1) {
        final hold = Completer<void>();
        held.add(hold);
        await hold.future;
        return;
      }
      await for (final chunk in request) {
        answeredBytes += chunk.length;
      }
      request.response.statusCode = 201;
      await request.response.close();
    });

    repository = ImagePickerRepository(
      apiClient: ApiClient(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        onSessionExpired: () {},
        onErrorMessage: (_) {},
        onLogoutMessage: (_, _) {},
      ),
    );
  });

  tearDown(() async {
    for (final hold in held) {
      if (!hold.isCompleted) hold.complete();
    }
    await server.close(force: true);
    await temp.delete(recursive: true);
  });

  Uri target() => Uri.parse('http://127.0.0.1:${server.port}/blob');

  test('an upload that stops moving is cut and tried again', () async {
    final progress = <double>[];

    await repository.uploadImageFile(
      target().toString(),
      video,
      onProgress: progress.add,
      stallTimeout: const Duration(milliseconds: 800),
    );

    expect(requests, 2);
    expect(answeredBytes, video.lengthSync());
    // The second attempt starts from zero again and ends complete.
    expect(progress.last, 1.0);
    expect(progress, contains(0.0));
  });

  test('a second stall fails with a clear message, not a hang', () async {
    stallFirstRequest = false;
    // Every request is held: both attempts stall.
    server.close(force: true);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    requests = 0;
    server.listen((request) async {
      requests++;
      final hold = Completer<void>();
      held.add(hold);
      await hold.future;
    });

    await expectLater(
      repository.uploadImageFile(
        Uri.parse('http://127.0.0.1:${server.port}/blob').toString(),
        video,
        stallTimeout: const Duration(milliseconds: 600),
      ),
      throwsA(
        isA<Exception>().having(
          (e) => e.toString(),
          'message',
          contains('stalled'),
        ),
      ),
    );
    expect(requests, 2);
  });

  test('a normal upload is not interrupted', () async {
    stallFirstRequest = false;
    final progress = <double>[];

    await repository.uploadImageFile(
      target().toString(),
      video,
      onProgress: progress.add,
      stallTimeout: const Duration(seconds: 5),
    );

    expect(requests, 1);
    expect(answeredBytes, video.lengthSync());
    expect(progress.last, 1.0);
  });
}
