import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/models/post_privacy.dart';
import 'package:veryfyd/features/post/widgets/embedded_shared_post_card.dart';

SharedPost _makeSharedPost({
  String id = 'post-123',
  String content = 'Hello',
  List<String> images = const [],
  bool useNickname = false,
}) {
  return SharedPost(
    id: id,
    title: '',
    content: content,
    publishedAt: DateTime(2026, 1, 1),
    totalPostReactions: 0,
    like: 0,
    love: 0,
    funny: 0,
    sad: 0,
    commentsCount: 0,
    shareCount: 0,
    tags: const [],
    images: images,
    privacy: PostPrivacy.public,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: null,
    author: Author(
      id: 'author-1',
      firstName: 'Jane',
      lastName: 'Doe',
      email: 'jane@example.com',
      profile: Profile(
        id: 'profile-1',
        userName: 'janedoe',
        useNickname: useNickname,
        profilePic: '',
        aboutMe: '',
        gender: '',
        birthdate: DateTime(2000, 1, 1),
      ),
      educationalBackground: const [],
      contactInformation: const [],
      workplace: const [],
    ),
  );
}

SharedPost _makeDeletedSharedPost() {
  return SharedPost(
    id: '',
    title: '',
    content: '',
    publishedAt: DateTime(2026, 1, 1),
    totalPostReactions: 0,
    like: 0,
    love: 0,
    funny: 0,
    sad: 0,
    commentsCount: 0,
    shareCount: 0,
    tags: const [],
    images: const [],
    privacy: PostPrivacy.public,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: null,
    author: Author(
      id: '',
      firstName: '',
      lastName: '',
      email: '',
      profile: Profile(
        id: '',
        userName: '',
        profilePic: '',
        aboutMe: '',
        gender: '',
        birthdate: DateTime(2000, 1, 1),
      ),
      educationalBackground: const [],
      contactInformation: const [],
      workplace: const [],
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final getIt = GetIt.instance;
    if (!getIt.isRegistered<ApiClient>()) {
      getIt.registerLazySingleton<ApiClient>(() => ApiClient());
    }
  });

  tearDown(() {
    GetIt.instance.reset();
  });

  group('EmbeddedSharedPostCard', () {
    testWidgets('shared post uses nickname and eye reveals real author', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EmbeddedSharedPostCard(
              sharedPost: _makeSharedPost(useNickname: true),
              onTap: () {},
            ),
          ),
        ),
      );
      expect(find.text('@janedoe'), findsOneWidget);
      expect(find.text('Jane Doe'), findsNothing);
      await tester.tap(find.byTooltip('Show real name'));
      await tester.pumpAndSettle();
      expect(find.text('Jane Doe'), findsOneWidget);
      expect(find.text('@janedoe'), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.byTooltip('Show nickname'));
      await tester.pumpAndSettle();
      expect(find.text('@janedoe'), findsOneWidget);
      expect(find.text('Jane Doe'), findsNothing);
    });
    testWidgets('tapping available shared post triggers onTap', (tester) async {
      var tapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EmbeddedSharedPostCard(
              sharedPost: _makeSharedPost(),
              onTap: () => tapped = true,
            ),
          ),
        ),
      );

      // Tap the card area — the author name text is a reliable anchor
      await tester.tap(find.text('Jane Doe'));
      expect(tapped, isTrue);
    });

    testWidgets('tapping shared post preview with media triggers onTap', (
      tester,
    ) async {
      var tapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EmbeddedSharedPostCard(
              sharedPost: _makeSharedPost(images: const ['image-1']),
              onTap: () => tapped = true,
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.tapAt(tester.getCenter(find.byType(EmbeddedSharedPostCard)));

      expect(tapped, isTrue);
    });

    testWidgets(
      'unavailable (null) shared post does not render GestureDetector',
      (tester) async {
        var tapped = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: EmbeddedSharedPostCard(
                sharedPost: null,
                onTap: () => tapped = true,
              ),
            ),
          ),
        );

        expect(find.text('This post is no longer available'), findsOneWidget);
        await tester.tap(find.text('This post is no longer available'));
        expect(tapped, isFalse);
      },
    );

    testWidgets('deleted shared post shows fallback and is not tappable', (
      tester,
    ) async {
      var tapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EmbeddedSharedPostCard(
              sharedPost: _makeDeletedSharedPost(),
              onTap: () => tapped = true,
            ),
          ),
        ),
      );

      expect(find.text('This post is no longer available'), findsOneWidget);
      await tester.tap(find.text('This post is no longer available'));
      expect(tapped, isFalse);
    });

    testWidgets('no onTap provided does not wrap card in GestureDetector', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EmbeddedSharedPostCard(sharedPost: _makeSharedPost()),
          ),
        ),
      );

      // Widget renders without GestureDetector when onTap is null
      expect(find.byType(GestureDetector), findsNothing);
    });
  });
}
