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
import 'package:veryfyd/features/comment/widgets/comments_bottom_sheet.dart';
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
    when(
      () => commentBloc.state,
    ).thenReturn(const CommentLoadedState(postId: 'post-1', comments: []));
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

  testWidgets('shows validation snackbar above the comments bottom sheet', (
    tester,
  ) async {
    const keyboardHeight = 300.0;
    addTearDown(tester.view.resetViewInsets);

    await tester.pumpWidget(
      BlocProvider<CommentBloc>.value(
        value: commentBloc,
        child: MaterialApp(
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: TextButton(
                    onPressed:
                        () => CommentsBottomSheet.show(
                          context,
                          'post-1',
                          isVerified: true,
                        ),
                    child: const Text('Comments'),
                  ),
                ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Comments'));
    await tester.pumpAndSettle();
    final longComment = 'a' * 1601;
    await tester.enterText(find.byType(TextField), longComment);
    tester.view.viewInsets = FakeViewPadding(
      bottom: keyboardHeight * tester.view.devicePixelRatio,
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text(longComment), findsOneWidget);
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Comment exceeds 1600 character limit'), findsOneWidget);
    expect(find.byType(CommentsBottomSheet), findsOneWidget);
    final snackbarBottom =
        tester
            .getBottomRight(find.text('Comment exceeds 1600 character limit'))
            .dy;
    final logicalHeight =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(snackbarBottom, lessThanOrEqualTo(logicalHeight - keyboardHeight));
    final semantics = tester.getSemantics(
      find.bySemanticsLabel('Comment exceeds 1600 character limit'),
    );
    expect(semantics.flagsCollection.isLiveRegion, isTrue);
    expect(tester.takeException(), isNull);
  });
}
