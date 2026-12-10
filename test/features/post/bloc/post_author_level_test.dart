import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
import 'package:veryfyd/features/post/bloc/post_state.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/models/post_privacy.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';

class _PostRepository extends Mock implements PostRepository {}

Post _post({int? authorLevel}) {
  // A response that carried no userLevel: Author.fromJson falls back to the
  // top (level 6) border, which is what showed 5 stars on a new post.
  final author = Author.fromJson({
    'id': 'me',
    'firstName': 'Dindo',
    'lastName': 'Reyes',
    'email': 'me@example.com',
    if (authorLevel != null) 'userLevel': authorLevel,
  });
  return Post(
    id: 'p1',
    title: 'Post',
    content: 'content',
    publishedAt: DateTime(2026, 3, 10, 8),
    totalPostReactions: 0,
    like: 0,
    love: 0,
    funny: 0,
    sad: 0,
    commentsCount: 0,
    tags: const [],
    images: const [],
    privacy: PostPrivacy.public,
    createdAt: DateTime(2026, 3, 10, 8),
    author: author,
    reactionCount: 0,
    shareCount: 0,
    viewCount: 0,
  );
}

void main() {
  group('Post.withAuthorUserLevel', () {
    test('a response without a level shows the top border before the fix', () {
      expect(_post().author.userLevel, 6);
    });

    test('replaces the missing level with the signed-in level', () {
      final fixed = _post().withAuthorUserLevel(2);

      expect(fixed.author.userLevel, 2);
      expect(fixed.author.id, 'me');
      expect(fixed.id, 'p1');
    });

    test('level above 5 keeps the top border level', () {
      expect(_post().withAuthorUserLevel(6).author.userLevel, 6);
    });

    test('a minor (level 0) gets no border', () {
      expect(_post().withAuthorUserLevel(0).author.userLevel, isNull);
    });

    test('an unknown level leaves the post untouched', () {
      final post = _post(authorLevel: 3);

      expect(identical(post.withAuthorUserLevel(null), post), isTrue);
    });
  });

  group('InsertCreatedPostEvent', () {
    late _PostRepository repo;

    setUp(() {
      repo = _PostRepository();
    });

    blocTest<PostBloc, PostState>(
      'inserts the new post with the signed-in author level',
      build: () => PostBloc(
        postRepository: repo,
      ),
      act:
          (bloc) => bloc.add(
            InsertCreatedPostEvent(post: _post(), authorUserLevel: 2),
          ),
      verify: (bloc) {
        final state = bloc.state;
        expect(state, isA<PostLoadedState>());
        final posts = (state as PostLoadedState).posts;
        expect(posts.single.id, 'p1');
        expect(posts.single.author.userLevel, 2);
      },
    );
  });
}
