/// One page of a paged list.
class PageData<T> {
  const PageData({required this.items, required this.hasNext});

  final List<T> items;
  final bool hasNext;
}

/// Everything [fetchAllPages] collected, and whether it stopped early.
class PagedFetchResult<T> {
  const PagedFetchResult({required this.items, required this.truncated});

  final List<T> items;

  /// True when the loop stopped at [maxPages] or [maxItems] while the server
  /// still had more, so the list is not the whole thing.
  final bool truncated;
}

/// Loads a paged list page by page with hard limits, so no screen can write
/// its own unbounded "load everything" loop.
///
/// Stops at the last page, at [maxPages], when [maxItems] are collected, or
/// when [shouldContinue] says the caller no longer wants the result. An error
/// from [loadPage] is rethrown; the caller decides what a failure means.
Future<PagedFetchResult<T>> fetchAllPages<T>({
  required Future<PageData<T>> Function(int page) loadPage,
  int maxPages = 50,
  int maxItems = 5000,
  bool Function()? shouldContinue,
}) async {
  assert(maxPages > 0, 'maxPages must be positive');
  assert(maxItems > 0, 'maxItems must be positive');

  final items = <T>[];
  var truncated = false;

  for (var page = 1; page <= maxPages; page++) {
    if (shouldContinue != null && !shouldContinue()) {
      return PagedFetchResult(items: items, truncated: true);
    }

    final data = await loadPage(page);
    items.addAll(data.items);

    if (!data.hasNext) return PagedFetchResult(items: items, truncated: false);

    if (items.length >= maxItems) {
      truncated = true;
      break;
    }
    if (page == maxPages) truncated = true;
  }

  return PagedFetchResult(items: items, truncated: truncated);
}
