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
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/post/bloc/post_creation_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_creation_event.dart';
import 'package:veryfyd/features/post/bloc/post_creation_state.dart';
import 'package:veryfyd/features/post/pages/create_post_page.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';

class _MockApiClient extends Mock implements ApiClient {}

class _MockProfileRepository extends Mock implements ProfileRepository {}

class _MockPostCreationBloc
    extends MockBloc<PostCreationEvent, PostCreationState>
    implements PostCreationBloc {}

class _FakePostCreationEvent extends Fake implements PostCreationEvent {}

void main() {
  late _MockApiClient apiClient;
  late _MockPostCreationBloc creationBloc;

  setUpAll(() => registerFallbackValue(_FakePostCreationEvent()));

  setUp(() {
    Environment.initialize(apiBaseUrl: 'http://localhost:18080/v1');
    apiClient = _MockApiClient();
    creationBloc = _MockPostCreationBloc();
    when(() => creationBloc.state).thenReturn(const PostCreationIdle());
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
    await creationBloc.close();
    await GetIt.instance.reset();
  });

  for (final groupId in <String?>[null, 'community-1']) {
    final surface = groupId == null ? 'feed' : 'community';

    testWidgets(
      '$surface post creation accepts text containing profanity',
      (tester) async {
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeService>.value(
                value: ThemeService.instance,
              ),
              ChangeNotifierProvider<UserProvider>(
                create:
                    (_) => UserProvider(
                      profileRepository: _MockProfileRepository(),
                    ),
              ),
              BlocProvider<PostCreationBloc>.value(value: creationBloc),
            ],
            child: MaterialApp(
              home: CreatePostPage(
                groupId: groupId,
                groupName: groupId == null ? null : 'Community',
              ),
            ),
          ),
        );
        await tester.pump();

        await tester.enterText(find.byType(TextField), 'sh1t post');
        await tester.ensureVisible(find.text('Create').last);
        await tester.tap(find.text('Create').last);
        await tester.pump();

        final event =
            verify(() => creationBloc.add(captureAny())).captured.single;
        expect(event, isA<CreatePostRequested>());
        expect((event as CreatePostRequested).content, 'sh1t post');
        expect(event.groupId, groupId);
      },
    );
  }
}
