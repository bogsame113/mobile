import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:veryfyd/shared/widgets/facebook_style_media_container.dart';

/// Every request fails: the pictures only need to be pages of the carousel.
class _OfflineApiClient extends ApiClient {
  _OfflineApiClient() : super(baseUrl: 'http://127.0.0.1:9/v1');

  @override
  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async => throw DioException(requestOptions: RequestOptions(path: path));

  @override
  Future<Response> post(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async => throw DioException(requestOptions: RequestOptions(path: path));
}

Widget _carousel(String? postId) => FacebookStyleMediaContainer(
  key: ValueKey('media-$postId'),
  postId: postId,
  imageFileIds: const ['a', 'b', 'c'],
  mediaHeight: 200,
);

/// Pumps [postIds] as carousels of one list, as a feed shows them, and returns the ids that are on
/// screen: removing one from it is the card scrolling out of the list's reach, adding it back is
/// the card coming back with a State of its own.
///
/// [keyedList] puts a PageStorageKey on the list, as the lists of the search results have.
Future<ValueNotifier<List<String?>>> _pump(
  WidgetTester tester,
  List<String?> postIds, {
  bool keyedList = false,
}) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final getIt = GetIt.instance;
  await getIt.reset();
  addTearDown(getIt.reset);
  getIt.registerSingleton<ApiClient>(_OfflineApiClient());
  getIt.registerLazySingleton<ImageRepository>(() => ImageRepository());
  final shown = ValueNotifier<List<String?>>(postIds);
  addTearDown(shown.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ValueListenableBuilder<List<String?>>(
          valueListenable: shown,
          builder:
              (_, ids, _) => ListView(
                key: keyedList ? const PageStorageKey<String>('feed') : null,
                children: [for (final id in ids) _carousel(id)],
              ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  return shown;
}

Finder _pager(String? postId) =>
    find.descendant(of: find.byKey(ValueKey('media-$postId')), matching: find.byType(PageView));

/// The picture a carousel is on, from its pager.
int _page(WidgetTester tester, String? postId) =>
    tester.widget<PageView>(_pager(postId)).controller!.page!.round();

/// The picture the dots of a carousel say it is on: the larger dot, counted from the left.
int _dot(WidgetTester tester, String? postId) {
  final dots = find.descendant(
    of: find.byKey(ValueKey('media-$postId')),
    matching: find.byWidgetPredicate((w) {
      if (w is! Container) return false;
      final width = w.constraints?.maxWidth;
      final decoration = w.decoration;
      return (width == 6 || width == 8) &&
          decoration is BoxDecoration &&
          decoration.shape == BoxShape.circle;
    }),
  );
  expect(dots, findsNWidgets(3), reason: 'one dot for each picture');
  return [
    for (var i = 0; i < 3; i++) tester.widget<Container>(dots.at(i)).constraints!.maxWidth == 8,
  ].indexOf(true);
}

Future<void> _swipe(WidgetTester tester, String? postId, {int pictures = 1}) async {
  for (var i = 0; i < pictures; i++) {
    await tester.drag(_pager(postId), const Offset(-300, 0));
    // Not pumpAndSettle: the pictures that cannot load keep a spinner turning.
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }
}

/// The carousel of [postId] scrolled out of the list and back.
Future<void> _remount(
  WidgetTester tester,
  ValueNotifier<List<String?>> shown,
  String? postId,
) async {
  final all = shown.value;
  shown.value = [
    for (final id in all)
      if (id != postId) id,
  ];
  await tester.pump(const Duration(milliseconds: 100));
  expect(_pager(postId), findsNothing);
  shown.value = all;
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('a carousel comes back on the picture it was left on, dots included', (tester) async {
    final shown = await _pump(tester, ['p1']);
    expect([_page(tester, 'p1'), _dot(tester, 'p1')], [0, 0]);

    await _swipe(tester, 'p1', pictures: 2);
    expect([_page(tester, 'p1'), _dot(tester, 'p1')], [2, 2]);

    await _remount(tester, shown, 'p1');

    expect([_page(tester, 'p1'), _dot(tester, 'p1')], [2, 2]);
  });

  testWidgets('each post has its own picture, in a list that keeps the position of its views', (
    tester,
  ) async {
    final shown = await _pump(tester, ['p1', 'p2'], keyedList: true);
    await _swipe(tester, 'p2');
    await _swipe(tester, 'p1', pictures: 2);
    expect([_page(tester, 'p1'), _page(tester, 'p2')], [2, 1]);

    await _remount(tester, shown, 'p2');

    expect([_page(tester, 'p1'), _page(tester, 'p2')], [2, 1]);
    expect([_dot(tester, 'p1'), _dot(tester, 'p2')], [2, 1]);
  });

  testWidgets('a post never swiped does not take the picture another post was left on', (
    tester,
  ) async {
    final shown = await _pump(tester, ['p1', 'p2'], keyedList: true);
    await _swipe(tester, 'p1', pictures: 2);

    await _remount(tester, shown, 'p2');

    expect([_page(tester, 'p2'), _dot(tester, 'p2')], [0, 0]);
    expect(_page(tester, 'p1'), 2);
  });

  testWidgets('a carousel without a post id starts on the first picture again', (tester) async {
    final shown = await _pump(tester, [null]);
    await _swipe(tester, null, pictures: 2);
    expect(_page(tester, null), 2);

    await _remount(tester, shown, null);

    expect([_page(tester, null), _dot(tester, null)], [0, 0]);
  });
}
