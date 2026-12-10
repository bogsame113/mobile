import 'package:bloc_test/bloc_test.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/config/environment.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
import 'package:veryfyd/features/post/bloc/post_state.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/models/post_privacy.dart';
import 'package:veryfyd/features/post/pages/edit_post_page.dart';

class _MockApiClient extends Mock implements ApiClient {}

class _MockPostBloc extends MockBloc<PostEvent, PostState>
    implements PostBloc {}

class _FakePostEvent extends Fake implements PostEvent {}

void main() {
  late _MockApiClient apiClient;
  late _MockPostBloc postBloc;

  setUpAll(() => registerFallbackValue(_FakePostEvent()));

  setUp(() {
    Environment.initialize(apiBaseUrl: 'http://localhost:18080/v1');
    apiClient = _MockApiClient();
    postBloc = _MockPostBloc();
    when(() => postBloc.state).thenReturn(PostInitialState());
    when(
      () =>
          apiClient.get(any(), queryParameters: any(named: 'queryParameters')),
    ).thenAnswer(
      (invocation) async => Response(
        requestOptions: RequestOptions(path: invocation.positionalArguments[0]),
        statusCode: 200,
        data: {
          'items': <Object>[],
          'currentPage': 1,
          'pageSize': 100,
          'totalCount': 0,
          'totalPages': 0,
          'hasPreviousPage': false,
          'hasNextPage': false,
        },
      ),
    );
    GetIt.instance.registerSingleton<ApiClient>(apiClient);
  });

  tearDown(() async {
    await postBloc.close();
    await GetIt.instance.reset();
  });

  Post post({String? groupId}) => Post(
    id: 'post-1',
    groupId: groupId,
    title: 'Post',
    content: 'Existing content',
    publishedAt: DateTime(2026),
    totalPostReactions: 0,
    like: 0,
    love: 0,
    funny: 0,
    sad: 0,
    commentsCount: 0,
    tags: const [],
    images: const [],
    privacy: PostPrivacy.public,
    createdAt: DateTime(2026),
    author: Author(
      id: 'user-1',
      firstName: 'Test',
      lastName: 'User',
      email: 'test@example.com',
      profile: Profile(
        id: 'profile-1',
        userName: 'test',
        profilePic: '',
        aboutMe: '',
        gender: '',
        birthdate: DateTime(2000),
      ),
      educationalBackground: const [],
      contactInformation: const [],
      workplace: const [],
    ),
  );

  for (final groupId in <String?>[null, 'community-1']) {
    final surface = groupId == null ? 'feed' : 'community';

    testWidgets('$surface post edit accepts text containing profanity', (
      tester,
    ) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<ThemeService>.value(
              value: ThemeService.instance,
            ),
            BlocProvider<PostBloc>.value(value: postBloc),
          ],
          child: MaterialApp(home: EditPostPage(post: post(groupId: groupId))),
        ),
      );
      await tester.pump();
      clearInteractions(postBloc);

      await tester.enterText(find.byType(TextField), 'sh1t update');
      await tester.ensureVisible(find.text('Update'));
      await tester.tap(find.text('Update'));
      await tester.pump();

      final event = verify(() => postBloc.add(captureAny())).captured.single;
      expect(event, isA<UpdatePostEvent>());
      expect((event as UpdatePostEvent).content, 'sh1t update');
    });
  }
}
