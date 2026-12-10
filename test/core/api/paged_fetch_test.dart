import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/core/api/paged_fetch.dart';

void main() {
  PageData<int> pageOf(int page, {required int pages, int size = 3}) {
    return PageData<int>(
      items: List.generate(size, (i) => page * 100 + i),
      hasNext: page < pages,
    );
  }

  test('collects every page until the last one', () async {
    final requested = <int>[];
    final result = await fetchAllPages<int>(
      loadPage: (page) async {
        requested.add(page);
        return pageOf(page, pages: 3);
      },
    );

    expect(requested, [1, 2, 3]);
    expect(result.items.length, 9);
    expect(result.truncated, isFalse);
  });

  test('stops at maxPages and says the list is not complete', () async {
    var calls = 0;
    final result = await fetchAllPages<int>(
      maxPages: 4,
      loadPage: (page) async {
        calls++;
        return pageOf(page, pages: 100);
      },
    );

    expect(calls, 4);
    expect(result.items.length, 12);
    expect(result.truncated, isTrue);
  });

  test('stops once maxItems are collected', () async {
    var calls = 0;
    final result = await fetchAllPages<int>(
      maxItems: 7,
      loadPage: (page) async {
        calls++;
        return pageOf(page, pages: 100);
      },
    );

    expect(calls, 3);
    expect(result.items.length, 9);
    expect(result.truncated, isTrue);
  });

  test('a single page is not truncated', () async {
    final result = await fetchAllPages<int>(
      loadPage: (page) async => pageOf(page, pages: 1),
    );

    expect(result.items.length, 3);
    expect(result.truncated, isFalse);
  });

  test('stops when the caller no longer wants the result', () async {
    var calls = 0;
    var wanted = true;
    final result = await fetchAllPages<int>(
      shouldContinue: () => wanted,
      loadPage: (page) async {
        calls++;
        wanted = false;
        return pageOf(page, pages: 10);
      },
    );

    expect(calls, 1);
    expect(result.truncated, isTrue);
  });

  test('an error from a page reaches the caller', () async {
    expect(
      fetchAllPages<int>(
        loadPage: (page) async {
          if (page == 2) throw StateError('server down');
          return pageOf(page, pages: 5);
        },
      ),
      throwsStateError,
    );
  });
}
