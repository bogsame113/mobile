import 'package:bloc_test/bloc_test.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/config/environment.dart';
import 'package:veryfyd/features/comment/bloc/comment_bloc.dart';
import 'package:veryfyd/features/comment/bloc/comment_event.dart';
import 'package:veryfyd/features/comment/bloc/comment_state.dart';
import 'package:veryfyd/features/comment/models/comment_model.dart';
import 'package:veryfyd/features/comment/widgets/comment_input.dart';
import 'package:veryfyd/features/comment/widgets/reply_input.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';

class _MockApiClient extends Mock implements ApiClient {}

class _MockImageRepository extends Mock implements ImageRepository {}

class _MockCommentBloc extends MockBloc<CommentEvent, CommentState>
    implements CommentBloc {}

void main() {
  late _MockApiClient apiClient;
  late _MockCommentBloc commentBloc;

  setUp(() {
    Environment.initialize(apiBaseUrl: 'http://localhost:18080/v1');
    apiClient = _MockApiClient();
    commentBloc = _MockCommentBloc();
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
    when(() => apiClient.get(any())).thenAnswer(
      (invocation) async => Response(
        requestOptions: RequestOptions(path: invocation.positionalArguments[0]),
        statusCode: 200,
        data: {
          'firstName': 'Test',
          'lastName': 'User',
          'profile': {'profilePic': ''},
        },
      ),
    );
    GetIt.instance
      ..registerSingleton<ApiClient>(apiClient)
      ..registerSingleton<ImageRepository>(_MockImageRepository());
  });

  tearDown(() async {
    await commentBloc.close();
    await GetIt.instance.reset();
  });

  Widget app(Widget child) => MaterialApp(
    home: BlocProvider<CommentBloc>.value(
      value: commentBloc,
      child: Scaffold(body: child),
    ),
  );

  Author author() => Author(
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
  );

  Comment comment({String? parentCommentId}) => Comment(
    id: parentCommentId == null ? 'comment-1' : 'reply-1',
    content: 'Existing comment',
    createdAt: DateTime(2026),
    postId: 'post-1',
    parentCommentId: parentCommentId,
    author: author(),
  );

  testWidgets('comment input submits text containing profanity', (
    tester,
  ) async {
    var submissions = 0;
    await tester.pumpWidget(
      app(
        CommentInput(
          postId: 'post-1',
          onCommentSubmitted: (content, imageFileId, mentionedUserIds) {
            submissions++;
          },
        ),
      ),
    );
    await tester.pump();

    await tester.enterText(find.byType(TextField), 'sh1t comment');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    expect(submissions, 1);
  });

  testWidgets('inline reply input submits text containing profanity', (
    tester,
  ) async {
    var submissions = 0;
    await tester.pumpWidget(
      app(
        ReplyInput(
          postId: 'post-1',
          parentCommentId: 'comment-1',
          onReplySubmitted: (content, mentionedUserIds) => submissions++,
          onCancel: () {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 101));

    await tester.enterText(find.byType(TextField), 'sh1t reply');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    expect(submissions, 1);
  });

  testWidgets('comment edit submits text containing profanity', (
    tester,
  ) async {
    var submissions = 0;
    await tester.pumpWidget(
      app(
        CommentInput(
          postId: 'post-1',
          editingComment: comment(),
          onCommentSubmitted: (content, imageFileId, mentionedUserIds) {
            submissions++;
          },
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 101));

    await tester.enterText(find.byType(TextField), 'sh1t edit');
    await tester.tap(find.byIcon(Icons.check));
    await tester.pump();
    expect(submissions, 1);
  });

  testWidgets('bottom-sheet reply submits text containing profanity', (
    tester,
  ) async {
    var submissions = 0;
    await tester.pumpWidget(
      app(
        CommentInput(
          postId: 'post-1',
          replyingToComment: comment(),
          onCommentSubmitted: (content, imageFileId, mentionedUserIds) {
            submissions++;
          },
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 101));

    await tester.enterText(find.byType(TextField), 'sh1t reply');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    expect(submissions, 1);
  });

  testWidgets('reply edit submits text containing profanity', (
    tester,
  ) async {
    var submissions = 0;
    await tester.pumpWidget(
      app(
        CommentInput(
          postId: 'post-1',
          editingComment: comment(parentCommentId: 'comment-1'),
          onCommentSubmitted: (content, imageFileId, mentionedUserIds) {
            submissions++;
          },
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 101));

    await tester.enterText(find.byType(TextField), 'sh1t reply edit');
    await tester.tap(find.byIcon(Icons.check));
    await tester.pump();
    expect(submissions, 1);
  });
}
