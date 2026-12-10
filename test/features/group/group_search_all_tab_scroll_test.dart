import 'package:bloc_test/bloc_test.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_event.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/features/group/pages/group_search_page.dart';
import 'package:veryfyd/features/search/models/search_hashtag_result.dart';
import 'package:veryfyd/features/search/models/search_user_result.dart';
import 'package:veryfyd/features/search/repositories/search_repository.dart';
import 'package:veryfyd/features/search/services/recent_searches_service.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';

class _MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

/// Every request fails: the page gets its results from [_FakeSearchRepository], and finds no
/// communities.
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

/// Hashtags and people for the All tab, more than a short screen shows.
class _FakeSearchRepository extends SearchRepository {
  _FakeSearchRepository(ApiClient api) : super(apiClient: api);

  @override
  Future<UnifiedSearchResponse> search({required String query}) async => UnifiedSearchResponse(
    query: query,
    people: [
      for (var i = 0; i < 3; i++)
        SearchUserResult(id: 'user-$i', firstName: 'Jane', lastName: 'Doe $i'),
    ],
    peopleTotalCount: 3,
    hasMorePeople: false,
    hashtags: [for (var i = 0; i < 3; i++) SearchHashtagResult(tag: 'tag$i', postCount: 5)],
    hashtagsTotalCount: 3,
    hasMoreHashtags: false,
    mentions: const [],
    mentionsTotalCount: 0,
    hasMoreMentions: false,
    posts: const [],
    postsTotalCount: 0,
    hasMorePosts: false,
  );
}

void main() {
  // Nothing keeps a search tab alive while another one is shown, so the All tab is disposed too.
  // Like the lists of the other tabs it is restored by the page storage, which needs a key on the
  // scroll view.
  testWidgets('the All tab gets its scroll position back after a visit to another tab', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 340); // short: the previews do not fit
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final getIt = GetIt.instance;
    await getIt.reset();
    addTearDown(getIt.reset);
    final api = _OfflineApiClient();
    getIt.registerSingleton<ApiClient>(api);
    getIt.registerLazySingleton<ImageRepository>(() => ImageRepository());
    getIt.registerSingleton<SearchRepository>(_FakeSearchRepository(api));
    getIt.registerSingleton<RecentSearchesService>(RecentSearchesService());
    final authBloc = _MockAuthBloc();
    whenListen(authBloc, const Stream<AuthState>.empty(), initialState: AuthUnauthenticatedState());
    final users =
        UserProvider()..setUser(
          UserFullProfile(
            id: 'viewer-1',
            workplaces: [],
            educationalBackgrounds: [],
            contactInformations: [],
          ),
        );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ThemeService>.value(value: ThemeService.instance),
          ChangeNotifierProvider<UserProvider>.value(value: users),
        ],
        child: BlocProvider<AuthBloc>.value(
          value: authBloc,
          child: const MaterialApp(home: GroupSearchPage()),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(find.byType(TextField), 'hello');
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100)); // both searches are debounced
    }

    final allScroll = find.byWidgetPredicate(
      (w) => w is SingleChildScrollView && w.scrollDirection == Axis.vertical,
    );
    expect(allScroll, findsOneWidget, reason: 'the All tab shows the results');
    double allOffset() =>
        tester
            .state<ScrollableState>(
              find.descendant(of: allScroll.first, matching: find.byType(Scrollable)).first,
            )
            .position
            .pixels;

    Future<void> openTab(String label) async {
      final chip = find.descendant(
        of: find.byType(ChoiceChip),
        matching: find.textContaining('$label ('),
      );
      await tester.ensureVisible(chip);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(chip);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    await tester.drag(allScroll.first, const Offset(0, -300));
    await tester.pump(const Duration(milliseconds: 500));
    final scrolled = allOffset();
    expect(scrolled, greaterThan(20), reason: 'the All tab was scrolled');

    await openTab('People');
    expect(allScroll, findsNothing, reason: 'the All tab is gone while another one is shown');
    await openTab('All');

    expect(allOffset(), closeTo(scrolled, 1), reason: 'the All tab is where it was');

    // The page's debounce and focus timers must not outlive the test.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
