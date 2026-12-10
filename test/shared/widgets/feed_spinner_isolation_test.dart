import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/shared/media/feed_video_focus.dart';
import 'package:veryfyd/shared/widgets/facebook_style_media_container.dart';

class _ApiClient extends Mock implements ApiClient {}

/// The size of the layer a repaint of [finder] stays inside: the nearest
/// ancestor render object that is a repaint boundary.
Size _repaintBoundarySize(WidgetTester tester, Finder finder) {
  RenderObject? object = tester.renderObject(finder);
  while (object != null && !object.isRepaintBoundary) {
    object = object.parent;
  }
  return (object! as RenderBox).size;
}

void main() {
  late _ApiClient apiClient;
  setUp(() {
    apiClient = _ApiClient();
    GetIt.instance.registerSingleton<ApiClient>(apiClient);
    FeedVideoFocus.instance.reset();
  });
  tearDown(() async {
    await GetIt.instance.reset();
  });

  // A spinner repaints every frame. Without a layer of its own, that repaint
  // is the whole card's (header, poster, caption, actions), which the feed
  // timeline showed as repeated long paints.
  testWidgets('the spinner of a picture being fetched repaints only itself', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FacebookStyleMediaContainer(
            imageFileIds: ['picture.jpg'],
            mediaHeight: 200,
          ),
        ),
      ),
    );

    final spinner = find.byType(CircularProgressIndicator);
    expect(spinner, findsOneWidget);
    expect(_repaintBoundarySize(tester, spinner), const Size(24, 24));
  });

  testWidgets('the loader over a video poster repaints only itself', (
    tester,
  ) async {
    when(() => apiClient.post(any(), data: any(named: 'data'))).thenAnswer(
      (_) async => Response(
        requestOptions: RequestOptions(path: '/multimedia/video-playback-state'),
        statusCode: 200,
        // Still being prepared, with nothing to play yet: the loader shows.
        data: {'status': 'processing', 'should_poll': false},
      ),
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FacebookStyleMediaContainer(
            imageFileIds: ['loader.mp4'],
            mediaHeight: 200,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));

    final loader = find.byWidgetPredicate(
      (widget) => widget.runtimeType.toString() == '_VeryfydVideoLoader',
    );
    expect(loader, findsOneWidget);
    // The loader is 54 logical pixels square by default.
    expect(_repaintBoundarySize(tester, loader), const Size(54, 54));

    // Let the 1.3 s spin go on without error, then leave.
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
