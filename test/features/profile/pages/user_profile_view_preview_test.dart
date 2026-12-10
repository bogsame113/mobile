import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/data/models/user_profile.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/profile/models/profile_preview.dart';
import 'package:veryfyd/features/profile/models/profile_visibility.dart';
import 'package:veryfyd/features/profile/pages/user_profile_view.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';

class MockProfileRepository extends Mock implements ProfileRepository {}

UserFullProfile _profile({
  required String firstName,
  required String lastName,
  bool isPrivateProfile = false,
  String? email,
  String? aboutMe,
}) {
  return UserFullProfile(
    id: 'owner-id',
    firstName: firstName,
    lastName: lastName,
    email: email,
    profile: UserProfile(userName: 'owner', aboutMe: aboutMe),
    workplaces: [],
    educationalBackgrounds: [],
    contactInformations: [],
    isPrivateProfile: isPrivateProfile,
  );
}

Future<void> _pumpPreviewRoute(
  WidgetTester tester, {
  required ProfileRepository repository,
  required ProfilePreviewAudience audience,
}) async {
  final userProvider = UserProvider(profileRepository: repository)..setUser(
    _profile(
      firstName: 'Cached',
      lastName: 'Owner',
      email: 'cached-owner@example.com',
      aboutMe: 'Cached private owner profile',
    ),
  );

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: userProvider),
        ChangeNotifierProvider.value(value: ThemeService.instance),
      ],
      child: MaterialApp(
        home: Builder(
          builder:
              (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder:
                              (_) => UserProfileViewPage(
                                userId: 'owner-id',
                                previewAudience: audience,
                                profileRepository: repository,
                              ),
                        ),
                      );
                    },
                    child: const Text('Open preview'),
                  ),
                ),
              ),
        ),
      ),
    ),
  );

  await tester.tap(find.text('Open preview'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'renders only the server full projection without protected resources',
    (tester) async {
      final repository = MockProfileRepository();
      when(
        () => repository.getProfilePreview(ProfilePreviewAudience.friend),
      ).thenAnswer(
        (_) async => ProfilePreview(
          audience: ProfilePreviewAudience.friend,
          effectiveVisibility: ProfileVisibility.friendsOnly,
          profile: _profile(
            firstName: 'Projected',
            lastName: 'Friend',
            email: 'owner-only@example.com',
            aboutMe: 'Friend-safe profile projection',
          ),
        ),
      );

      await _pumpPreviewRoute(
        tester,
        repository: repository,
        audience: ProfilePreviewAudience.friend,
      );

      expect(find.text('Viewing as Friend'), findsOneWidget);
      expect(find.text('Projected Friend'), findsOneWidget);
      expect(find.text('Friend-safe profile projection'), findsOneWidget);
      expect(find.text('Cached Owner'), findsNothing);
      expect(find.text('Cached private owner profile'), findsNothing);
      expect(find.text('Email Address'), findsNothing);
      expect(find.text('owner-only@example.com'), findsNothing);
      expect(find.text('Edit'), findsNothing);
      expect(find.text('Connect'), findsNothing);
      expect(find.text('Report User'), findsNothing);
      expect(find.text('Posts'), findsNothing);
      expect(find.text('Media'), findsNothing);
      expect(find.text('Shared'), findsNothing);
    },
  );

  testWidgets(
    'renders a generic locked projection and exits by popping the route',
    (tester) async {
      final repository = MockProfileRepository();
      when(
        () => repository.getProfilePreview(ProfilePreviewAudience.public),
      ).thenAnswer(
        (_) async => ProfilePreview(
          audience: ProfilePreviewAudience.public,
          effectiveVisibility: ProfileVisibility.private,
          profile: _profile(
            firstName: 'Projected',
            lastName: 'Locked',
            isPrivateProfile: true,
          ),
        ),
      );

      await _pumpPreviewRoute(
        tester,
        repository: repository,
        audience: ProfilePreviewAudience.public,
      );

      expect(find.text('Viewing as Public'), findsOneWidget);
      expect(find.text('Profile is private'), findsOneWidget);
      expect(
        find.text('This profile is not available for the selected audience.'),
        findsOneWidget,
      );
      expect(find.textContaining('Minor profiles stay private'), findsNothing);
      expect(find.text('Cached Owner'), findsNothing);

      await tester.tap(find.text('Exit preview'));
      await tester.pumpAndSettle();

      expect(find.text('Open preview'), findsOneWidget);
      expect(find.text('Viewing as Public'), findsNothing);
    },
  );

  testWidgets(
    'renders a friend preview as locked when the server projects Private',
    (tester) async {
      final repository = MockProfileRepository();
      when(
        () => repository.getProfilePreview(ProfilePreviewAudience.friend),
      ).thenAnswer(
        (_) async => ProfilePreview(
          audience: ProfilePreviewAudience.friend,
          effectiveVisibility: ProfileVisibility.private,
          profile: _profile(
            firstName: 'Projected',
            lastName: 'Locked',
            isPrivateProfile: true,
            email: 'owner-only@example.com',
            aboutMe: 'Owner-only private profile data',
          ),
        ),
      );

      await _pumpPreviewRoute(
        tester,
        repository: repository,
        audience: ProfilePreviewAudience.friend,
      );

      expect(find.text('Viewing as Friend'), findsOneWidget);
      expect(find.text('Profile is private'), findsOneWidget);
      expect(
        find.text('This profile is not available for the selected audience.'),
        findsOneWidget,
      );
      expect(find.text('Projected Locked'), findsNothing);
      expect(find.text('Owner-only private profile data'), findsNothing);
      expect(find.text('Email Address'), findsNothing);
      expect(find.text('owner-only@example.com'), findsNothing);
      expect(find.text('Posts'), findsNothing);
      expect(find.text('Media'), findsNothing);
      expect(find.text('Shared'), findsNothing);
    },
  );

  testWidgets(
    'shows a fail-safe error without falling back to the cached owner',
    (tester) async {
      final repository = MockProfileRepository();
      when(
        () => repository.getProfilePreview(ProfilePreviewAudience.public),
      ).thenThrow(Exception('preview unavailable'));

      await _pumpPreviewRoute(
        tester,
        repository: repository,
        audience: ProfilePreviewAudience.public,
      );

      expect(
        find.text('Unable to load profile preview. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('Exit preview'), findsOneWidget);
      expect(find.text('Cached Owner'), findsNothing);
      expect(find.text('Cached private owner profile'), findsNothing);
      expect(find.text('Retry'), findsNothing);
    },
  );
}
