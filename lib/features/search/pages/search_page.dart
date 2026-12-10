import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';

import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/post/pages/hashtag_posts_page.dart';
import 'package:veryfyd/features/post/pages/post_detail.dart';
import 'package:veryfyd/features/profile/pages/user_profile_view.dart';
import 'package:veryfyd/features/search/bloc/search_bloc.dart';
import 'package:veryfyd/features/search/bloc/search_event.dart';
import 'package:veryfyd/features/search/bloc/search_state.dart';
import 'package:veryfyd/features/search/repositories/search_repository.dart';
import 'package:veryfyd/features/search/services/recent_searches_service.dart';
import 'package:veryfyd/features/search/widgets/hashtag_results_list.dart';
import 'package:veryfyd/features/search/widgets/hashtag_results_section.dart';
import 'package:veryfyd/features/search/widgets/people_results_list.dart';
import 'package:veryfyd/features/search/widgets/people_results_section.dart';
import 'package:veryfyd/features/search/widgets/post_results_list.dart';
import 'package:veryfyd/features/search/widgets/post_results_section.dart';
import 'package:veryfyd/features/search/widgets/recent_searches_list.dart';
import 'package:veryfyd/shared/widgets/empty_state_widget.dart';
import 'package:veryfyd/shared/widgets/skeleton/skeleton_post_card.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage>
    with SingleTickerProviderStateMixin {
  final _searchController = TextEditingController();
  final _focusNode = FocusNode();
  late final TabController _tabController;
  final _hashtagScrollCtrl = ScrollController();
  final _peopleScrollCtrl = ScrollController();
  final _mentionsScrollCtrl = ScrollController();
  final _postsScrollCtrl = ScrollController();
  late final SearchBloc _searchBloc;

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
      length: SearchTab.values.length,
      vsync: this,
    );
    _tabController.addListener(_onTabChanged);
    _hashtagScrollCtrl.addListener(_onHashtagScroll);
    _peopleScrollCtrl.addListener(_onPeopleScroll);
    _mentionsScrollCtrl.addListener(_onMentionsScroll);
    _postsScrollCtrl.addListener(_onPostsScroll);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusNode.requestFocus();
    });
  }

  void _onTabChanged() {
    if (!_tabController.indexIsChanging) {
      final tab = SearchTab.values[_tabController.index];
      _searchBloc.add(SearchTabChanged(tab));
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

  void _onPostsScroll() {
    final pos = _postsScrollCtrl.position;
    if (pos.pixels > pos.maxScrollExtent * 0.8) {
      _searchBloc.add(const LoadMorePosts());
    }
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
    final normalizedPostId = postId.trim();
    if (normalizedPostId.isEmpty) {
      return;
    }

    final isVerified = context.read<UserProvider>().user.isVerified;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (_) => PostDetailPage(
              postId: normalizedPostId,
              isVerified: isVerified,
            ),
      ),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    _focusNode.dispose();
    _tabController.dispose();
    _hashtagScrollCtrl.dispose();
    _peopleScrollCtrl.dispose();
    _mentionsScrollCtrl.dispose();
    _postsScrollCtrl.dispose();
    _searchBloc.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentUserIsVerified = context.read<UserProvider>().user.isVerified;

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
                  final hasQuery = state.query.trim().length >= 2;
                  return Expanded(
                    child: Column(
                      children: [
                        if (hasQuery) _buildTabBar(context, state),
                        Expanded(
                          child:
                              hasQuery
                                  ? _buildResults(
                                    state,
                                    currentUserIsVerified:
                                        currentUserIsVerified,
                                  )
                                  : _buildRecent(state),
                        ),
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
                  onChanged: (v) {
                    _searchBloc.add(SearchQueryChanged(v));
                  },
                  onSubmitted: (v) {
                    _searchBloc.add(SearchSubmitted(v));
                  },
                  decoration: InputDecoration(
                    hintText: 'Search hashtags, people, posts, mentions...',
                    hintStyle: TextStyle(color: AppColors.getTextHint(context)),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 10,
                    ),
                    suffixIcon:
                        value.text.isNotEmpty
                            ? IconButton(
                              icon: const Icon(Icons.close, size: 20),
                              onPressed: () {
                                _searchController.clear();
                                if (_tabController.index != 0) {
                                  _tabController.animateTo(0);
                                }
                                _searchBloc.add(const SearchCleared());
                              },
                            )
                            : null,
                  ),
                  style: TextStyle(
                    color: AppColors.getTextPrimary(context),
                    fontSize: 16,
                  ),
                  textInputAction: TextInputAction.search,
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBar(BuildContext context, SearchState state) {
    final tabs = [
      _SearchTabChipData(
        tab: SearchTab.all,
        label: 'All',
        count:
            state.hashtagsTotalCount +
            state.peopleTotalCount +
            state.mentionsTotalCount +
            state.postsTotalCount,
      ),
      _SearchTabChipData(
        tab: SearchTab.hashtags,
        label: 'Hashtags',
        count: state.hashtagsTotalCount,
      ),
      _SearchTabChipData(
        tab: SearchTab.people,
        label: 'People',
        count: state.peopleTotalCount,
      ),
      _SearchTabChipData(
        tab: SearchTab.mentions,
        label: 'Mentions',
        count: state.mentionsTotalCount,
      ),
      _SearchTabChipData(
        tab: SearchTab.posts,
        label: 'Posts',
        count: state.postsTotalCount,
      ),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      color: AppColors.getSurface(context),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children:
              tabs
                  .map(
                    (tab) => Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        showCheckmark: false,
                        selected: state.activeTab == tab.tab,
                        label: Text(
                          tab.count > 0
                              ? '${tab.label} (${tab.count})'
                              : tab.label,
                        ),
                        onSelected: (_) {
                          if (state.activeTab == tab.tab) return;
                          _tabController.animateTo(tab.tab.index);
                          _searchBloc.add(SearchTabChanged(tab.tab));
                        },
                        labelStyle: TextStyle(
                          color:
                              state.activeTab == tab.tab
                                  ? Colors.black.withValues(alpha: 0.86)
                                  : AppColors.getTextPrimary(context),
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                        selectedColor: AppColors.getPrimary(context),
                        backgroundColor: AppColors.getCardSurface(context),
                        side: BorderSide(
                          color:
                              state.activeTab == tab.tab
                                  ? AppColors.getPrimary(context)
                                  : AppColors.getDivider(context),
                        ),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                        shape: const StadiumBorder(),
                      ),
                    ),
                  )
                  .toList(),
        ),
      ),
    );
  }

  Widget _buildRecent(SearchState state) {
    return RecentSearchesList(
      searches: state.recentSearches,
      onSearchSelected: (term) {
        _searchController.text = term;
        if (_tabController.index != 0) {
          _tabController.animateTo(0);
        }
        _searchBloc.add(RecentSearchSelected(term));
      },
      onSearchRemoved: (term) {
        _searchBloc.add(RecentSearchRemoved(term));
      },
      onClearAll: () {
        _searchBloc.add(const RecentSearchesCleared());
      },
    );
  }

  Widget _buildResults(
    SearchState state, {
    required bool currentUserIsVerified,
  }) {
    return TabBarView(
      controller: _tabController,
      children: [
        _buildAllTab(state, currentUserIsVerified: currentUserIsVerified),
        HashtagResultsList(
          results: state.hashtagResults,
          status: state.hashtagsStatus,
          hasMore: state.hasMoreHashtags,
          query: state.query,
          scrollController: _hashtagScrollCtrl,
          onHashtagTap: (hashtag) => _navigateToHashtag(hashtag.normalizedTag),
          onRetry: () => _searchBloc.add(SearchQueryChanged(state.query)),
        ),
        PeopleResultsList(
          results: state.peopleResults,
          status: state.peopleStatus,
          hasMore: state.hasMorePeople,
          query: state.query,
          scrollController: _peopleScrollCtrl,
          onUserTap: (user) => _navigateToProfile(user.id),
          onRetry: () => _searchBloc.add(SearchQueryChanged(state.query)),
        ),
        PostResultsList(
          results: state.mentionResults,
          status: state.mentionsStatus,
          hasMore: state.hasMoreMentions,
          query: state.query,
          resultLabel: 'mention',
          emptyTitle: 'No mentions found',
          emptyMessage: 'No mentions found for \'${state.query}\'.',
          scrollController: _mentionsScrollCtrl,
          onPostTap: (post) => _navigateToPost(post.id),
          currentUserIsVerified: currentUserIsVerified,
          onRetry: () => _searchBloc.add(SearchQueryChanged(state.query)),
        ),
        PostResultsList(
          results: state.postResults,
          status: state.postsStatus,
          hasMore: state.hasMorePosts,
          query: state.query,
          scrollController: _postsScrollCtrl,
          onPostTap: (post) => _navigateToPost(post.id),
          currentUserIsVerified: currentUserIsVerified,
          onRetry: () => _searchBloc.add(SearchQueryChanged(state.query)),
        ),
      ],
    );
  }

  Widget _buildAllTab(
    SearchState state, {
    required bool currentUserIsVerified,
  }) {
    final bothLoading =
        state.hashtagsStatus == SearchStatus.loading &&
        state.peopleStatus == SearchStatus.loading &&
        state.mentionsStatus == SearchStatus.loading &&
        state.postsStatus == SearchStatus.loading &&
        state.hashtagResults.isEmpty &&
        state.peopleResults.isEmpty &&
        state.mentionResults.isEmpty &&
        state.postResults.isEmpty;

    if (bothLoading) {
      return ListView(
        children: const [
          SizedBox(height: 16),
          SkeletonPostCard(),
          SkeletonPostCard(),
          SkeletonPostCard(),
        ],
      );
    }

    final noResults =
        state.hashtagResults.isEmpty &&
        state.peopleResults.isEmpty &&
        state.mentionResults.isEmpty &&
        state.postResults.isEmpty &&
        state.hashtagsStatus != SearchStatus.loading &&
        state.peopleStatus != SearchStatus.loading &&
        state.mentionsStatus != SearchStatus.loading &&
        state.postsStatus != SearchStatus.loading;

    if (noResults) {
      return EmptyStateWidget(
        icon: Icons.search_off,
        title: 'No results',
        message: 'No results for \'${state.query}\'.',
      );
    }

    // Nothing keeps this tab alive while another one is shown, so the page
    // storage keeps its scroll offset, like the lists of the other tabs.
    return SingleChildScrollView(
      key: const PageStorageKey<String>('search-all-tab'),
      child: Column(
        children: [
          HashtagResultsSection(
            results: state.hashtagResults,
            totalCount: state.hashtagsTotalCount,
            onSeeAll: () => _tabController.animateTo(1),
            onHashtagTap:
                (hashtag) => _navigateToHashtag(hashtag.normalizedTag),
          ),
          PeopleResultsSection(
            results: state.peopleResults,
            totalCount: state.peopleTotalCount,
            onSeeAll: () => _tabController.animateTo(2),
            onUserTap: (user) => _navigateToProfile(user.id),
          ),
          PostResultsSection(
            results: state.mentionResults,
            totalCount: state.mentionsTotalCount,
            title: 'Mentions',
            onSeeAll: () => _tabController.animateTo(3),
            onPostTap: (post) => _navigateToPost(post.id),
            currentUserIsVerified: currentUserIsVerified,
          ),
          PostResultsSection(
            results: state.postResults,
            totalCount: state.postsTotalCount,
            onSeeAll: () => _tabController.animateTo(4),
            onPostTap: (post) => _navigateToPost(post.id),
            currentUserIsVerified: currentUserIsVerified,
          ),
        ],
      ),
    );
  }
}

class _SearchTabChipData {
  final SearchTab tab;
  final String label;
  final int count;

  const _SearchTabChipData({
    required this.tab,
    required this.label,
    required this.count,
  });
}
