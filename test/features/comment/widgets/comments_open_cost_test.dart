import 'dart:async';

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
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_event.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/features/comment/bloc/comment_bloc.dart';
import 'package:veryfyd/features/comment/bloc/comment_event.dart';
import 'package:veryfyd/features/comment/models/comment_model.dart';
import 'package:veryfyd/features/comment/repositories/comment_repository.dart';
import 'package:veryfyd/features/comment/widgets/comment_item.dart';
import 'package:veryfyd/features/comment/widgets/comments_bottom_sheet.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';
import 'package:veryfyd/features/reaction/repositories/reaction_repository.dart';
import 'package:veryfyd/shared/image/models/image_model.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';

class _MockApiClient extends Mock implements ApiClient {}

class _MockAuthBloc extends MockBloc<AuthEvent, AuthState>
    implements AuthBloc {}

class _MockCommentRepository extends Mock implements CommentRepository {}

class _MockProfileRepository extends Mock implements ProfileRepository {}

class _MockReactionRepository extends Mock implements ReactionRepository {}

class _MockImageRepository extends Mock implements ImageRepository {}

Comment _comment(String id, String content, int minute, {String? postId}) {
  return Comment(
    id: id,
    content: content,
    createdAt: DateTime(2026, 1, 1, 10, minute),
    postId: postId ?? 'post-1',
    author: Author(
      id: 'author-$id',
      firstName: 'Author',
      lastName: id,
      email: '',
      profile: Profile(
        id: 'profile-$id',
        userName: 'author$id',
        profilePic: 'pic-$id',
        aboutMe: '',
        gender: '',
        birthdate: DateTime(2000),
      ),
      educationalBackground: const [],
      contactInformation: const [],
      workplace: const [],
    ),
  );
}

/// What the comments screen builds when it opens, and what it keeps while
/// comments are sent.
void main() {
  late _MockApiClient apiClient;
  late _MockAuthBloc authBloc;
  late _MockCommentRepository commentRepository;
  late _MockProfileRepository profileRepository;
  late _MockReactionRepository reactionRepository;
  late _MockImageRepository imageRepository;
  // Made inside the test, so its streams run in the test's own clock.
  late CommentBloc commentBloc;
  late UserProvider users;
  var avatarLookups = <String>[];

  setUp(() {
    Environment.initialize(apiBaseUrl: 'http://localhost:18080/v1');
    avatarLookups = <String>[];
    apiClient = _MockApiClient();
    authBloc = _MockAuthBloc();
    commentRepository = _MockCommentRepository();
    profileRepository = _MockProfileRepository();
    reactionRepository = _MockReactionRepository();
    imageRepository = _MockImageRepository();
    when(() => authBloc.state).thenReturn(const AuthAuthenticatedState());
    when(
      () =>
          apiClient.get(any(), queryParameters: any(named: 'queryParameters')),
    ).thenAnswer(
      (invocation) async => Response(
        requestOptions: RequestOptions(path: invocation.positionalArguments[0]),
        statusCode: 200,
        data: <String, dynamic>{},
      ),
    );
    when(
      () => reactionRepository.getUserReactionBatched(
        contentType: any(named: 'contentType'),
        contentId: any(named: 'contentId'),
      ),
    ).thenAnswer((_) async => null);
    when(
      () => imageRepository.getImageFileUrl(
        any(),
        any(),
        width: any(named: 'width'),
      ),
    ).thenAnswer((invocation) async {
      avatarLookups.add(invocation.positionalArguments[1] as String);
      return ImageModel(imageUrl: '');
    });
    GetIt.instance
      ..registerSingleton<ApiClient>(apiClient)
      ..registerSingleton<ImageRepository>(imageRepository);
    users = UserProvider(profileRepository: profileRepository)..setUser(
      UserFullProfile(
        id: 'user-1',
        firstName: 'Ana',
        lastName: 'Santos',
        profile: UserProfile(profilePic: ''),
        workplaces: [],
        educationalBackgrounds: [],
        contactInformations: [],
      ),
    );
  });

  tearDown(() async {
    await commentBloc.close();
    await authBloc.close();
    await GetIt.instance.reset();
  });

  // The bloc answers on microtasks that only run between pumps.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
  }

  void makeBloc() {
    commentBloc = CommentBloc(commentRepository: commentRepository);
  }

  Widget screen(Widget child) {
    return MultiProvider(
      providers: [
        BlocProvider<AuthBloc>.value(value: authBloc),
        BlocProvider<CommentBloc>.value(value: commentBloc),
        ChangeNotifierProvider<UserProvider>.value(value: users),
      ],
      child: MaterialApp(home: Scaffold(body: child)),
    );
  }

  Widget sheet(String postId) {
    return CommentsBottomSheet(
      postId: postId,
      commentRepository: commentRepository,
      profileRepository: profileRepository,
      reactionRepository: reactionRepository,
      imageRepository: imageRepository,
    );
  }

  testWidgets(
    'rows stay (same state objects) while a comment is sent, and the new one '
    'goes to the bottom',
    (tester) async {
      makeBloc();
      final first = _comment('c1', 'First comment', 1);
      final second = _comment('c2', 'Second comment', 2);
      final sending = Completer<Comment>();
      when(
        () => commentRepository.getPostComments('post-1'),
      ).thenAnswer((_) async => [first]);
      when(
        () => commentRepository.addComment(
          postId: any(named: 'postId'),
          content: any(named: 'content'),
          parentCommentId: any(named: 'parentCommentId'),
          imageFileId: any(named: 'imageFileId'),
          mentionedUserIds: any(named: 'mentionedUserIds'),
        ),
      ).thenAnswer((_) => sending.future);

      await tester.pumpWidget(screen(sheet('post-1')));
      await settle(tester);
      expect(find.text('First comment'), findsOneWidget);
      final rowState = tester.state(find.byType(CommentItem));

      commentBloc.add(
        const AddCommentEvent(postId: 'post-1', content: 'Second comment'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Sending: the list is still there, it is not rebuilt as an empty box.
      expect(find.text('First comment'), findsOneWidget);
      expect(tester.state(find.byType(CommentItem)), same(rowState));

      sending.complete(second);
      await settle(tester);

      expect(find.text('First comment'), findsOneWidget);
      expect(find.text('Second comment'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('First comment')).dy,
        lessThan(tester.getTopLeft(find.text('Second comment')).dy),
      );
      expect(
        tester.state(find.byKey(const ValueKey('c1'))),
        same(rowState),
        reason: 'the first row was not made again',
      );
    },
  );

  testWidgets(
    'the list of another post that is the bloc state at open is not built',
    (tester) async {
      makeBloc();
      final other = _comment('o1', 'Other post comment', 1, postId: 'post-2');
      final mine = Completer<List<Comment>>();
      when(
        () => commentRepository.getPostComments('post-2'),
      ).thenAnswer((_) async => [other]);
      when(
        () => commentRepository.getPostComments('post-1'),
      ).thenAnswer((_) => mine.future);

      commentBloc.add(const LoadPostCommentsEvent(postId: 'post-2'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));

      await tester.pumpWidget(screen(sheet('post-1')));

      // The first frame of the sheet: nothing of the other post is built.
      expect(find.text('Other post comment'), findsNothing);
      expect(find.byType(CommentItem), findsNothing);

      mine.complete([_comment('c1', 'My comment', 1)]);
      await settle(tester);
      expect(find.text('My comment'), findsOneWidget);
      expect(find.text('Other post comment'), findsNothing);
    },
  );

  testWidgets(
    'a row looks up the author picture once and is not built again when the '
    'user has no reaction on it',
    (tester) async {
      makeBloc();
      final first = _comment('c1', 'First comment', 1);
      await tester.pumpWidget(
        screen(
          CommentItem(
            comment: first,
            postId: 'post-1',
            commentRepository: commentRepository,
            profileRepository: profileRepository,
            reactionRepository: reactionRepository,
            imageRepository: imageRepository,
          ),
        ),
      );
      await settle(tester);

      expect(find.text('First comment'), findsOneWidget);
      verify(
        () => reactionRepository.getUserReactionBatched(
          contentType: 'comment',
          contentId: 'c1',
        ),
      ).called(1);
      expect(avatarLookups, ['pic-c1']);
    },
  );
}
