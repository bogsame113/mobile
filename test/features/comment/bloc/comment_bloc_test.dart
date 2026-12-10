import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/session_cleanup.dart';
import 'package:veryfyd/features/comment/bloc/comment_bloc.dart';
import 'package:veryfyd/features/comment/bloc/comment_event.dart';
import 'package:veryfyd/features/comment/bloc/comment_state.dart';
import 'package:veryfyd/features/comment/models/comment_model.dart';
import 'package:veryfyd/features/comment/repositories/comment_repository.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/widgets/post_card_overrides.dart';

class MockCommentRepository extends Mock implements CommentRepository {}

void main() {
  late MockCommentRepository mockRepository;

  setUp(() {
    mockRepository = MockCommentRepository();
  });

  group('CommentBloc - Comment Count Calculation', () {
    test('should calculate count as 0 for empty comments list', () async {
      final bloc = CommentBloc(commentRepository: mockRepository);
      when(
        () => mockRepository.getPostComments(any()),
      ).thenAnswer((_) async => []);

      bloc.add(const LoadPostCommentsEvent(postId: 'post1'));
      await Future.delayed(const Duration(milliseconds: 100));

      expect(
        bloc.state,
        isA<CommentLoadedState>().having((s) => s.comments.length, 'length', 0),
      );

      bloc.close();
    });

    test(
      'should calculate count correctly for comments with no replies',
      () async {
        final bloc = CommentBloc(commentRepository: mockRepository);
        final testComments = [
          _createComment('1', 'post1', replyCount: 0),
          _createComment('2', 'post1', replyCount: 0),
          _createComment('3', 'post1', replyCount: 0),
          _createComment('4', 'post1', replyCount: 0),
          _createComment('5', 'post1', replyCount: 0),
        ];

        when(
          () => mockRepository.getPostComments('post1'),
        ).thenAnswer((_) async => testComments);

        bloc.add(const LoadPostCommentsEvent(postId: 'post1'));
        await Future.delayed(const Duration(milliseconds: 100));

        expect(
          bloc.state,
          isA<CommentLoadedState>().having(
            (s) => s.comments.length,
            'length',
            5,
          ),
        );

        bloc.close();
      },
    );

    test(
      'should calculate count including replies (3 comments with mixed replies)',
      () async {
        final bloc = CommentBloc(commentRepository: mockRepository);
        final testComments = [
          _createComment('1', 'post1', replyCount: 0),
          _createComment('2', 'post1', replyCount: 2),
          _createComment('3', 'post1', replyCount: 1),
        ];

        when(
          () => mockRepository.getPostComments('post1'),
        ).thenAnswer((_) async => testComments);

        bloc.add(const LoadPostCommentsEvent(postId: 'post1'));
        await Future.delayed(const Duration(milliseconds: 100));

        // Expected total: 3 (top-level) + 0 + 2 + 1 (replies) = 6
        final state = bloc.state as CommentLoadedState;
        final totalCount =
            state.comments.length +
            state.comments.fold<int>(
              0,
              (sum, comment) => sum + comment.replyCount,
            );
        expect(totalCount, 6);

        bloc.close();
      },
    );

    test(
      'should calculate count correctly for 10 comments each with 2 replies',
      () async {
        final bloc = CommentBloc(commentRepository: mockRepository);
        final testComments = List.generate(
          10,
          (i) => _createComment('$i', 'post1', replyCount: 2),
        );

        when(
          () => mockRepository.getPostComments('post1'),
        ).thenAnswer((_) async => testComments);

        bloc.add(const LoadPostCommentsEvent(postId: 'post1'));
        await Future.delayed(const Duration(milliseconds: 100));

        // Expected total: 10 (top-level) + 10*2 (replies) = 30
        final state = bloc.state as CommentLoadedState;
        final totalCount =
            state.comments.length +
            state.comments.fold<int>(
              0,
              (sum, comment) => sum + comment.replyCount,
            );
        expect(totalCount, 30);

        bloc.close();
      },
    );
  });

  group('CommentBloc - State Emissions', () {
    blocTest<CommentBloc, CommentState>(
      'emits PostCommentCountUpdatedState and CommentInsertedState when adding a comment',
      build: () {
        final bloc = CommentBloc(commentRepository: mockRepository);
        when(
          () => mockRepository.addComment(
            postId: any(named: 'postId'),
            content: any(named: 'content'),
            imageFileId: any(named: 'imageFileId'),
          ),
        ).thenAnswer((_) async => _createComment('new1', 'post1'));
        return bloc;
      },
      act:
          (bloc) => bloc.add(
            const AddCommentEvent(postId: 'post1', content: 'Test comment'),
          ),
      expect:
          () => [
            isA<CommentSubmittingState>()
                .having((s) => s.postId, 'postId', 'post1')
                .having((s) => s.content, 'content', 'Test comment'),
            isA<PostCommentCountUpdatedState>().having(
              (s) => s.postId,
              'postId',
              'post1',
            ),
            isA<CommentSubmittedState>(),
            isA<CommentInsertedState>()
                .having((s) => s.index, 'index', 0)
                .having((s) => s.comment.id, 'comment.id', 'new1'),
            isA<CommentLoadedState>(),
          ],
    );

    blocTest<CommentBloc, CommentState>(
      'emits PostCommentCountUpdatedState when adding a reply',
      build: () {
        final bloc = CommentBloc(commentRepository: mockRepository);
        when(
          () => mockRepository.addComment(
            postId: any(named: 'postId'),
            content: any(named: 'content'),
            parentCommentId: any(named: 'parentCommentId'),
          ),
        ).thenAnswer((_) async => _createComment('reply1', 'post1'));
        when(() => mockRepository.getCommentDetails(any())).thenAnswer(
          (_) async => _createComment('parent1', 'post1', replyCount: 1),
        );
        return bloc;
      },
      act:
          (bloc) => bloc.add(
            const AddReplyEvent(
              postId: 'post1',
              parentCommentId: 'parent1',
              content: 'Reply',
            ),
          ),
      wait: const Duration(milliseconds: 500),
      expect:
          () => [
            isA<CommentSubmittingState>(),
            isA<CommentSubmittedState>(),
            isA<PostCommentCountUpdatedState>()
                .having((s) => s.postId, 'postId', 'post1')
                .having((s) => s.newCount, 'newCount', 2),
            isA<ReplyInsertedState>()
                .having((s) => s.parentCommentId, 'parentCommentId', 'parent1')
                .having((s) => s.index, 'index', 0),
            isA<CommentUpdatedState>().having(
              (s) => s.comment.id,
              'comment.id',
              'parent1',
            ),
            isA<CommentDetailsLoadedState>().having(
              (s) => s.comment.id,
              'comment.id',
              'parent1',
            ),
            isA<CommentLoadedState>().having(
              (s) => s.comments.length,
              'length',
              1,
            ),
          ],
    );

    blocTest<CommentBloc, CommentState>(
      'emits PostCommentCountUpdatedState and CommentRemovedState when deleting a comment',
      build: () {
        final bloc = CommentBloc(commentRepository: mockRepository);
        final testComments = [
          _createComment('1', 'post1', replyCount: 0),
          _createComment('2', 'post1', replyCount: 1),
        ];
        when(
          () => mockRepository.getPostComments('post1'),
        ).thenAnswer((_) async => testComments);
        when(
          () => mockRepository.deleteComment(any()),
        ).thenAnswer((_) async => {});
        return bloc;
      },
      seed: () {
        // Pre-load comments before deletion
        final testComments = [
          _createComment('1', 'post1', replyCount: 0),
          _createComment('2', 'post1', replyCount: 1),
        ];
        return CommentLoadedState(postId: 'post1', comments: testComments);
      },
      act: (bloc) {
        // Manually set the internal state to simulate loaded comments
        bloc.add(const LoadPostCommentsEvent(postId: 'post1'));
        return Future.delayed(
          const Duration(milliseconds: 100),
          () => bloc.add(
            const DeleteCommentEvent(commentId: '1', postId: 'post1'),
          ),
        );
      },
      skip: 2, // Skip initial load states
      expect:
          () => [
            isA<PostCommentCountUpdatedState>().having(
              (s) => s.postId,
              'postId',
              'post1',
            ),
            isA<CommentDeletedState>().having(
              (s) => s.commentId,
              'commentId',
              '1',
            ),
            isA<CommentRemovedState>()
                .having((s) => s.commentId, 'commentId', '1')
                .having((s) => s.index, 'index', 0),
            isA<CommentLoadedState>().having(
              (s) => s.comments.length,
              'length',
              1,
            ),
          ],
    );

    blocTest<CommentBloc, CommentState>(
      'emits ReplyInsertedState and CommentUpdatedState when adding a reply',
      build: () {
        final bloc = CommentBloc(commentRepository: mockRepository);
        when(
          () => mockRepository.addComment(
            postId: any(named: 'postId'),
            content: any(named: 'content'),
            parentCommentId: any(named: 'parentCommentId'),
          ),
        ).thenAnswer((_) async => _createComment('reply1', 'post1'));
        when(() => mockRepository.getCommentDetails(any())).thenAnswer(
          (_) async => _createComment('parent1', 'post1', replyCount: 1),
        );
        return bloc;
      },
      act:
          (bloc) => bloc.add(
            const AddReplyEvent(
              postId: 'post1',
              parentCommentId: 'parent1',
              content: 'Reply',
            ),
          ),
      wait: const Duration(milliseconds: 500),
      expect:
          () => [
            isA<CommentSubmittingState>(),
            isA<CommentSubmittedState>(),
            isA<PostCommentCountUpdatedState>()
                .having((s) => s.postId, 'postId', 'post1')
                .having((s) => s.newCount, 'newCount', 2),
            isA<ReplyInsertedState>()
                .having((s) => s.parentCommentId, 'parentCommentId', 'parent1')
                .having((s) => s.index, 'index', 0),
            isA<CommentUpdatedState>().having(
              (s) => s.comment.id,
              'comment.id',
              'parent1',
            ),
            isA<CommentDetailsLoadedState>().having(
              (s) => s.comment.id,
              'comment.id',
              'parent1',
            ),
            isA<CommentLoadedState>().having(
              (s) => s.comments.length,
              'length',
              1,
            ),
          ],
    );

    blocTest<CommentBloc, CommentState>(
      'updates the post count after reporting a comment thread',
      build: () {
        when(() => mockRepository.getPostComments('post1')).thenAnswer(
          (_) async => [
            _createComment('reported', 'post1', replyCount: 2),
            _createComment('visible', 'post1'),
          ],
        );
        return CommentBloc(commentRepository: mockRepository);
      },
      act: (bloc) async {
        bloc.add(const LoadPostCommentsEvent(postId: 'post1'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        bloc.add(
          const HideReportedCommentEvent(
            userId: 'thread-report-user',
            postId: 'post1',
            commentId: 'reported',
            removedCount: 3,
          ),
        );
      },
      skip: 2,
      expect:
          () => [
            isA<PostCommentCountUpdatedState>()
                .having((state) => state.postId, 'postId', 'post1')
                .having((state) => state.newCount, 'newCount', 1),
          ],
    );

    blocTest<CommentBloc, CommentState>(
      'decrements the post count when a reported reply is not expanded',
      build: () {
        when(() => mockRepository.getPostComments('post1')).thenAnswer(
          (_) async => [_createComment('parent', 'post1', replyCount: 2)],
        );
        return CommentBloc(commentRepository: mockRepository);
      },
      act: (bloc) async {
        bloc.add(const LoadPostCommentsEvent(postId: 'post1'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        bloc.add(
          const HideReportedCommentEvent(
            userId: 'reply-report-user',
            postId: 'post1',
            commentId: 'collapsed-reply',
          ),
        );
      },
      skip: 2,
      expect:
          () => [
            isA<PostCommentCountUpdatedState>().having(
              (state) => state.newCount,
              'newCount',
              2,
            ),
          ],
    );

    blocTest<CommentBloc, CommentState>(
      'uses the owning post count when another post loads before report success',
      build: () {
        when(() => mockRepository.getPostComments('post-a')).thenAnswer(
          (_) async => [
            _createComment('a1', 'post-a'),
            _createComment('a2', 'post-a'),
            _createComment('a3', 'post-a'),
          ],
        );
        when(() => mockRepository.getPostComments('post-b')).thenAnswer(
          (_) async => List<Comment>.generate(
            10,
            (index) => _createComment('b$index', 'post-b'),
          ),
        );
        return CommentBloc(commentRepository: mockRepository);
      },
      act: (bloc) async {
        bloc.add(const LoadPostCommentsEvent(postId: 'post-a'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        bloc.add(const LoadPostCommentsEvent(postId: 'post-b'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        bloc.add(
          const HideReportedCommentEvent(
            userId: 'cross-post-report-user',
            postId: 'post-a',
            commentId: 'a1',
          ),
        );
      },
      skip: 4,
      expect:
          () => [
            isA<PostCommentCountUpdatedState>()
                .having((state) => state.postId, 'postId', 'post-a')
                .having((state) => state.newCount, 'newCount', 2),
          ],
    );

    blocTest<CommentBloc, CommentState>(
      'mutates the owning post after another post becomes active',
      build: () {
        when(
          () => mockRepository.getPostComments('mutation-post-a'),
        ).thenAnswer((_) async => [_createComment('a1', 'mutation-post-a')]);
        when(
          () => mockRepository.getPostComments('mutation-post-b'),
        ).thenAnswer(
          (_) async => List<Comment>.generate(
            5,
            (index) => _createComment('b$index', 'mutation-post-b'),
          ),
        );
        when(
          () => mockRepository.addComment(
            postId: 'mutation-post-a',
            content: 'new comment',
            imageFileId: null,
            mentionedUserIds: null,
          ),
        ).thenAnswer((_) async => _createComment('a2', 'mutation-post-a'));
        return CommentBloc(commentRepository: mockRepository);
      },
      act: (bloc) async {
        bloc.add(const LoadPostCommentsEvent(postId: 'mutation-post-a'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        bloc.add(const LoadPostCommentsEvent(postId: 'mutation-post-b'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        bloc.add(
          const AddCommentEvent(
            postId: 'mutation-post-a',
            content: 'new comment',
          ),
        );
      },
      skip: 4,
      expect:
          () => [
            isA<CommentSubmittingState>(),
            isA<PostCommentCountUpdatedState>()
                .having((state) => state.postId, 'postId', 'mutation-post-a')
                .having((state) => state.newCount, 'newCount', 2),
            isA<CommentSubmittedState>(),
            isA<CommentInsertedState>(),
            isA<CommentLoadedState>()
                .having((state) => state.postId, 'postId', 'mutation-post-a')
                .having((state) => state.comments.length, 'length', 2),
          ],
    );

    blocTest<CommentBloc, CommentState>(
      'reacquires the owning post after an overlapping async mutation',
      build: () {
        final pendingAdd = Completer<Comment>();
        when(
          () => mockRepository.getPostComments('overlap-post-a'),
        ).thenAnswer((_) async => [_createComment('a1', 'overlap-post-a')]);
        when(() => mockRepository.getPostComments('overlap-post-b')).thenAnswer(
          (_) async => List<Comment>.generate(
            5,
            (index) => _createComment('b$index', 'overlap-post-b'),
          ),
        );
        when(
          () => mockRepository.addComment(
            postId: 'overlap-post-a',
            content: 'pending comment',
            imageFileId: null,
            mentionedUserIds: null,
          ),
        ).thenAnswer((_) => pendingAdd.future);
        final bloc = CommentBloc(commentRepository: mockRepository);
        Future<void>.delayed(const Duration(milliseconds: 250), () {
          pendingAdd.complete(_createComment('a2', 'overlap-post-a'));
        });
        return bloc;
      },
      act: (bloc) async {
        bloc.add(const LoadPostCommentsEvent(postId: 'overlap-post-a'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
        bloc.add(
          const AddCommentEvent(
            postId: 'overlap-post-a',
            content: 'pending comment',
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        bloc.add(const LoadPostCommentsEvent(postId: 'overlap-post-b'));
      },
      wait: const Duration(milliseconds: 400),
      skip: 5,
      expect:
          () => [
            isA<PostCommentCountUpdatedState>()
                .having((state) => state.postId, 'postId', 'overlap-post-a')
                .having((state) => state.newCount, 'newCount', 2),
            isA<CommentSubmittedState>(),
            isA<CommentInsertedState>(),
            isA<CommentLoadedState>()
                .having((state) => state.postId, 'postId', 'overlap-post-a')
                .having((state) => state.comments.length, 'length', 2),
          ],
    );
  });

  group('CommentBloc - the count is kept for the cards of the post', () {
    // A card of the post that is not mounted when the count changes shows it
    // when it is: PostCardOverrides holds the count as the server has it.
    setUp(PostCardOverrides.clear);
    tearDown(PostCardOverrides.clear);

    void loads(String postId, List<Comment> comments) {
      when(
        () => mockRepository.getPostComments(postId),
      ).thenAnswer((_) async => comments);
    }

    Future<void> loaded(CommentBloc bloc, String postId) async {
      bloc.add(LoadPostCommentsEvent(postId: postId));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }

    blocTest<CommentBloc, CommentState>(
      'a comment added',
      build: () {
        loads('kept-add', [
          _createComment('c1', 'kept-add'),
          _createComment('c2', 'kept-add', replyCount: 1),
        ]);
        when(
          () => mockRepository.addComment(
            postId: 'kept-add',
            content: 'hi',
            imageFileId: null,
            mentionedUserIds: null,
          ),
        ).thenAnswer((_) async => _createComment('c3', 'kept-add'));
        return CommentBloc(commentRepository: mockRepository);
      },
      act: (bloc) async {
        await loaded(bloc, 'kept-add');
        bloc.add(const AddCommentEvent(postId: 'kept-add', content: 'hi'));
      },
      wait: const Duration(milliseconds: 100),
      verify: (_) => expect(PostCardOverrides.commentsCount('kept-add'), 4),
    );

    blocTest<CommentBloc, CommentState>(
      'a reply added',
      build: () {
        when(
          () => mockRepository.addComment(
            postId: 'kept-reply',
            content: 're',
            parentCommentId: 'parent1',
            mentionedUserIds: null,
          ),
        ).thenAnswer((_) async => _createComment('reply1', 'kept-reply'));
        when(() => mockRepository.getCommentDetails('parent1')).thenAnswer(
          (_) async => _createComment('parent1', 'kept-reply', replyCount: 1),
        );
        return CommentBloc(commentRepository: mockRepository);
      },
      act:
          (bloc) => bloc.add(
            const AddReplyEvent(
              postId: 'kept-reply',
              parentCommentId: 'parent1',
              content: 're',
            ),
          ),
      wait: const Duration(milliseconds: 500),
      verify: (_) => expect(PostCardOverrides.commentsCount('kept-reply'), 2),
    );

    blocTest<CommentBloc, CommentState>(
      'a comment deleted',
      build: () {
        loads('kept-delete', [
          _createComment('c1', 'kept-delete'),
          _createComment('c2', 'kept-delete', replyCount: 2),
        ]);
        when(
          () => mockRepository.deleteComment('c1'),
        ).thenAnswer((_) async => {});
        return CommentBloc(commentRepository: mockRepository);
      },
      act: (bloc) async {
        await loaded(bloc, 'kept-delete');
        bloc.add(
          const DeleteCommentEvent(commentId: 'c1', postId: 'kept-delete'),
        );
      },
      wait: const Duration(milliseconds: 100),
      verify:
          (_) => expect(PostCardOverrides.commentsCount('kept-delete'), 3),
    );

    blocTest<CommentBloc, CommentState>(
      'a reply deleted',
      build: () {
        loads('kept-delete-reply', [
          _createComment(
            'parent',
            'kept-delete-reply',
            replyCount: 2,
          ).copyWith(
            replies: [
              _createComment('r1', 'kept-delete-reply'),
              _createComment('r2', 'kept-delete-reply'),
            ],
          ),
        ]);
        when(
          () => mockRepository.deleteComment('r1'),
        ).thenAnswer((_) async => {});
        return CommentBloc(commentRepository: mockRepository);
      },
      act: (bloc) async {
        await loaded(bloc, 'kept-delete-reply');
        bloc.add(
          const DeleteCommentEvent(
            commentId: 'r1',
            postId: 'kept-delete-reply',
          ),
        );
      },
      wait: const Duration(milliseconds: 100),
      verify:
          (_) => expect(
            PostCardOverrides.commentsCount('kept-delete-reply'),
            2,
          ),
    );

    blocTest<CommentBloc, CommentState>(
      'a comment hidden: the count of the server is kept, the viewer one sent',
      build: () {
        loads('kept-hide', [
          _createComment('c1', 'kept-hide'),
          _createComment('c2', 'kept-hide'),
          _createComment('c3', 'kept-hide'),
        ]);
        return CommentBloc(commentRepository: mockRepository);
      },
      act: (bloc) async {
        await loaded(bloc, 'kept-hide');
        bloc.add(
          const HideReportedCommentEvent(
            userId: 'kept-hide-user',
            postId: 'kept-hide',
            commentId: 'c1',
          ),
        );
      },
      skip: 2,
      expect:
          () => [
            isA<PostCommentCountUpdatedState>()
                .having((state) => state.newCount, 'newCount', 2)
                .having((state) => state.userId, 'userId', 'kept-hide-user'),
          ],
      verify: (_) => expect(PostCardOverrides.commentsCount('kept-hide'), 3),
    );

    blocTest<CommentBloc, CommentState>(
      'a count that comes after the session ended is not kept',
      build: () {
        final answer = Completer<Comment>();
        when(
          () => mockRepository.addComment(
            postId: 'kept-late',
            content: 'late',
            imageFileId: null,
            mentionedUserIds: null,
          ),
        ).thenAnswer((_) => answer.future);
        Future<void>.delayed(const Duration(milliseconds: 100), () {
          // The user signed out while the comment was on its way.
          SessionCleanup.run();
          answer.complete(_createComment('c1', 'kept-late'));
        });
        return CommentBloc(commentRepository: mockRepository);
      },
      act:
          (bloc) => bloc.add(
            const AddCommentEvent(postId: 'kept-late', content: 'late'),
          ),
      wait: const Duration(milliseconds: 300),
      verify: (_) => expect(PostCardOverrides.length, 0),
    );
  });

  group('CommentBloc - Granular State Tests', () {
    test('CommentInsertedState should have correct props', () {
      final comment = _createComment('1', 'post1');
      final state = CommentInsertedState(comment: comment, index: 0);

      expect(state.comment, equals(comment));
      expect(state.index, equals(0));
      expect(state.props, equals([comment, 0]));
    });

    test('CommentRemovedState should have correct props', () {
      final state = const CommentRemovedState(commentId: '1', index: 2);

      expect(state.commentId, equals('1'));
      expect(state.index, equals(2));
      expect(state.props, equals(['1', 2]));
    });

    test('ReplyInsertedState should have correct props', () {
      final reply = _createComment('reply1', 'post1');
      final state = ReplyInsertedState(
        reply: reply,
        parentCommentId: 'parent1',
        index: 0,
      );

      expect(state.reply, equals(reply));
      expect(state.parentCommentId, equals('parent1'));
      expect(state.index, equals(0));
      expect(state.props, equals([reply, 'parent1', 0]));
    });

    test('CommentUpdatedState should have correct props', () {
      final comment = _createComment('1', 'post1', replyCount: 5);
      final state = CommentUpdatedState(comment: comment);

      expect(state.comment, equals(comment));
      expect(state.props, equals([comment]));
    });
  });
}

/// Helper function to create test comments
Comment _createComment(String id, String postId, {int replyCount = 0}) {
  return Comment(
    id: id,
    content: 'Test comment $id',
    createdAt: DateTime.now(),
    postId: postId,
    author: Author(
      id: 'author1',
      firstName: 'Test',
      lastName: 'User',
      email: 'test@example.com',
      profile: Profile(
        id: 'profile1',
        userName: 'testuser',
        profilePic: '',
        aboutMe: '',
        gender: 'Male',
        birthdate: DateTime(1990, 1, 1),
      ),
      educationalBackground: const [],
      contactInformation: const [],
      workplace: const [],
    ),
    replyCount: replyCount,
  );
}
