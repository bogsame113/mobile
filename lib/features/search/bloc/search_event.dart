import 'package:equatable/equatable.dart';

enum SearchTab { all, hashtags, people, mentions, posts }

abstract class SearchEvent extends Equatable {
  const SearchEvent();

  @override
  List<Object?> get props => [];
}

class SearchQueryChanged extends SearchEvent {
  final String query;
  const SearchQueryChanged(this.query);

  @override
  List<Object?> get props => [query];
}

class SearchSubmitted extends SearchEvent {
  final String query;
  const SearchSubmitted(this.query);

  @override
  List<Object?> get props => [query];
}

class SearchCleared extends SearchEvent {
  const SearchCleared();
}

class SearchTabChanged extends SearchEvent {
  final SearchTab tab;
  const SearchTabChanged(this.tab);

  @override
  List<Object?> get props => [tab];
}

class LoadMorePeople extends SearchEvent {
  const LoadMorePeople();
}

class LoadMoreHashtags extends SearchEvent {
  const LoadMoreHashtags();
}

class LoadMorePosts extends SearchEvent {
  const LoadMorePosts();
}

class LoadMoreMentions extends SearchEvent {
  const LoadMoreMentions();
}

class RecentSearchSelected extends SearchEvent {
  final String term;
  const RecentSearchSelected(this.term);

  @override
  List<Object?> get props => [term];
}

class RecentSearchRemoved extends SearchEvent {
  final String term;
  const RecentSearchRemoved(this.term);

  @override
  List<Object?> get props => [term];
}

class RecentSearchesCleared extends SearchEvent {
  const RecentSearchesCleared();
}

class LoadRecentSearches extends SearchEvent {
  const LoadRecentSearches();
}
