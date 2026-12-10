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
import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/data/models/user_profile.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/comment/bloc/comment_bloc.dart';
import 'package:veryfyd/features/comment/bloc/comment_event.dart';
import 'package:veryfyd/features/comment/bloc/comment_state.dart';
import 'package:veryfyd/features/comment/widgets/comment_input.dart';
import 'package:veryfyd/features/comment/widgets/reply_input.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';

class _MockApiClient extends Mock implements ApiClient {}

class _MockImageRepository extends Mock implements ImageRepository {}

class _MockProfileRepository extends Mock implements ProfileRepository {}

class _MockCommentBloc extends MockBloc<CommentEvent, CommentState>
    implements CommentBloc {}

class _FakeCommentEvent extends Fake implements CommentEvent {}

/// The comment and reply boxes take the signed-in user's name and picture from
/// UserProvider when it has them, so opening a box does not read the profile.
void main() {
  late _MockApiClient apiClient;
  late _MockCommentBloc commentBloc;
  late _MockProfileRepository profileRepository;

  setUpAll(() {
    registerFallbackValue(_FakeCommentEvent());
  });

  setUp(() {
    Environment.initialize(apiBaseUrl: 'http://localhost:18080/v1');
    apiClient = _MockApiClient();
    commentBloc = _MockCommentBloc();
    profileRepository = _MockProfileRepository();
    when(() => commentBloc.state).thenReturn(CommentInitialState());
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
    when(() => profileRepository.getUserProfilePicture()).thenAnswer(
      (_) async => 'https://cdn.example.com/repo-picture.png',
    );
    when(
      () => profileRepository.getUserFullName(),
    ).thenAnswer((_) async => 'Repo Person');
    GetIt.instance
      ..registerSingleton<ApiClient>(apiClient)
      ..registerSingleton<ImageRepository>(_MockImageRepository());
  });

  tearDown(() async {
    await commentBloc.close();
    await GetIt.instance.reset();
  });

  UserProvider signedInUsers() {
    final provider = UserProvider(profileRepository: profileRepository);
    provider.setUser(
      UserFullProfile(
        id: 'user-1',
        firstName: 'Ana',
        lastName: 'Santos',
        profile: UserProfile(profilePic: 'file-id-1'),
        workplaces: [],
        educationalBackgrounds: [],
        contactInformations: [],
      ),
    );
    return provider;
  }

  Widget app(Widget child, {UserProvider? users}) {
    final body = BlocProvider<CommentBloc>.value(
      value: commentBloc,
      child: Scaffold(body: child),
    );
    return MaterialApp(
      home:
          users == null
              ? body
              : ChangeNotifierProvider<UserProvider>.value(
                value: users,
                child: body,
              ),
    );
  }

  testWidgets(
    'comment input with the user in UserProvider does not read the profile, '
    'and the optimistic comment is authored by that user',
    (tester) async {
      await tester.pumpWidget(
        app(
          CommentInput(
            postId: 'post-1',
            profileRepository: profileRepository,
            onCommentSubmitted: (content, imageFileId, mentionedUserIds) {},
          ),
          users: signedInUsers(),
        ),
      );
      await tester.pump();

      verifyNever(() => profileRepository.getUserProfilePicture());
      verifyNever(() => profileRepository.getUserFullName());

      await tester.enterText(find.byType(TextField), 'Hello there');
      await tester.tap(find.byIcon(Icons.send));
      await tester.pump();

      final event =
          verify(() => commentBloc.add(captureAny())).captured.single
              as AddTemporaryCommentEvent;
      expect(event.comment.author.firstName, 'Ana');
      expect(event.comment.author.lastName, 'Santos');
      expect(event.comment.author.profile.profilePic, 'file-id-1');
      verifyNever(() => profileRepository.getUserProfilePicture());
      verifyNever(() => profileRepository.getUserFullName());
    },
  );

  testWidgets(
    'comment input without a loaded user falls back to the profile repository once',
    (tester) async {
      await tester.pumpWidget(
        app(
          CommentInput(
            postId: 'post-1',
            profileRepository: profileRepository,
            onCommentSubmitted: (content, imageFileId, mentionedUserIds) {},
          ),
          // A provider that has not loaded the user yet.
          users: UserProvider(profileRepository: profileRepository),
        ),
      );
      await tester.pump();

      verify(() => profileRepository.getUserProfilePicture()).called(1);
      verify(() => profileRepository.getUserFullName()).called(1);

      await tester.enterText(find.byType(TextField), 'Hello there');
      await tester.tap(find.byIcon(Icons.send));
      await tester.pump();

      final event =
          verify(() => commentBloc.add(captureAny())).captured.single
              as AddTemporaryCommentEvent;
      expect(event.comment.author.firstName, 'Repo');
      expect(
        event.comment.author.profile.profilePic,
        'https://cdn.example.com/repo-picture.png',
      );
    },
  );

  testWidgets(
    'comment input without any UserProvider still falls back to the repository',
    (tester) async {
      await tester.pumpWidget(
        app(
          CommentInput(
            postId: 'post-1',
            profileRepository: profileRepository,
            onCommentSubmitted: (content, imageFileId, mentionedUserIds) {},
          ),
        ),
      );
      await tester.pump();

      verify(() => profileRepository.getUserProfilePicture()).called(1);
      verify(() => profileRepository.getUserFullName()).called(1);
    },
  );

  testWidgets(
    'reply input with the user in UserProvider does not read the profile',
    (tester) async {
      await tester.pumpWidget(
        app(
          ReplyInput(
            postId: 'post-1',
            parentCommentId: 'comment-1',
            profileRepository: profileRepository,
            onReplySubmitted: (content, mentionedUserIds) {},
            onCancel: () {},
          ),
          users: signedInUsers(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 101));

      verifyNever(() => profileRepository.getUserProfilePicture());
      verifyNever(() => profileRepository.getUserFullName());

      await tester.enterText(find.byType(TextField), 'A reply');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send));
      await tester.pump();

      final event =
          verify(() => commentBloc.add(captureAny())).captured.single
              as AddTemporaryReplyEvent;
      expect(event.reply.author.firstName, 'Ana');
      expect(event.reply.author.profile.profilePic, 'file-id-1');
      verifyNever(() => profileRepository.getUserProfilePicture());
    },
  );

  testWidgets(
    'reply input without a loaded user falls back to the repository once',
    (tester) async {
      await tester.pumpWidget(
        app(
          ReplyInput(
            postId: 'post-1',
            parentCommentId: 'comment-1',
            profileRepository: profileRepository,
            onReplySubmitted: (content, mentionedUserIds) {},
            onCancel: () {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 101));

      verify(() => profileRepository.getUserProfilePicture()).called(1);
      verify(() => profileRepository.getUserFullName()).called(1);
    },
  );
}
