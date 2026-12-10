import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/search/bloc/search_bloc.dart';
import 'package:veryfyd/features/search/bloc/search_event.dart';
import 'package:veryfyd/features/search/bloc/search_state.dart';
import 'package:veryfyd/features/search/models/paginated_response.dart';
import 'package:veryfyd/features/search/models/search_user_result.dart';
import 'package:veryfyd/features/search/repositories/search_repository.dart';
import 'package:veryfyd/features/search/services/recent_searches_service.dart';

class MockSearchRepository extends Mock implements SearchRepository {}

class MockRecentSearchesService extends Mock implements RecentSearchesService {}

void main() {
  late SearchBloc bloc;
  late MockSearchRepository mockRepo;
  late MockRecentSearchesService mockRecent;

  setUp(() {
    mockRepo = MockSearchRepository();
    mockRecent = MockRecentSearchesService();
    bloc = SearchBloc(searchRepository: mockRepo, recentSearchesService: mockRecent);
  });

  tearDown(() => bloc.close());

  group('SearchQueryChanged', () {
    blocTest<SearchBloc, SearchState>(
      'resets state when query < 2 chars',
      build: () => bloc,
      act: (b) => b.add(const SearchQueryChanged('a')),
      expect: () => [const SearchState(query: 'a')],
    );

    blocTest<SearchBloc, SearchState>(
      'emits loading then loaded on valid query',
      build: () {
        when(
          () => mockRepo.searchPeople(
            searchTerm: any(named: 'searchTerm'),
            pageNumber: any(named: 'pageNumber'),
            pageSize: any(named: 'pageSize'),
          ),
        ).thenAnswer((_) async => PaginatedResponse.empty<SearchUserResult>());
        when(
          () => mockRepo.searchPosts(
            searchTerm: any(named: 'searchTerm'),
            pageNumber: any(named: 'pageNumber'),
            pageSize: any(named: 'pageSize'),
          ),
        ).thenAnswer((_) async => PaginatedResponse.empty<Post>());
        return bloc;
      },
      act: (b) => b.add(const SearchQueryChanged('test')),
      wait: const Duration(milliseconds: 500),
      expect:
          () => [
            const SearchState(query: 'test'),
            const SearchState(
              query: 'test',
              peopleStatus: SearchStatus.loading,
              postsStatus: SearchStatus.loading,
            ),
            const SearchState(
              query: 'test',
              peopleStatus: SearchStatus.loaded,
              postsStatus: SearchStatus.loaded,
            ),
          ],
    );
  });

  group('SearchCleared', () {
    blocTest<SearchBloc, SearchState>(
      'resets to initial state preserving recent searches',
      build: () => bloc,
      seed: () => const SearchState(query: 'test', recentSearches: ['flutter', 'dart']),
      act: (b) => b.add(const SearchCleared()),
      expect:
          () => [
            const SearchState(recentSearches: ['flutter', 'dart']),
          ],
    );
  });

  group('SearchTabChanged', () {
    blocTest<SearchBloc, SearchState>(
      'updates active tab',
      build: () => bloc,
      act: (b) => b.add(const SearchTabChanged(SearchTab.people)),
      expect: () => [const SearchState(activeTab: SearchTab.people)],
    );
  });

  group('RecentSearches', () {
    blocTest<SearchBloc, SearchState>(
      'loads recent searches',
      build: () {
        when(() => mockRecent.getRecentSearches()).thenAnswer((_) async => ['flutter', 'dart']);
        return bloc;
      },
      act: (b) => b.add(const LoadRecentSearches()),
      expect:
          () => [
            const SearchState(recentSearches: ['flutter', 'dart']),
          ],
    );

    blocTest<SearchBloc, SearchState>(
      'removes a recent search',
      build: () {
        when(() => mockRecent.removeSearch('dart')).thenAnswer((_) async {});
        when(() => mockRecent.getRecentSearches()).thenAnswer((_) async => ['flutter']);
        return bloc;
      },
      act: (b) => b.add(const RecentSearchRemoved('dart')),
      expect:
          () => [
            const SearchState(recentSearches: ['flutter']),
          ],
    );

    blocTest<SearchBloc, SearchState>(
      'clears all recent searches',
      build: () {
        when(() => mockRecent.clearAll()).thenAnswer((_) async {});
        return bloc;
      },
      act: (b) => b.add(const RecentSearchesCleared()),
      expect: () => [const SearchState()],
    );
  });
}
