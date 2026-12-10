import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/data/models/user_profile.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/widgets/post_author_name.dart';
import 'package:veryfyd/features/post/repositories/post_author_badge_store.dart';

class _ProfileRepository extends Mock implements ProfileRepository {}

void main() {
  UserFullProfile viewer(bool badge) => UserFullProfile(
    id: 'viewer',
    profile: UserProfile(hasBadge: badge),
    workplaces: [],
    educationalBackgrounds: [],
    contactInformations: [],
  );
  const name = Text(
    'A very long profile name that exceeds the available line',
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  );

  test('Badge eligibility survives post JSON and defaults to false', () {
    final member = Profile.fromJson(const {'hasBadge': true});
    expect(Profile.fromJson(member.toJson()).hasBadge, isTrue);
    expect(member, isNot(Profile.fromJson(const {})));
    expect(Profile.fromJson(const {}).hasBadge, isFalse);
    final unknown = Profile.fromJson(const {});
    expect(unknown.hasBadgeInfo, isFalse);
    expect(Profile.fromJson(unknown.toJson()).hasBadgeInfo, isFalse);
    expect(Profile.fromJson(const {'hasBadge': 'true'}).hasBadge, isFalse);
  });

  testWidgets('Badge stays right of a long name within a narrow line', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 150,
            child: PostAuthorName(hasBadge: true, name: name),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    final badge = find.byType(Image);
    expect(tester.getSize(badge), const Size(40, 28));
    expect(tester.getRect(badge).right, lessThanOrEqualTo(150));
    expect(
      tester.getRect(badge).left,
      greaterThanOrEqualTo(tester.getRect(find.byType(Text)).right),
    );
  });

  testWidgets(
    'Badge tap opens a large preview instead of navigating to the author',
    (tester) async {
      var profileTaps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GestureDetector(
              onTap: () => profileTaps++,
              child: const SizedBox(
                width: 200,
                child: PostAuthorName(hasBadge: true, name: name),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(Image));
      await tester.pumpAndSettle();
      expect(profileTaps, 0);
      expect(find.byType(Dialog), findsOneWidget);
      final largeBadge = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(Image),
      );
      expect(tester.getSize(largeBadge).width, greaterThan(40));
      await tester.tap(find.byTooltip('Close badge preview'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      await tester.tap(find.text(name.data!));
      expect(profileTaps, 1);
    },
  );

  testWidgets('Preview fits a short landscape screen', (tester) async {
    tester.view.physicalSize = const Size(480, 240);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 200,
            child: PostAuthorName(hasBadge: true, name: name),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(Image));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('Close badge preview'), findsOneWidget);
  });

  testWidgets('Authors without the flag have no badge or preview action', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: PostAuthorName(hasBadge: false, name: name)),
    );
    expect(find.byType(Image), findsNothing);
    expect(find.byType(InkWell), findsNothing);
  });

  testWidgets('Own posts use loaded profile and react to badge changes', (
    tester,
  ) async {
    final user = UserProvider(profileRepository: _ProfileRepository());
    addTearDown(user.dispose);
    user.setUser(viewer(true));
    await tester.pumpWidget(
      ChangeNotifierProvider<UserProvider>.value(
        value: user,
        child: const MaterialApp(
          home: Scaffold(
            body: PostAuthorName(
              authorId: 'viewer',
              hasBadge: false,
              name: Text('Author'),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(Image), findsOneWidget);
    user.setUser(viewer(false));
    await tester.pump();
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('Own stale false profile also resolves current eligibility', (
    tester,
  ) async {
    final user = UserProvider(profileRepository: _ProfileRepository());
    final store = PostAuthorBadgeStore(loader: (_) async => {'viewer': true});
    addTearDown(user.dispose);
    addTearDown(store.dispose);
    user.setUser(viewer(false));
    await tester.pumpWidget(
      ChangeNotifierProvider<UserProvider>.value(
        value: user,
        child: MaterialApp(
          home: Scaffold(
            body: PostAuthorName(
              authorId: 'viewer',
              hasBadge: false,
              badgeStore: store,
              name: const Text('Author'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
  });
  testWidgets('Viewer badge cannot grant a badge to a different author', (
    tester,
  ) async {
    final user = UserProvider(profileRepository: _ProfileRepository());
    addTearDown(user.dispose);
    user.setUser(viewer(true));
    await tester.pumpWidget(
      ChangeNotifierProvider<UserProvider>.value(
        value: user,
        child: const MaterialApp(
          home: Scaffold(
            body: PostAuthorName(
              authorId: 'another-author',
              hasBadge: false,
              name: Text('Author'),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(Image), findsNothing);
  });

  testWidgets(
    'Missing and stale false flags resolve separately for every author',
    (tester) async {
      final store = PostAuthorBadgeStore(
        loader: (_) async => {'a': true, 'b': false},
      );
      addTearDown(store.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 200,
              child: Column(
                children: [
                  PostAuthorName(
                    authorId: 'a',
                    hasBadge: false,
                    badgeStore: store,
                    name: const Text('Author A'),
                  ),
                  PostAuthorName(
                    authorId: 'b',
                    hasBadge: null,
                    badgeStore: store,
                    name: const Text('Author B'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Author A'), findsOneWidget);
      expect(find.text('Author B'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      await tester.tap(find.byType(Image));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
    },
  );
}
