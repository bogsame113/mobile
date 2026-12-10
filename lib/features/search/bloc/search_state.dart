import 'package:equatable/equatable.dart';

import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/search/bloc/search_event.dart';
import 'package:veryfyd/features/search/models/search_hashtag_result.dart';
import 'package:veryfyd/features/search/models/search_user_result.dart';

enum SearchStatus { initial, loading, loaded, error }

class SearchState extends Equatable {
  final String query;
  final SearchTab activeTab;
  final SearchStatus hashtagsStatus;
  final SearchStatus peopleStatus;
  final SearchStatus mentionsStatus;
  final SearchStatus postsStatus;
  final List<SearchHashtagResult> hashtagResults;
  final List<SearchUserResult> peopleResults;
  final List<Post> mentionResults;
  final List<Post> postResults;
  final int hashtagsPage;
  final int peoplePage;
  final int mentionsPage;
  final int postsPage;
  final bool hasMoreHashtags;
  final bool hasMorePeople;
  final bool hasMoreMentions;
  final bool hasMorePosts;
  final List<String> recentSearches;
  final int hashtagsTotalCount;
  final int peopleTotalCount;
  final int mentionsTotalCount;
  final int postsTotalCount;
  final String? hashtagsError;
  final String? peopleError;
  final String? mentionsError;
  final String? postsError;

  const SearchState({
    this.query = '',
    this.activeTab = SearchTab.all,
    this.hashtagsStatus = SearchStatus.initial,
    this.peopleStatus = SearchStatus.initial,
    this.mentionsStatus = SearchStatus.initial,
    this.postsStatus = SearchStatus.initial,
    this.hashtagResults = const [],
    this.peopleResults = const [],
    this.mentionResults = const [],
    this.postResults = const [],
    this.hashtagsPage = 1,
    this.peoplePage = 1,
    this.mentionsPage = 1,
    this.postsPage = 1,
    this.hasMoreHashtags = false,
    this.hasMorePeople = false,
    this.hasMoreMentions = false,
    this.hasMorePosts = false,
    this.recentSearches = const [],
    this.hashtagsTotalCount = 0,
    this.peopleTotalCount = 0,
    this.mentionsTotalCount = 0,
    this.postsTotalCount = 0,
    this.hashtagsError,
    this.peopleError,
    this.mentionsError,
    this.postsError,
  });

  SearchState copyWith({
    String? query,
    SearchTab? activeTab,
    SearchStatus? hashtagsStatus,
    SearchStatus? peopleStatus,
    SearchStatus? mentionsStatus,
    SearchStatus? postsStatus,
    List<SearchHashtagResult>? hashtagResults,
    List<SearchUserResult>? peopleResults,
    List<Post>? mentionResults,
    List<Post>? postResults,
    int? hashtagsPage,
    int? peoplePage,
    int? mentionsPage,
    int? postsPage,
    bool? hasMoreHashtags,
    bool? hasMorePeople,
    bool? hasMoreMentions,
    bool? hasMorePosts,
    List<String>? recentSearches,
    int? hashtagsTotalCount,
    int? peopleTotalCount,
    int? mentionsTotalCount,
    int? postsTotalCount,
    Object? hashtagsError = _sentinel,
    Object? peopleError = _sentinel,
    Object? mentionsError = _sentinel,
    Object? postsError = _sentinel,
  }) {
    return SearchState(
      query: query ?? this.query,
      activeTab: activeTab ?? this.activeTab,
      hashtagsStatus: hashtagsStatus ?? this.hashtagsStatus,
      peopleStatus: peopleStatus ?? this.peopleStatus,
      mentionsStatus: mentionsStatus ?? this.mentionsStatus,
      postsStatus: postsStatus ?? this.postsStatus,
      hashtagResults: hashtagResults ?? this.hashtagResults,
      peopleResults: peopleResults ?? this.peopleResults,
      mentionResults: mentionResults ?? this.mentionResults,
      postResults: postResults ?? this.postResults,
      hashtagsPage: hashtagsPage ?? this.hashtagsPage,
      peoplePage: peoplePage ?? this.peoplePage,
      mentionsPage: mentionsPage ?? this.mentionsPage,
      postsPage: postsPage ?? this.postsPage,
      hasMoreHashtags: hasMoreHashtags ?? this.hasMoreHashtags,
      hasMorePeople: hasMorePeople ?? this.hasMorePeople,
      hasMoreMentions: hasMoreMentions ?? this.hasMoreMentions,
      hasMorePosts: hasMorePosts ?? this.hasMorePosts,
      recentSearches: recentSearches ?? this.recentSearches,
      hashtagsTotalCount: hashtagsTotalCount ?? this.hashtagsTotalCount,
      peopleTotalCount: peopleTotalCount ?? this.peopleTotalCount,
      mentionsTotalCount: mentionsTotalCount ?? this.mentionsTotalCount,
      postsTotalCount: postsTotalCount ?? this.postsTotalCount,
      hashtagsError:
          hashtagsError == _sentinel
              ? this.hashtagsError
              : hashtagsError as String?,
      peopleError:
          peopleError == _sentinel ? this.peopleError : peopleError as String?,
      mentionsError:
          mentionsError == _sentinel
              ? this.mentionsError
              : mentionsError as String?,
      postsError:
          postsError == _sentinel ? this.postsError : postsError as String?,
    );
  }

  static const Object _sentinel = Object();

  @override
  List<Object?> get props => [
    query,
    activeTab,
    hashtagsStatus,
    peopleStatus,
    mentionsStatus,
    postsStatus,
    hashtagResults,
    peopleResults,
    mentionResults,
    postResults,
    hashtagsPage,
    peoplePage,
    mentionsPage,
    postsPage,
    hasMoreHashtags,
    hasMorePeople,
    hasMoreMentions,
    hasMorePosts,
    recentSearches,
    hashtagsTotalCount,
    peopleTotalCount,
    mentionsTotalCount,
    postsTotalCount,
    hashtagsError,
    peopleError,
    mentionsError,
    postsError,
  ];
}
