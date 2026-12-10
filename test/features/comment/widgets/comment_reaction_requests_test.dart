import 'package:bloc_test/bloc_test.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/data/models/user_profile.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_event.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/features/comment/bloc/comment_bloc.dart';
import 'package:veryfyd/features/comment/models/comment_model.dart';
import 'package:veryfyd/features/comment/repositories/comment_repository.dart';
import 'package:veryfyd/features/comment/widgets/comment_item.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_bloc.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_event.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_state.dart';
import 'package:veryfyd/features/reaction/repositories/reaction_repository.dart';
import 'package:veryfyd/shared/image/models/image_model.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';

class MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

class MockReactionBloc extends MockBloc<ReactionEvent, ReactionState>
    implements ReactionBloc {}

class MockProfileRepository extends Mock implements ProfileRepository {}

class MockReactionRepository extends Mock implements ReactionRepository {}

class MockImageRepository extends Mock implements ImageRepository {}

class _RecordingApiClient extends ApiClient {
  _RecordingApiClient() : super(baseUrl: 'http://127.0.0.1:9/v1');

  final posts = <String>[];

  @override
  Future<Response> post(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    posts.add(path);
    return Response<dynamic>(
      requestOptions: RequestOptions(path: path),
      statusCode: 200,
    );
  }
}

void main() {
  testWidgets(
    'reacting to a comment sends only the toggle, no extra comment request',
    (tester) async {
      final apiClient = _RecordingApiClient();
      final authBloc = MockAuthBloc();
      final reactionBloc = MockReactionBloc();
      final profileRepository = MockProfileRepository();
      final reactionRepository = MockReactionRepository();
      final imageRepository = MockImageRepository();
      final comment = Comment(
        id: 'comment-1',
        content: 'A comment',
        createdAt: DateTime(2026),
        postId: 'post-1',
        reactionCounts: const {'like': 1},
        author: Author(
          id: 'other-user',
          firstName: 'Other',
          lastName: 'User',
          email: 'other@example.com',
          profile: Profile(
            id: 'profile-1',
            userName: 'other',
            useNickname: true,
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
      final userProvider = UserProvider(profileRepository: profileRepository)
        ..setUser(
          UserFullProfile(
            id: 'current-user',
            profile: UserProfile(),
            workplaces: [],
            educationalBackgrounds: [],
            contactInformations: [],
          ),
        );

      when(() => authBloc.state).thenReturn(const AuthAuthenticatedState());
      when(() => reactionBloc.state).thenReturn(ReactionInitialState());
      when(
        () => profileRepository.getUserId(),
      ).thenAnswer((_) async => 'current-user');
      when(
        () => reactionRepository.getUserReactionBatched(
          contentType: 'comment',
          contentId: 'comment-1',
        ),
      ).thenAnswer((_) async => null);
      when(
        () => reactionRepository.getReactionSummary2(
          any(),
          any(),
          page: any(named: 'page'),
          size: any(named: 'size'),
          includeUsers: any(named: 'includeUsers'),
        ),
      ).thenAnswer((_) async => const <String, dynamic>{});
      when(
        () => imageRepository.getImageFileUrl(
          any(),
          any(),
          width: any(named: 'width'),
        ),
      ).thenAnswer((_) async => ImageModel(imageUrl: ''));
      final commentRepository = CommentRepository(apiClient: apiClient);
      final commentBloc = CommentBloc(commentRepository: commentRepository);
      addTearDown(commentBloc.close);
      addTearDown(authBloc.close);
      addTearDown(reactionBloc.close);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            BlocProvider<AuthBloc>.value(value: authBloc),
            BlocProvider<ReactionBloc>.value(value: reactionBloc),
            BlocProvider<CommentBloc>.value(value: commentBloc),
            ChangeNotifierProvider<UserProvider>.value(value: userProvider),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: CommentItem(
                  comment: comment,
                  postId: 'post-1',
                  isVerified: true,
                  commentRepository: commentRepository,
                  profileRepository: profileRepository,
                  reactionRepository: reactionRepository,
                  imageRepository: imageRepository,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('👍'));
      await tester.pumpAndSettle();

      verify(
        () => reactionBloc.add(
          const NewToggleReactionEvent(
            contentType: 'comment',
            contentId: 'comment-1',
            reactionId: 'like',
          ),
        ),
      ).called(1);
      expect(apiClient.posts, isEmpty);
    },
  );
}
