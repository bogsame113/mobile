import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/session_cleanup.dart';

import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/features/group/models/group_model.dart';
import 'package:veryfyd/features/group/pages/group_detail_page.dart';
import 'package:veryfyd/features/group/repositories/group_repository.dart';
import 'package:veryfyd/features/post/pages/hashtag_posts_page.dart';
import 'package:veryfyd/features/post/pages/post_detail.dart';
import 'package:veryfyd/features/profile/pages/user_profile_view.dart';
import 'package:veryfyd/features/search/bloc/search_bloc.dart';
import 'package:veryfyd/features/search/bloc/search_event.dart';
import 'package:veryfyd/features/search/bloc/search_state.dart';
import 'package:veryfyd/features/search/models/search_user_result.dart';
import 'package:veryfyd/features/search/repositories/search_repository.dart';
import 'package:veryfyd/features/search/services/recent_searches_service.dart';
import 'package:veryfyd/features/search/widgets/hashtag_results_list.dart';
import 'package:veryfyd/features/search/widgets/hashtag_results_section.dart';
import 'package:veryfyd/features/search/widgets/people_results_list.dart';
import 'package:veryfyd/features/search/widgets/people_results_section.dart';
import 'package:veryfyd/features/search/widgets/post_results_list.dart';
import 'package:veryfyd/features/search/widgets/post_results_section.dart';
import 'package:veryfyd/features/search/widgets/recent_searches_list.dart';
import 'package:veryfyd/shared/image/widgets/app_image.dart';

// Tab indices
enum _CommunitySearchTab { all, communities, hashtags, people, mentions }

class GroupSearchPage extends StatefulWidget {
  final String initialQuery;

  const GroupSearchPage({super.key, this.initialQuery = ''});

  @override
  State<GroupSearchPage> createState() => _GroupSearchPageState();
}

class _GroupSearchPageState extends State<GroupSearchPage>
    with SingleTickerProviderStateMixin {
  static const String _recentKey = SessionCleanup.recentCommunitySearchesKey;
  static const int _maxRecent = 10;

  final GroupRepository _groupRepository = GroupRepository();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  late final TabController _tabController;
  late final SearchBloc _searchBloc;

  final _hashtagScrollCtrl = ScrollController();
  final _peopleScrollCtrl = ScrollController();
  final _mentionsScrollCtrl = ScrollController();

  // Communities state
  List<String> _recentSearches = [];
  List<Group> _communityResults = [];
  bool _isCommunitySearching = false;
  String? _communityError;
  Timer? _communityDebounce;

  _CommunitySearchTab _activeTab = _CommunitySearchTab.all;

  bool get _hasQuery => _searchController.text.trim().length >= 2;

  /// Returns true if the current user is a minor (user level == 0).
  bool get _currentUserIsMinor {
    final authState = context.read<AuthBloc>().state;
    if (authState is AuthAuthenticatedState) return authState.isMinor;
    return false;
  }

  @override
  void initState() {
    super.initState();
    final getIt = GetIt.instance;
    _searchBloc = SearchBloc(
      searchRepository: getIt<SearchRepository>(),
      recentSearchesService: getIt<RecentSearchesService>(),
    );
    _searchBloc.add(const LoadRecentSearches());

    _tabController = TabController(
      length: _CommunitySearchTab.values.length,
      vsync: this,
    );
    _tabController.addListener(_onTabChanged);
    _hashtagScrollCtrl.addListener(_onHashtagScroll);
    _peopleScrollCtrl.addListener(_onPeopleScroll);
    _mentionsScrollCtrl.addListener(_onMentionsScroll);

    _loadRecentSearches();

    if (widget.initialQuery.isNotEmpty) {
      _searchController.text = widget.initialQuery;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _fireSearch(widget.initialQuery);
      });
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _focusNode.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _communityDebounce?.cancel();
    _searchController.dispose();
    _focusNode.dispose();
    _tabController.dispose();
    _hashtagScrollCtrl.dispose();
    _peopleScrollCtrl.dispose();
    _mentionsScrollCtrl.dispose();
    _searchBloc.close();
    super.dispose();
  }

  // ─── Scroll pagination ───────────────────────────────────────────────────

  void _onTabChanged() {
    if (!_tabController.indexIsChanging) {
      final tab = _CommunitySearchTab.values[_tabController.index];
      if (tab != _activeTab) setState(() => _activeTab = tab);
    }
  }

  void _onHashtagScroll() {
    final pos = _hashtagScrollCtrl.position;
    if (pos.pixels > pos.maxScrollExtent * 0.8) {
      _searchBloc.add(const LoadMoreHashtags());
    }
  }

  void _onPeopleScroll() {
    final pos = _peopleScrollCtrl.position;
    if (pos.pixels > pos.maxScrollExtent * 0.8) {
      _searchBloc.add(const LoadMorePeople());
    }
  }

  void _onMentionsScroll() {
    final pos = _mentionsScrollCtrl.position;
    if (pos.pixels > pos.maxScrollExtent * 0.8) {
      _searchBloc.add(const LoadMoreMentions());
    }
  }

  // ─── Recent searches ─────────────────────────────────────────────────────

  Future<void> _loadRecentSearches() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_recentKey);
    if (raw == null) return;
    try {
      final decoded = jsonDecode(raw) as List;
      if (mounted) setState(() => _recentSearches = decoded.cast<String>());
    } catch (_) {}
  }

  Future<void> _saveRecentSearch(String term) async {
    final trimmed = term.trim();
    if (trimmed.isEmpty) return;
    final list = List<String>.from(_recentSearches);
    list.remove(trimmed);
    list.insert(0, trimmed);
    if (list.length > _maxRecent) list.removeRange(_maxRecent, list.length);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_recentKey, jsonEncode(list));
    if (mounted) setState(() => _recentSearches = list);
  }

  Future<void> _removeRecentSearch(String term) async {
    final list = List<String>.from(_recentSearches)..remove(term);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_recentKey, jsonEncode(list));
    if (mounted) setState(() => _recentSearches = list);
  }

  Future<void> _clearRecentSearches() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_recentKey);
    if (mounted) setState(() => _recentSearches = []);
  }

  // ─── Search ──────────────────────────────────────────────────────────────

  void _onQueryChanged(String value) {
    final trimmed = value.trim();
    if (trimmed.length < 2) {
      _communityDebounce?.cancel();
      _searchBloc.add(const SearchCleared());
      setState(() {
        _communityResults = [];
        _isCommunitySearching = false;
        _communityError = null;
      });
      return;
    }
    setState(() {});
    _communityDebounce?.cancel();
    _communityDebounce = Timer(const Duration(milliseconds: 400), () {
      _fireSearch(trimmed);
    });
    _searchBloc.add(SearchQueryChanged(value));
  }

  void _fireSearch(String query) {
    _runCommunitySearch(query);
    _searchBloc.add(SearchQueryChanged(query));
  }

  Future<void> _runCommunitySearch(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    setState(() {
      _isCommunitySearching = true;
      _communityError = null;
    });
    try {
      final response = await _groupRepository.searchPublicGroups(
        searchTerm: trimmed,
        pageNumber: 1,
        pageSize: 20,
      );
      if (!mounted || _searchController.text.trim() != trimmed) return;
      setState(() {
        _communityResults = response.items;
        _isCommunitySearching = false;
      });
    } catch (e) {
      if (!mounted || _searchController.text.trim() != trimmed) return;
      setState(() {
        _communityResults = [];
        _isCommunitySearching = false;
        _communityError = e.toString();
      });
    }
  }

  void _onSubmitted(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;
    _saveRecentSearch(trimmed);
    _searchBloc.add(SearchSubmitted(value));
    _runCommunitySearch(trimmed);
    _focusNode.unfocus();
  }

  void _selectRecent(String term) {
    _searchController.text = term;
    _saveRecentSearch(term);
    _fireSearch(term);
    _focusNode.unfocus();
  }

  void _clearQuery() {
    _searchController.clear();
    _searchBloc.add(const SearchCleared());
    setState(() {
      _communityResults = [];
      _isCommunitySearching = false;
      _communityError = null;
    });
    _focusNode.requestFocus();
  }

  // ─── Navigation ──────────────────────────────────────────────────────────

  void _openGroupDetail(Group group) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => GroupDetailPage(group: group)),
    );
  }

  void _navigateToProfile(String userId) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => UserProfileViewPage(userId: userId)),
    );
  }

  void _navigateToHashtag(String hashtag) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => HashtagPostsPage(hashtag: hashtag)),
    );
  }

  void _navigateToPost(String postId) {
    final id = postId.trim();
    if (id.isEmpty) return;
    final isVerified = context.read<UserProvider>().user.isVerified;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PostDetailPage(postId: id, isVerified: isVerified),
      ),
    );
  }

  // ─── Build ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return BlocProvider.value(
      value: _searchBloc,
      child: Scaffold(
        backgroundColor: AppColors.getBackground(context),
        body: SafeArea(
          child: Column(
            children: [
              _buildSearchBar(context),
              BlocBuilder<SearchBloc, SearchState>(
                builder: (context, state) {
                  if (!_hasQuery) return Expanded(child: _buildRecent(state));
                  final filterMinors = !_currentUserIsMinor;
                  final visiblePeople = filterMinors
                      ? state.peopleResults.where((u) => !u.isMinor).toList()
                      : state.peopleResults;
                  return Expanded(
                    child: Column(
                      children: [
                        _buildTabBar(context, state, visiblePeopleCount: visiblePeople.length),
                        Expanded(child: _buildResults(context, state, visiblePeople: visiblePeople)),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchBar(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      color: AppColors.getSurface(context),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.pop(context),
            color: AppColors.getTextPrimary(context),
          ),
          Expanded(
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _searchController,
              builder: (context, value, _) {
                return TextField(
                  controller: _searchController,
                  focusNode: _focusNode,
                  onChanged: _onQueryChanged,
                  onSubmitted: _onSubmitted,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Search communities, hashtags, people...',
                    hintStyle: TextStyle(color: AppColors.getTextHint(context)),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 10,
                    ),
                    suffixIcon: value.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close, size: 20),
                            onPressed: _clearQuery,
                          )
                        : null,
                  ),
                  style: TextStyle(
                    color: AppColors.getTextPrimary(context),
                    fontSize: 16,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBar(BuildContext context, SearchState state, {int? visiblePeopleCount}) {
    final peopleCount = visiblePeopleCount ?? state.peopleTotalCount;
    final tabs = [
      (
        tab: _CommunitySearchTab.all,
        label: 'All',
        count: _communityResults.length +
            state.hashtagsTotalCount +
            peopleCount +
            state.mentionsTotalCount,
      ),
      (
        tab: _CommunitySearchTab.communities,
        label: 'Communities',
        count: _communityResults.length,
      ),
      (
        tab: _CommunitySearchTab.hashtags,
        label: 'Hashtags',
        count: state.hashtagsTotalCount,
      ),
      (
        tab: _CommunitySearchTab.people,
        label: 'People',
        count: peopleCount,
      ),
      (
        tab: _CommunitySearchTab.mentions,
        label: 'Mentions',
        count: state.mentionResults
            .where((p) => p.group != null)
            .length,
      ),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      color: AppColors.getSurface(context),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: tabs.map((t) {
            final isSelected = _activeTab == t.tab;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                showCheckmark: false,
                selected: isSelected,
                label: Text(
                  t.count > 0 ? '${t.label} (${t.count})' : t.label,
                ),
                onSelected: (_) {
                  if (_activeTab == t.tab) return;
                  setState(() => _activeTab = t.tab);
                  _tabController.animateTo(t.tab.index);
                  _searchBloc.add(SearchTabChanged(
                    _toSearchTab(t.tab),
                  ));
                },
                labelStyle: TextStyle(
                  color: isSelected
                      ? Colors.black.withValues(alpha: 0.86)
                      : AppColors.getTextPrimary(context),
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
                selectedColor: AppColors.getPrimary(context),
                backgroundColor: AppColors.getCardSurface(context),
                side: BorderSide(
                  color: isSelected
                      ? AppColors.getPrimary(context)
                      : AppColors.getDivider(context),
                ),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
                shape: const StadiumBorder(),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  SearchTab _toSearchTab(_CommunitySearchTab tab) {
    switch (tab) {
      case _CommunitySearchTab.hashtags:
        return SearchTab.hashtags;
      case _CommunitySearchTab.people:
        return SearchTab.people;
      case _CommunitySearchTab.mentions:
        return SearchTab.mentions;
      default:
        return SearchTab.all;
    }
  }

  Widget _buildResults(BuildContext context, SearchState state, {List<SearchUserResult>? visiblePeople}) {
    final people = visiblePeople ?? state.peopleResults;

    return TabBarView(
      controller: _tabController,
      children: [
        _buildAllTab(context, state, visiblePeople: visiblePeople),
        _buildCommunitiesTab(context),
        HashtagResultsList(
          results: state.hashtagResults,
          status: state.hashtagsStatus,
          hasMore: state.hasMoreHashtags,
          query: state.query,
          scrollController: _hashtagScrollCtrl,
          onHashtagTap: (h) => _navigateToHashtag(h.normalizedTag),
          onRetry: () => _searchBloc.add(SearchQueryChanged(state.query)),
        ),
        PeopleResultsList(
          results: people,
          status: state.peopleStatus,
          hasMore: state.hasMorePeople,
          query: state.query,
          scrollController: _peopleScrollCtrl,
          onUserTap: (u) => _navigateToProfile(u.id),
          onRetry: () => _searchBloc.add(SearchQueryChanged(state.query)),
        ),
        PostResultsList(
          results: state.mentionResults.where((p) => p.group != null).toList(),
          status: state.mentionsStatus,
          hasMore: state.hasMoreMentions,
          query: state.query,
          resultLabel: 'mention',
          emptyTitle: 'No community mentions found',
          emptyMessage: 'No mentions in community posts for "${state.query}".',
          scrollController: _mentionsScrollCtrl,
          onPostTap: (post) => _navigateToPost(post.id),
          currentUserIsVerified: context.read<UserProvider>().user.isVerified,
          onRetry: () => _searchBloc.add(SearchQueryChanged(state.query)),
        ),
      ],
    );
  }

  Widget _buildAllTab(BuildContext context, SearchState state, {List<SearchUserResult>? visiblePeople}) {
    final isLoading = _isCommunitySearching ||
        (state.hashtagsStatus == SearchStatus.loading &&
            state.peopleStatus == SearchStatus.loading &&
            state.mentionsStatus == SearchStatus.loading);

    final people = visiblePeople ?? state.peopleResults;

    if (isLoading &&
        _communityResults.isEmpty &&
        state.hashtagResults.isEmpty &&
        people.isEmpty &&
        state.mentionResults.isEmpty) {
      return _buildSkeletonList();
    }

    final communityMentions =
        state.mentionResults.where((p) => p.group != null).toList();

    final hasAnything = _communityResults.isNotEmpty ||
        state.hashtagResults.isNotEmpty ||
        people.isNotEmpty ||
        communityMentions.isNotEmpty;

    if (!hasAnything &&
        !isLoading &&
        _communityError == null) {
      return _buildEmptyState(
        context,
        icon: Icons.search_off,
        title: 'No results',
        message: 'Nothing found for "${_searchController.text.trim()}".',
        actionLabel: 'Clear search',
        onPressed: _clearQuery,
      );
    }

    // Nothing keeps this tab alive while another one is shown, so the page
    // storage keeps its scroll offset, like the lists of the other tabs.
    return SingleChildScrollView(
      key: const PageStorageKey<String>('group-search-all-tab'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Communities section
          if (_communityResults.isNotEmpty) ...[
            _buildSectionHeader(
              context,
              title: 'Communities (${_communityResults.length})',
              onSeeAll: _communityResults.length > 3
                  ? () {
                      setState(() => _activeTab = _CommunitySearchTab.communities);
                      _tabController.animateTo(_CommunitySearchTab.communities.index);
                    }
                  : null,
            ),
            ..._communityResults.take(3).map(
                  (g) => Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    child: _buildCommunityTile(context, g),
                  ),
                ),
            Divider(color: AppColors.getDivider(context), height: 1),
          ],
          // Hashtags section
          HashtagResultsSection(
            results: state.hashtagResults,
            totalCount: state.hashtagsTotalCount,
            onSeeAll: () {
              setState(() => _activeTab = _CommunitySearchTab.hashtags);
              _tabController.animateTo(_CommunitySearchTab.hashtags.index);
            },
            onHashtagTap: (h) => _navigateToHashtag(h.normalizedTag),
          ),
          // People section
          PeopleResultsSection(
            results: people,
            totalCount: people.length,
            onSeeAll: () {
              setState(() => _activeTab = _CommunitySearchTab.people);
              _tabController.animateTo(_CommunitySearchTab.people.index);
            },
            onUserTap: (u) => _navigateToProfile(u.id),
          ),
          // Mentions (community posts only)
          PostResultsSection(
            results: communityMentions,
            totalCount: communityMentions.length,
            title: 'Mentions in communities',
            onSeeAll: () {
              setState(() => _activeTab = _CommunitySearchTab.mentions);
              _tabController.animateTo(_CommunitySearchTab.mentions.index);
            },
            onPostTap: (post) => _navigateToPost(post.id),
            currentUserIsVerified:
                context.read<UserProvider>().user.isVerified,
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(
    BuildContext context, {
    required String title,
    VoidCallback? onSeeAll,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppColors.getTextPrimary(context),
            ),
          ),
          if (onSeeAll != null)
            GestureDetector(
              onTap: onSeeAll,
              child: Text(
                'See all',
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.getPrimary(context),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCommunitiesTab(BuildContext context) {
    if (_isCommunitySearching) return _buildSkeletonList();

    if (_communityError != null) {
      return _buildEmptyState(
        context,
        icon: Icons.wifi_off_rounded,
        title: 'Search failed',
        message: _communityError!,
        actionLabel: 'Retry',
        onPressed: () => _runCommunitySearch(_searchController.text.trim()),
      );
    }

    if (_communityResults.isEmpty) {
      return _buildEmptyState(
        context,
        icon: Icons.travel_explore_outlined,
        title: 'No communities found',
        message:
            'No public communities matched "${_searchController.text.trim()}".',
        actionLabel: 'Clear search',
        onPressed: _clearQuery,
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: _communityResults.length,
      itemBuilder: (context, index) =>
          _buildGroupCard(context, _communityResults[index]),
    );
  }

  Widget _buildRecent(SearchState state) {
    if (_recentSearches.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.travel_explore_outlined,
              size: 52,
              color: AppColors.getTextSecondary(context),
            ),
            const SizedBox(height: 14),
            Text(
              'Search communities',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: AppColors.getTextPrimary(context),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Find communities, hashtags, and people.',
              style: TextStyle(color: AppColors.getTextSecondary(context)),
            ),
          ],
        ),
      );
    }

    return RecentSearchesList(
      searches: _recentSearches,
      onSearchSelected: (term) {
        _searchController.text = term;
        _selectRecent(term);
      },
      onSearchRemoved: _removeRecentSearch,
      onClearAll: _clearRecentSearches,
    );
  }

  // ─── Cards ───────────────────────────────────────────────────────────────

  /// Compact tile used in the "All" tab communities section
  Widget _buildCommunityTile(BuildContext context, Group group) {
    final hasCover = group.coverPhotoUrl.trim().isNotEmpty;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        _saveRecentSearch(_searchController.text.trim());
        _openGroupDetail(group);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.getCardSurface(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: AppColors.getDivider(context).withValues(alpha: 0.8),
          ),
        ),
        child: Row(
          children: [
            if (hasCover)
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: AppImage(
                    containerName: 'user',
                    fileId: group.coverPhotoUrl,
                    fit: BoxFit.cover,
                    borderRadius: 10,
                  ),
                ),
              )
            else
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.getPrimary(context).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  group.isInviteOnly
                      ? Icons.visibility_off_outlined
                      : group.isPublic
                          ? Icons.public
                          : Icons.lock_outline,
                  color: AppColors.getPrimary(context),
                ),
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    group.name,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.getTextPrimary(context),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${group.memberCount} members · ${group.isInviteOnly ? 'Invite-Only' : group.isPublic ? 'Public' : 'Private'}',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.getTextSecondary(context),
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: AppColors.getTextSecondary(context),
            ),
          ],
        ),
      ),
    );
  }

  /// Full card used in the Communities tab
  Widget _buildGroupCard(BuildContext context, Group group) {
    final hasCover = group.coverPhotoUrl.trim().isNotEmpty;
    final surfaceColor = AppColors.getCardSurface(context);
    final borderColor = AppColors.getDivider(context).withValues(alpha: 0.8);

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      color: surfaceColor,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: borderColor),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () {
          _saveRecentSearch(_searchController.text.trim());
          _openGroupDetail(group);
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (hasCover)
              Stack(
                children: [
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: AppImage(
                      containerName: 'user',
                      fileId: group.coverPhotoUrl,
                      fit: BoxFit.cover,
                      borderRadius: 0,
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Color(0xCC000000)],
                        ),
                      ),
                      padding: const EdgeInsets.fromLTRB(14, 28, 14, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            group.name,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            group.isInviteOnly
                                ? 'Invite-Only community'
                                : group.isPublic
                                    ? 'Public community'
                                    : 'Private community',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.white.withValues(alpha: 0.75),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            Padding(
              padding: EdgeInsets.only(
                top: hasCover ? 12 : 16,
                left: 16,
                right: 16,
                bottom: 16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!hasCover)
                    Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: AppColors.getPrimary(
                              context,
                            ).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Icon(
                            group.isInviteOnly
                                ? Icons.visibility_off_outlined
                                : group.isPublic
                                    ? Icons.public
                                    : Icons.lock_outline,
                            color: AppColors.getPrimary(context),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                group.name,
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.getTextPrimary(context),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                group.isInviteOnly
                                    ? 'Invite-Only community'
                                    : group.isPublic
                                        ? 'Public community'
                                        : 'Private community',
                                style: TextStyle(
                                  color: AppColors.getTextSecondary(context),
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: AppColors.getTextSecondary(context),
                        ),
                      ],
                    ),
                  if (!hasCover && group.description.trim().isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      group.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        height: 1.4,
                        color: AppColors.getTextSecondary(context),
                      ),
                    ),
                  ],
                  if (!hasCover) const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(
                        Icons.group_outlined,
                        size: 14,
                        color: AppColors.getTextSecondary(context),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${group.memberCount} members',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.getTextSecondary(context),
                        ),
                      ),
                    ],
                  ),
                  if (group.tags.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: group.tags
                          .map(
                            (tag) => GestureDetector(
                              onTap: () {
                                final q = '#$tag';
                                _searchController.text = q;
                                _saveRecentSearch(q);
                                _fireSearch(q);
                                _focusNode.unfocus();
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.getPrimary(
                                    context,
                                  ).withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: AppColors.getPrimary(
                                      context,
                                    ).withValues(alpha: 0.3),
                                  ),
                                ),
                                child: Text(
                                  '#$tag',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.getPrimary(context),
                                  ),
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── Helpers ─────────────────────────────────────────────────────────────

  Widget _buildEmptyState(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String message,
    required String actionLabel,
    required VoidCallback onPressed,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 52, color: AppColors.getTextSecondary(context)),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppColors.getTextPrimary(context),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                height: 1.45,
                color: AppColors.getTextSecondary(context),
              ),
            ),
            const SizedBox(height: 20),
            TextButton(
              onPressed: onPressed,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.getPrimary(context),
              ),
              child: Text(actionLabel),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSkeletonList() {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      itemCount: 4,
      itemBuilder: (_, __) {
        final shade =
            AppColors.getDivider(context).withValues(alpha: 0.18);
        return Container(
          height: 100,
          margin: const EdgeInsets.only(bottom: 14),
          decoration: BoxDecoration(
            color: shade,
            borderRadius: BorderRadius.circular(20),
          ),
        );
      },
    );
  }
}
