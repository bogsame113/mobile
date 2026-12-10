import 'package:flutter/material.dart';
import '../../repositories/reaction_repository.dart';
// import '../../bloc/reaction_bloc.dart';
// import '../../bloc/reaction_event.dart';

import 'package:veryfyd/shared/image/widgets/app_image.dart';
import 'package:veryfyd/shared/widgets/account_display_name.dart';

enum ReactionType { post, comment }

class ReactionSummary extends StatefulWidget {
  final ReactionType type;
  final Object id; // accepts String or int

  const ReactionSummary({super.key, required this.type, required this.id});

  /// Convenience constructor that accepts the string union: 'post' | 'comment'
  factory ReactionSummary.fromParams({Key? key, required String type, required Object id}) {
    final t = type.toLowerCase() == 'comment' ? ReactionType.comment : ReactionType.post;
    return ReactionSummary(key: key, type: t, id: id);
  }

  @override
  State<ReactionSummary> createState() => _ReactionSummaryState();
}

class _ReactionSummaryState extends State<ReactionSummary>
    with SingleTickerProviderStateMixin {
  String get _typeName => widget.type.toString().split('.').last;

  List<dynamic> _reactionList = [];

  // ---------------------------------------------------------------------------
  // Per-tab cache. Keyed by reaction_id (null = "All").
  // All tabs are fetched in parallel on open; switching tabs reads from here
  // with no network call and no loading indicator.
  // ---------------------------------------------------------------------------
  final Map<String?, List<dynamic>> _tabData = {};
  final Map<String?, bool> _tabHasMore = {};
  final Map<String?, int> _tabPage = {};
  /// Tabs whose initial page-1 fetch failed during pre-loading.
  final Set<String?> _tabLoadFailed = {};
  /// Tabs whose per-tab retry is in progress (shows a spinner instead of
  /// "No reactions found." while the retry fetch is in flight).
  final Set<String?> _tabRetrying = {};
  /// Per-tab scroll-reset generation. Incremented only when a tab's data is
  /// fully replaced (retry success), NOT on pagination appends. Used as the
  /// ValueKey for each ListView so scroll position resets after a retry but
  /// survives normal pagination loads.
  final Map<String?, int> _tabResetGeneration = {};

  bool _isLoadingInitial = true;
  bool _summaryLoadError = false;
  /// Separate re-entrancy flag so rapid retry taps cannot start a second
  /// concurrent load. NOT used for UI decisions — _isLoadingInitial handles that.
  bool _loadInProgress = false;

  // Pagination state — pinned to a specific tab via _loadingMoreType so that
  // adjacent live TabBarView pages never show another tab's loading/error footer.
  bool _isLoadingMore = false;
  bool _loadMoreError = false;
  /// The tab (reaction_id) that owns the current _isLoadingMore / _loadMoreError
  /// state. null when no load is in progress.
  String? _loadingMoreType = _kNoTab;
  // Sentinel distinct from null (which is a valid reaction_id = "All").
  static const String _kNoTab = '__no_tab__';

  /// The reaction_id of the currently visible tab (null = "All").
  String? _currentReactionType;

  TabController? _tabController;

  /// Incremented when a NEW pagination request starts or when the user switches
  /// tabs. Used to discard stale pagination responses if the tab changes mid-load.
  int _paginationGeneration = 0;

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  @override
  void initState() {
    super.initState();
    _initReactionSummary();
  }

  @override
  void dispose() {
    _tabController?.removeListener(_onTabChanged);
    _tabController?.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Tab controller
  // ---------------------------------------------------------------------------

  /// Fires on every TabController notification. We only act once the animation
  /// has fully settled (indexIsChanging == false). Tab switches are served from
  /// cache — no network call, no loading indicator.
  void _onTabChanged() {
    final controller = _tabController;
    if (controller == null) return;
    if (controller.indexIsChanging) return;

    // Bounds-check: _reactionList may have changed length since this controller
    // was created (e.g. during a retry).
    if (controller.index >= _reactionList.length) return;

    final targetType = _reactionList[controller.index]['reaction_id'] as String?;
    // Guard prevents a spurious setState when the listener fires without an
    // actual index change (e.g. offset returns to 0 after a cancelled swipe).
    if (targetType != _currentReactionType) {
      _switchToTab(targetType);
    }
  }

  // ---------------------------------------------------------------------------
  // Data loading
  // ---------------------------------------------------------------------------

  Future<void> _initReactionSummary() async {
    // Re-entrancy guard: two rapid retry taps can arrive before the repaint
    // removes the button. Use _loadInProgress (starts false) — NOT _isLoadingInitial
    // (starts true, would block the very first call from initState).
    if (_loadInProgress) return;
    _loadInProgress = true;
    setState(() {
      _isLoadingInitial = true;
      _summaryLoadError = false;
      _tabData.clear();
      _tabHasMore.clear();
      _tabPage.clear();
      _tabLoadFailed.clear();
      _tabRetrying.clear();
      _tabResetGeneration.clear();
    });

    try {
      // Step 1: fetch the "All" tab (no reaction_type filter) with include_users.
      // The response includes reaction_summary — per-type counts — so this single
      // call replaces the separate getReactionSummary() call that used a different
      // code path (include_users=false) with no error handling of its own.
      // _fetchPage catches all errors and returns null, so this never throws.
      final allResult = await _fetchPage(null, page: 1);

      if (!mounted) { _loadInProgress = false; return; }

      if (allResult == null) {
        // The "All" fetch failed — cannot build tab structure.
        _tabController?.removeListener(_onTabChanged);
        _tabController?.dispose();
        setState(() {
          _tabController = null;
          _reactionList = [];
          _summaryLoadError = true;
          _isLoadingInitial = false;
        });
        _loadInProgress = false;
        return;
      }

      // Build tab list from reaction_summary (populated when reaction_type is null).
      // ReactionSummaryItem uses 'id' for the reaction UUID; map it to 'reaction_id'
      // to match the key the rest of this widget reads throughout.
      final summaryItems =
          (allResult['reaction_summary']?['reactions'] as List<dynamic>?) ?? [];
      final totalCount =
          (allResult['reaction_summary']?['total_count'] as int?) ??
          (allResult['total_reactions'] as int?) ??
          0;

      final reactionList = <dynamic>[
        {'emoji': '', 'reaction_id': null, 'count': totalCount},
        // Entries with a null id are dropped: a null reaction_id collides with
        // the "All" tab key and would show the full user list under a specific
        // reaction label.
        ...summaryItems
            .where((r) => r['id'] != null)
            .map((r) => {
              'reaction_id': r['id']?.toString(),
              'emoji': r['emoji'],
              'count': r['count'],
            }),
      ];

      // Step 2: fetch page 1 of each specific tab in parallel. The "All" tab is
      // already loaded from Step 1 — skip it. _fetchPage returns null on error so
      // Future.wait never throws even if individual tabs fail.
      final specificTypes = reactionList
          .skip(1) // skip the "All" entry (reaction_id == null)
          .map((r) => r['reaction_id'] as String?)
          .where((id) => id != null)
          .cast<String>()
          .toList();
      final results = await Future.wait(
        specificTypes.map((type) => _fetchPage(type, page: 1)),
      );

      if (!mounted) { _loadInProgress = false; return; }

      final Map<String?, List<dynamic>> tabData = {};
      final Map<String?, bool> tabHasMore = {};
      final Map<String?, int> tabPage = {};
      final Set<String?> tabLoadFailed = {};

      // Store the already-loaded "All" tab directly from Step 1.
      tabData[null] = (allResult['reactions'] as List<dynamic>?) ?? [];
      tabHasMore[null] =
          (allResult['pagination'] as Map<String, dynamic>?)?['hasNextPage']
              as bool? ??
          false;
      tabPage[null] = 1;

      // Store each specific tab result.
      for (int i = 0; i < specificTypes.length; i++) {
        final type = specificTypes[i];
        final result = results[i];
        if (result != null) {
          tabData[type] = (result['reactions'] as List<dynamic>?) ?? [];
          tabHasMore[type] =
              (result['pagination'] as Map<String, dynamic>?)?['hasNextPage']
                  as bool? ??
              false;
          tabPage[type] = 1;
        } else {
          tabData[type] = [];
          tabHasMore[type] = false;
          tabLoadFailed.add(type);
        }
      }

      // Build the tab controller inline — constructing it before setState and
      // assigning it inside the same call avoids the one-frame skeleton flash
      // that addPostFrameCallback produces.
      _tabController?.removeListener(_onTabChanged);
      _tabController?.dispose();
      final newController =
          TabController(length: reactionList.length, vsync: this);
      newController.addListener(_onTabChanged);

      setState(() {
        _reactionList = reactionList;
        _tabData.addAll(tabData);
        _tabHasMore.addAll(tabHasMore);
        _tabPage.addAll(tabPage);
        _tabLoadFailed.addAll(tabLoadFailed);
        _currentReactionType = null; // "All" tab selected by default
        _tabController = newController;
        _isLoadingInitial = false;
      });
      _loadInProgress = false;
    } catch (error) {
      if (!mounted) { _loadInProgress = false; return; }
      // Dispose the previous TabController (if any) before clearing state so
      // its AnimationController ticker is released and doesn't leak.
      _tabController?.removeListener(_onTabChanged);
      _tabController?.dispose();
      setState(() {
        _tabController = null;
        _reactionList = [];
        _summaryLoadError = true;
        _isLoadingInitial = false;
      });
      _loadInProgress = false;
    }
  }

  /// Fetches one page of reactions for [type]. Returns null on any error so
  /// Future.wait([...]) never throws even if individual tabs fail.
  Future<Map<String, dynamic>?> _fetchPage(String? type,
      {required int page}) async {
    try {
      return await ReactionRepository().getReactionSummary2(
        _typeName,
        widget.id.toString(),
        page: page,
        size: 20,
        includeUsers: true,
        reactionType: type ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  /// Switches the visible tab instantly from cached data — no network call.
  void _switchToTab(String? targetType) {
    // Advance the pagination generation so any in-flight pagination for the
    // previous tab discards its result when it arrives.
    _paginationGeneration++;
    setState(() {
      _currentReactionType = targetType;
      _isLoadingMore = false;
      _loadMoreError = false;
      _loadingMoreType = _kNoTab;
    });
  }

  /// Retries the initial page-1 fetch for a tab that failed during pre-loading.
  Future<void> _retryTabLoad(String? type) async {
    // Re-entrancy guard: two rapid taps on the retry GestureDetector can arrive
    // before the repaint removes it. _tabRetrying is mutated synchronously
    // inside setState, so the second call always sees the guard as true.
    if (_tabRetrying.contains(type)) return;
    setState(() {
      _tabLoadFailed.remove(type);
      _tabRetrying.add(type); // show spinner during the retry fetch
    });
    final result = await _fetchPage(type, page: 1);
    if (!mounted) return;
    setState(() {
      _tabRetrying.remove(type);
      if (result != null) {
        _tabData[type] = (result['reactions'] as List<dynamic>?) ?? [];
        _tabHasMore[type] =
            (result['pagination'] as Map<String, dynamic>?)?['hasNextPage']
                as bool? ??
            false;
        _tabPage[type] = 1;
        // Increment reset generation so the ListView's ValueKey changes and
        // scroll position resets to the top for the replaced data.
        _tabResetGeneration[type] = (_tabResetGeneration[type] ?? 0) + 1;
      } else {
        _tabData[type] = [];
        _tabHasMore[type] = false;
        _tabLoadFailed.add(type);
      }
    });
  }

  Future<void> _loadMoreReactions() async {
    final type = _currentReactionType;
    if (_isLoadingMore || !(_tabHasMore[type] ?? false)) return;

    final gen = ++_paginationGeneration;
    final nextPage = (_tabPage[type] ?? 1) + 1;

    setState(() {
      _isLoadingMore = true;
      _loadMoreError = false;
      _loadingMoreType = type;
    });

    try {
      final value = await ReactionRepository().getReactionSummary2(
        _typeName,
        widget.id.toString(),
        page: nextPage,
        size: 20,
        includeUsers: true,
        reactionType: type ?? '',
      );

      // Discard if tab switched while pagination was in flight.
      if (!mounted || gen != _paginationGeneration) return;

      // A null response signals a transient failure (some repository
      // implementations return null instead of throwing). Surface the retry
      // footer and leave _tabHasMore intact so the user can try again.
      if (value == null) {
        setState(() {
          _isLoadingMore = false;
          _loadMoreError = true;
          // Keep _loadingMoreType set so the retry footer stays on the right tab.
        });
        return;
      }

      final newReactions = (value['reactions'] as List<dynamic>?) ?? [];
      final hasNextPage =
          (value['pagination'] as Map<String, dynamic>?)?['hasNextPage']
              as bool? ??
          false;

      setState(() {
        // Always advance the page cursor so a subsequent load doesn't re-fetch
        // the same page. Treat an empty reactions list as terminal regardless of
        // hasNextPage: an empty page with hasNextPage:true would re-trigger
        // load-more immediately on the next ScrollEndNotification, creating an
        // unbounded request loop (violates the workspace request-budget rules).
        // If the server genuinely has items on a later page, the user can
        // pull-to-refresh to try again — that is a recoverable UX trade-off.
        _tabPage[type] = nextPage;
        _tabHasMore[type] = hasNextPage && newReactions.isNotEmpty;
        if (newReactions.isNotEmpty) {
          _tabData[type] = [...(_tabData[type] ?? []), ...newReactions];
        }
        _isLoadingMore = false;
        _loadMoreError = false;
        _loadingMoreType = _kNoTab;
      });
    } catch (error) {
      if (!mounted || gen != _paginationGeneration) return;
      setState(() {
        _isLoadingMore = false;
        _loadMoreError = true;
        // Keep _loadingMoreType set so the retry footer stays on the right tab.
      });
    }
  }

  void _onScrolledToBottom() {
    // Guard _loadMoreError: on iOS BouncingScrollPhysics, bounce-back after
    // reaching maxScrollExtent fires a ScrollEndNotification that lands here.
    // Without this guard the error footer ("Tap to retry") would silently
    // auto-retry on scroll, breaking the explicit-tap contract.
    if (_isLoadingMore || _loadMoreError || !(_tabHasMore[_currentReactionType] ?? false)) return;
    _loadMoreReactions();
  }

  // ---------------------------------------------------------------------------
  // UI builders
  // ---------------------------------------------------------------------------

  Widget _buildSkeletonItem(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final skeletonColor = isDarkMode ? Colors.grey[800] : Colors.grey[300];

    return ListTile(
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(color: skeletonColor, shape: BoxShape.circle),
      ),
      title: Container(
        height: 16,
        width: 120,
        decoration: BoxDecoration(
            color: skeletonColor, borderRadius: BorderRadius.circular(4)),
      ),
      trailing: const SizedBox(width: 24, height: 24),
    );
  }

  Widget _buildSkeletonLoader(BuildContext context) {
    return ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      itemCount: 5,
      itemBuilder: (_, __) => _buildSkeletonItem(context),
    );
  }

  /// Builds the user list for [tabType]. Each TabBarView page calls this with
  /// its own fixed type rather than reading shared _currentReactionType, so
  /// adjacent live pages (kept in cache by TabBarView) each show their own
  /// data during swipe animations.
  ///
  /// Pagination controls (_isLoadingMore / _loadMoreError) are only meaningful
  /// for the visible tab, so they are shown only when [tabType] matches
  /// [_currentReactionType].
  Widget _buildUserListForType(String? tabType) {
    // Retry in progress for this tab — show a spinner.
    if (_tabRetrying.contains(tabType)) {
      return const Center(child: CircularProgressIndicator());
    }

    // Tab failed to pre-load — offer a retry.
    if (_tabLoadFailed.contains(tabType)) {
      return Center(
        child: GestureDetector(
          onTap: () => _retryTabLoad(tabType),
          child: const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Failed to load. Tap to retry.',
              style: TextStyle(color: Colors.grey),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final list = _tabData[tabType] ?? [];

    if (list.isEmpty) {
      return const Center(child: Text('No reactions found.'));
    }

    // Show pagination controls only for the tab that owns the current
    // loading/error state, not just the visually active tab. This prevents
    // adjacent live TabBarView pages from showing another tab's footer during
    // a swipe animation.
    final showFooter = tabType == _loadingMoreType && (_isLoadingMore || _loadMoreError);

    return NotificationListener<ScrollEndNotification>(
      onNotification: (notification) {
        // Only react to scroll events on the active tab. TabBarView's
        // horizontal PageScrollPhysics can send ScrollEndNotifications from
        // the page-transition direction; vertical ones come from this list.
        if (tabType != _currentReactionType) return false;
        final metrics = notification.metrics;
        // Guard maxScrollExtent > 0 to prevent spurious load-more on iOS
        // BouncingScrollPhysics when both pixels and maxScrollExtent are 0.
        if (metrics.maxScrollExtent > 0 &&
            metrics.pixels >= metrics.maxScrollExtent) {
          _onScrolledToBottom();
        }
        return false;
      },
      child: ListView.builder(
        // ValueKey resets scroll to the top only when data is fully replaced
        // (after a successful retry). It does NOT change on pagination appends
        // (_tabPage increments), so the scroll position is preserved after
        // loading more rows.
        key: ValueKey('$tabType-${_tabResetGeneration[tabType] ?? 0}'),
        itemCount: list.length + (showFooter ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == list.length) {
            if (_loadMoreError) {
              return GestureDetector(
                onTap: _loadMoreReactions,
                child: Container(
                  padding: const EdgeInsets.all(16),
                  alignment: Alignment.center,
                  child: const Text(
                    'Failed to load more. Tap to retry.',
                    style: TextStyle(color: Colors.grey),
                  ),
                ),
              );
            }
            return Container(
              padding: const EdgeInsets.all(16),
              alignment: Alignment.center,
              child: const CircularProgressIndicator(),
            );
          }

          final entry = list[index];
          if (entry == null) return const SizedBox.shrink();
          final user = entry['user'];
          if (user == null) return const SizedBox.shrink();
          final firstName = (user['firstName'] as String?) ?? '';
          final reaction = entry['reaction'];
          final reactionEmoji =
              reaction != null ? ((reaction['emoji'] as String?) ?? '') : '';

          return ListTile(
            leading: AppImage(
              containerName: 'user',
              fileId: user['profile']?['profilePic'] ?? '',
              width: 40,
              height: 40,
              shape: ImageShape.circle,
              rendition: 'thumb',
              noImageUrl: 'assets/images/no-profile-pic.png',
              placeholder: CircleAvatar(
                radius: 20,
                backgroundColor: Colors.grey[300],
                child: Text(
                  firstName.isNotEmpty ? firstName[0].toUpperCase() : '?',
                  style: TextStyle(
                    color: Colors.grey[600],
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              errorWidget: CircleAvatar(
                radius: 20,
                backgroundColor: Colors.grey[300],
                child: Text(
                  firstName.isNotEmpty ? firstName[0].toUpperCase() : '?',
                  style: TextStyle(
                    color: Colors.grey[600],
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
            title: AccountDisplayName(
              authorId: user['id']?.toString(),
              realName: "${user['firstName'] ?? ''} ${user['lastName'] ?? ''}",
              nickname: user['profile']?['userName'] ?? '',
              useNickname: user['profile']?['useNickname'] == true,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Text(
              reactionEmoji,
              style: const TextStyle(fontSize: 20),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingInitial) {
      return Scaffold(
        appBar: AppBar(title: const Text('People who reacted')),
        body: _buildSkeletonLoader(context),
      );
    }

    if (_reactionList.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('People who reacted')),
        body: Center(
          child: _summaryLoadError
              ? GestureDetector(
                  onTap: _initReactionSummary,
                  child: const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Failed to load reactions. Tap to retry.',
                      style: TextStyle(color: Colors.grey),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : const Text('No reactions found.'),
        ),
      );
    }

    final controller = _tabController;
    if (controller == null) {
      // Defensive fallback — not an expected state: _initReactionSummary sets
      // _tabController atomically in the same setState as _reactionList.
      return Scaffold(
        appBar: AppBar(title: const Text('People who reacted')),
        body: _buildSkeletonLoader(context),
      );
    }

    final tabs = _reactionList
        .map((r) => Tab(
              child: r['reaction_id'] == null
                  ? Text('All ${r['count'] ?? 0}',
                      style: const TextStyle(fontSize: 16))
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(r['emoji'] ?? '',
                            style: const TextStyle(fontSize: 24)),
                        const SizedBox(width: 4),
                        Text('${r['count'] ?? 0}',
                            style: const TextStyle(fontSize: 14)),
                      ],
                    ),
            ))
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('People who reacted'),
        bottom: TabBar(
          controller: controller,
          isScrollable: true,
          tabs: tabs,
          // onTap handles the case where the user taps the already-active tab
          // (no index change → _onTabChanged never fires). For a different tab,
          // onTap fires before the animation; _onTabChanged fires after it
          // settles and the _currentReactionType guard blocks the duplicate.
          onTap: (index) {
            if (index >= _reactionList.length) return;
            final targetType = _reactionList[index]['reaction_id'] as String?;
            if (targetType != _currentReactionType) {
              _switchToTab(targetType);
            }
          },
        ),
      ),
      body: TabBarView(
        controller: controller,
        // Each child receives its own fixed tab type. This ensures adjacent
        // pages kept alive by TabBarView (for smooth swipe animations) each
        // display their own cached data rather than sharing _currentReactionType.
        children: _reactionList
            .map((r) {
              final tabType = r['reaction_id'] as String?;
              return Builder(
                  builder: (context) => _buildUserListForType(tabType));
            })
            .toList(),
      ),
    );
  }
}
