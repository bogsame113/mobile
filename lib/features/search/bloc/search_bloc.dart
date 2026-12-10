import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/search/bloc/search_event.dart';
import 'package:veryfyd/features/search/bloc/search_state.dart';
import 'package:veryfyd/features/search/models/search_hashtag_result.dart';
import 'package:veryfyd/features/search/models/search_user_result.dart';
import 'package:veryfyd/features/search/repositories/search_repository.dart';
import 'package:veryfyd/features/search/services/recent_searches_service.dart';

class SearchBloc extends Bloc<SearchEvent, SearchState> {
  final SearchRepository _searchRepository;
  final RecentSearchesService _recentSearchesService;
  Timer? _debounceTimer;
  static const int _pageSize = 20;

  SearchBloc({
    required SearchRepository searchRepository,
    required RecentSearchesService recentSearchesService,
  }) : _searchRepository = searchRepository,
       _recentSearchesService = recentSearchesService,
       super(const SearchState()) {
    on<SearchQueryChanged>(_onQueryChanged);
    on<SearchSubmitted>(_onSubmitted);
    on<SearchCleared>(_onCleared);
    on<SearchTabChanged>(_onTabChanged);
    on<LoadMoreHashtags>(_onLoadMoreHashtags);
    on<LoadMorePeople>(_onLoadMorePeople);
    on<LoadMoreMentions>(_onLoadMoreMentions);
    on<LoadMorePosts>(_onLoadMorePosts);
    on<RecentSearchSelected>(_onRecentSelected);
    on<RecentSearchRemoved>(_onRecentRemoved);
    on<RecentSearchesCleared>(_onRecentCleared);
    on<LoadRecentSearches>(_onLoadRecent);
    on<_ExecuteSearch>(_onExecuteSearch);
  }

  void _onQueryChanged(SearchQueryChanged event, Emitter<SearchState> emit) {
    _debounceTimer?.cancel();
    final query = event.query.trim();

    if (query.length < 2) {
      emit(
        state.copyWith(
          query: event.query,
          hashtagsStatus: SearchStatus.initial,
          peopleStatus: SearchStatus.initial,
          mentionsStatus: SearchStatus.initial,
          postsStatus: SearchStatus.initial,
          hashtagResults: const [],
          peopleResults: const [],
          mentionResults: const [],
          postResults: const [],
          hashtagsPage: 1,
          peoplePage: 1,
          mentionsPage: 1,
          postsPage: 1,
          hasMoreHashtags: false,
          hasMorePeople: false,
          hasMoreMentions: false,
          hasMorePosts: false,
          hashtagsError: null,
          peopleError: null,
          mentionsError: null,
          postsError: null,
        ),
      );
      return;
    }

    emit(state.copyWith(query: event.query));
    _debounceTimer = Timer(
      const Duration(milliseconds: 400),
      () => add(_ExecuteSearch(query)),
    );
  }

  Future<void> _onExecuteSearch(
    _ExecuteSearch event,
    Emitter<SearchState> emit,
  ) async {
    if (event.query != state.query.trim()) return;

    emit(
      state.copyWith(
        hashtagsStatus: SearchStatus.loading,
        peopleStatus: SearchStatus.loading,
        mentionsStatus: SearchStatus.loading,
        postsStatus: SearchStatus.loading,
        hashtagsPage: 1,
        peoplePage: 1,
        mentionsPage: 1,
        postsPage: 1,
      ),
    );

    try {
      final r = await _searchRepository.search(query: event.query);

      if (event.query != state.query.trim()) return;

      emit(
        state.copyWith(
          hashtagsStatus: SearchStatus.loaded,
          peopleStatus: SearchStatus.loaded,
          mentionsStatus: SearchStatus.loaded,
          postsStatus: SearchStatus.loaded,
          hashtagResults: _mergeHashtags(const [], r.hashtags),
          peopleResults: _mergePeople(const [], r.people),
          mentionResults: _mergePosts(const [], r.mentions),
          postResults: _mergePosts(const [], r.posts),
          hasMoreHashtags: r.hasMoreHashtags,
          hasMorePeople: r.hasMorePeople,
          hasMoreMentions: r.hasMoreMentions,
          hasMorePosts: r.hasMorePosts,
          hashtagsTotalCount: r.hashtagsTotalCount,
          peopleTotalCount: r.peopleTotalCount,
          mentionsTotalCount: r.mentionsTotalCount,
          postsTotalCount: r.postsTotalCount,
          hashtagsPage: 1,
          peoplePage: 1,
          mentionsPage: 1,
          postsPage: 1,
          hashtagsError: null,
          peopleError: null,
          mentionsError: null,
          postsError: null,
        ),
      );
    } catch (e) {
      if (event.query != state.query.trim()) return;

      emit(
        state.copyWith(
          hashtagsStatus: SearchStatus.error,
          peopleStatus: SearchStatus.error,
          mentionsStatus: SearchStatus.error,
          postsStatus: SearchStatus.error,
          hashtagsError: e.toString(),
          peopleError: e.toString(),
          mentionsError: e.toString(),
          postsError: e.toString(),
        ),
      );
    }
  }

  Future<void> _onSubmitted(
    SearchSubmitted event,
    Emitter<SearchState> emit,
  ) async {
    final query = event.query.trim();
    if (query.isNotEmpty) {
      await _recentSearchesService.addSearch(query);
      final recent = await _recentSearchesService.getRecentSearches();
      emit(state.copyWith(recentSearches: recent));
      if (query.length >= 2) {
        add(_ExecuteSearch(query));
      }
    }
  }

  void _onCleared(SearchCleared event, Emitter<SearchState> emit) {
    _debounceTimer?.cancel();
    emit(SearchState(recentSearches: state.recentSearches));
  }

  void _onTabChanged(SearchTabChanged event, Emitter<SearchState> emit) {
    emit(state.copyWith(activeTab: event.tab));
  }

  Future<void> _onLoadMoreHashtags(
    LoadMoreHashtags event,
    Emitter<SearchState> emit,
  ) async {
    if (!state.hasMoreHashtags ||
        state.hashtagsStatus == SearchStatus.loading) {
      return;
    }
    final nextPage = state.hashtagsPage + 1;
    emit(state.copyWith(hashtagsStatus: SearchStatus.loading));

    try {
      final r = await _searchRepository.searchHashtags(
        searchTerm: state.query.trim(),
        pageNumber: nextPage,
        pageSize: _pageSize,
      );
      emit(
        state.copyWith(
          hashtagsStatus: SearchStatus.loaded,
          hashtagResults: _mergeHashtags(state.hashtagResults, r.items),
          hashtagsPage: nextPage,
          hasMoreHashtags: r.hasNextPage,
          hashtagsError: null,
        ),
      );
    } catch (e) {
      emit(
        state.copyWith(
          hashtagsStatus: SearchStatus.error,
          hashtagsError: e.toString(),
        ),
      );
    }
  }

  Future<void> _onLoadMorePeople(
    LoadMorePeople event,
    Emitter<SearchState> emit,
  ) async {
    if (!state.hasMorePeople || state.peopleStatus == SearchStatus.loading) {
      return;
    }
    final nextPage = state.peoplePage + 1;
    emit(state.copyWith(peopleStatus: SearchStatus.loading));

    try {
      final r = await _searchRepository.searchPeople(
        searchTerm: state.query.trim(),
        pageNumber: nextPage,
        pageSize: _pageSize,
      );
      emit(
        state.copyWith(
          peopleStatus: SearchStatus.loaded,
          peopleResults: _mergePeople(state.peopleResults, r.items),
          peoplePage: nextPage,
          hasMorePeople: r.hasNextPage,
          peopleError: null,
        ),
      );
    } catch (e) {
      emit(
        state.copyWith(
          peopleStatus: SearchStatus.error,
          peopleError: e.toString(),
        ),
      );
    }
  }

  Future<void> _onLoadMoreMentions(
    LoadMoreMentions event,
    Emitter<SearchState> emit,
  ) async {
    if (!state.hasMoreMentions ||
        state.mentionsStatus == SearchStatus.loading) {
      return;
    }
    final nextPage = state.mentionsPage + 1;
    emit(state.copyWith(mentionsStatus: SearchStatus.loading));

    try {
      final r = await _searchRepository.searchMentions(
        searchTerm: state.query.trim(),
        pageNumber: nextPage,
        pageSize: _pageSize,
      );
      emit(
        state.copyWith(
          mentionsStatus: SearchStatus.loaded,
          mentionResults: _mergePosts(state.mentionResults, r.items),
          mentionsPage: nextPage,
          hasMoreMentions: r.hasNextPage,
          mentionsError: null,
        ),
      );
    } catch (e) {
      emit(
        state.copyWith(
          mentionsStatus: SearchStatus.error,
          mentionsError: e.toString(),
        ),
      );
    }
  }

  Future<void> _onLoadMorePosts(
    LoadMorePosts event,
    Emitter<SearchState> emit,
  ) async {
    if (!state.hasMorePosts || state.postsStatus == SearchStatus.loading) {
      return;
    }
    final nextPage = state.postsPage + 1;
    emit(state.copyWith(postsStatus: SearchStatus.loading));

    try {
      final r = await _searchRepository.searchPosts(
        searchTerm: state.query.trim(),
        pageNumber: nextPage,
        pageSize: _pageSize,
      );
      emit(
        state.copyWith(
          postsStatus: SearchStatus.loaded,
          postResults: _mergePosts(state.postResults, r.items),
          postsPage: nextPage,
          hasMorePosts: r.hasNextPage,
          postsError: null,
        ),
      );
    } catch (e) {
      emit(
        state.copyWith(
          postsStatus: SearchStatus.error,
          postsError: e.toString(),
        ),
      );
    }
  }

  Future<void> _onRecentSelected(
    RecentSearchSelected event,
    Emitter<SearchState> emit,
  ) async {
    await _recentSearchesService.addSearch(event.term);
    final recent = await _recentSearchesService.getRecentSearches();
    emit(state.copyWith(query: event.term, recentSearches: recent));
    add(_ExecuteSearch(event.term));
  }

  Future<void> _onRecentRemoved(
    RecentSearchRemoved event,
    Emitter<SearchState> emit,
  ) async {
    await _recentSearchesService.removeSearch(event.term);
    final recent = await _recentSearchesService.getRecentSearches();
    emit(state.copyWith(recentSearches: recent));
  }

  Future<void> _onRecentCleared(
    RecentSearchesCleared event,
    Emitter<SearchState> emit,
  ) async {
    await _recentSearchesService.clearAll();
    emit(state.copyWith(recentSearches: const []));
  }

  Future<void> _onLoadRecent(
    LoadRecentSearches event,
    Emitter<SearchState> emit,
  ) async {
    final recent = await _recentSearchesService.getRecentSearches();
    emit(state.copyWith(recentSearches: recent));
  }

  @override
  Future<void> close() {
    _debounceTimer?.cancel();
    return super.close();
  }

  List<SearchHashtagResult> _mergeHashtags(
    List<SearchHashtagResult> current,
    List<SearchHashtagResult> incoming,
  ) {
    final hashtagsByTag = <String, SearchHashtagResult>{};

    for (final hashtag in [...current, ...incoming]) {
      final key = hashtag.normalizedTag.trim().toLowerCase();
      if (key.isEmpty || hashtagsByTag.containsKey(key)) {
        continue;
      }
      hashtagsByTag[key] = hashtag;
    }

    return hashtagsByTag.values.toList();
  }

  List<SearchUserResult> _mergePeople(
    List<SearchUserResult> current,
    List<SearchUserResult> incoming,
  ) {
    final usersById = <String, SearchUserResult>{};

    for (final user in [...current, ...incoming]) {
      final key = user.id.trim();
      if (key.isEmpty || usersById.containsKey(key)) {
        continue;
      }
      usersById[key] = user;
    }

    return usersById.values.toList();
  }

  List<Post> _mergePosts(List<Post> current, List<Post> incoming) {
    final postsById = <String, Post>{};

    for (final post in [...current, ...incoming]) {
      final key = post.id.trim();
      if (key.isEmpty || postsById.containsKey(key)) {
        continue;
      }
      postsById[key] = post;
    }

    final merged =
        postsById.values.toList()
          ..sort((a, b) => b.publishedAt.compareTo(a.publishedAt));
    return merged;
  }
}

/// Private event for debounced search execution.
/// Not accessible outside this file — UI uses
/// SearchQueryChanged for retry (re-triggers debounce).
class _ExecuteSearch extends SearchEvent {
  final String query;
  const _ExecuteSearch(this.query);

  @override
  List<Object?> get props => [query];
}
