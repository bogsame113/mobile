import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/data/models/auth_models.dart';
import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/data/models/user_profile.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/data/repositories/auth_repository.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/features/profile/models/profile_visibility.dart';
import 'package:veryfyd/features/profile/pages/update_profile.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';

class MockProfileRepository extends Mock implements ProfileRepository {}

class MockAuthRepository extends Mock implements AuthRepository {}

class TestAuthBloc extends AuthBloc {
  TestAuthBloc(AuthState state) : super(authRepository: MockAuthRepository()) {
    emit(state);
  }
}

void main() {
  setUpAll(() {
    registerFallbackValue(UserProfile());
  });

  UserProvider createUserProvider(
    MockProfileRepository repository,
    UserProfile profile, {
    ProfileVisibility? effectiveProfileVisibility,
  }) {
    final provider = UserProvider(profileRepository: repository);
    provider.setUser(
      UserFullProfile(
        profile: profile,
        workplaces: [],
        educationalBackgrounds: [],
        contactInformations: [],
        effectiveProfileVisibility:
            effectiveProfileVisibility ??
            profile.profileVisibility ??
            ProfileVisibility.public,
      ),
    );
    return provider;
  }

  Future<void> pumpEditProfile(
    WidgetTester tester, {
    required UserProvider userProvider,
    required AuthState authState,
  }) async {
    final authBloc = TestAuthBloc(authState);
    addTearDown(authBloc.close);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: userProvider,
        child: BlocProvider<AuthBloc>.value(
          value: authBloc,
          child: MaterialApp(
            home: Builder(
              builder:
                  (context) => Scaffold(
                    body: Center(
                      child: ElevatedButton(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const UpdateProfilePage(),
                            ),
                          );
                        },
                        child: const Text('Open edit profile'),
                      ),
                    ),
                  ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open edit profile'));
    await tester.pumpAndSettle();
  }

  Finder radioFor(ProfileVisibility visibility) {
    return find.byWidgetPredicate(
      (widget) =>
          widget is RadioListTile<ProfileVisibility> && widget.value == visibility,
    );
  }

  testWidgets('enables visibility only for capable authenticated levels', (tester) async {
    final repository = MockProfileRepository();
    final provider = createUserProvider(
      repository,
      UserProfile(
        userName: 'joy',
        gender: 1,
        profileVisibility: ProfileVisibility.friendsOnly,
      ),
    );

    await pumpEditProfile(
      tester,
      userProvider: provider,
      authState: const AuthAuthenticatedState(
        userLevel: 2,
        capabilities: AuthCapabilities(canEditPublicProfile: true),
      ),
    );

    expect(tester.widget<RadioListTile<ProfileVisibility>>(radioFor(ProfileVisibility.private)).enabled, isTrue);
    expect(
      tester
          .widget<RadioListTile<ProfileVisibility>>(
            radioFor(ProfileVisibility.friendsOnly),
          )
          .selected,
      isTrue,
    );
    expect(find.text('Managed by your account level'), findsNothing);

    await pumpEditProfile(
      tester,
      userProvider: provider,
      authState: const AuthAuthenticatedState(
        userLevel: 2,
        capabilities: AuthCapabilities(canEditPublicProfile: false),
      ),
    );

    expect(tester.widget<RadioListTile<ProfileVisibility>>(radioFor(ProfileVisibility.private)).enabled, isFalse);
    expect(find.text('Managed by your account level'), findsNothing);
  });

  for (final userLevel in [0, 1]) {
    testWidgets('level $userLevel managed accounts show effective Private', (tester) async {
      final repository = MockProfileRepository();
      final provider = createUserProvider(
        repository,
        UserProfile(
          userName: 'joy',
          gender: 1,
          profileVisibility: ProfileVisibility.public,
        ),
        effectiveProfileVisibility: ProfileVisibility.private,
      );

      await pumpEditProfile(
        tester,
        userProvider: provider,
        authState: AuthAuthenticatedState(
          userLevel: userLevel,
          capabilities: const AuthCapabilities(canEditPublicProfile: false),
        ),
      );

      expect(find.text('Managed by your account level'), findsOneWidget);
      expect(
        tester
            .widget<RadioListTile<ProfileVisibility>>(
              radioFor(ProfileVisibility.private),
            )
            .selected,
        isTrue,
      );
      expect(
        tester
            .widget<RadioListTile<ProfileVisibility>>(
              radioFor(ProfileVisibility.public),
            )
            .selected,
        isFalse,
      );
    });
  }

  testWidgets('omits visibility for managed accounts and preserves the failed save route', (
    tester,
  ) async {
    final repository = MockProfileRepository();
    final cachedProfile = UserProfile(
      userName: 'joy',
      gender: 1,
      profileVisibility: ProfileVisibility.private,
    );
    final provider = createUserProvider(repository, cachedProfile);
    when(() => repository.updateProfile(any())).thenAnswer((_) async => false);

    await pumpEditProfile(
      tester,
      userProvider: provider,
      authState: const AuthAuthenticatedState(
        userLevel: 1,
        capabilities: AuthCapabilities(canEditPublicProfile: true),
      ),
    );

    expect(find.text('Managed by your account level'), findsOneWidget);
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pump();

    final submitted = verify(() => repository.updateProfile(captureAny())).captured.single as UserProfile;
    expect(submitted.profileVisibility, isNull);
    expect(provider.user.profile, same(cachedProfile));
    expect(find.byType(UpdateProfilePage), findsOneWidget);
    expect(find.text('Unable to save profile visibility. Please try again.'), findsOneWidget);
  });

  testWidgets('level 0 accounts keep visibility managed and omit it from saves', (tester) async {
    final repository = MockProfileRepository();
    final provider = createUserProvider(
      repository,
      UserProfile(
        userName: 'joy',
        gender: 1,
        profileVisibility: ProfileVisibility.private,
      ),
    );
    when(() => repository.updateProfile(any())).thenAnswer((_) async => false);

    await pumpEditProfile(
      tester,
      userProvider: provider,
      authState: const AuthAuthenticatedState(
        userLevel: 0,
        capabilities: AuthCapabilities(canEditPublicProfile: true),
      ),
    );

    expect(find.text('Managed by your account level'), findsOneWidget);
    expect(
      tester.widget<RadioListTile<ProfileVisibility>>(radioFor(ProfileVisibility.private)).enabled,
      isFalse,
    );

    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pump();

    final submitted = verify(() => repository.updateProfile(captureAny())).captured.single as UserProfile;
    expect(submitted.profileVisibility, isNull);
  });

  testWidgets('sends a detached selected profile and preserves page and cache on false save', (
    tester,
  ) async {
    final repository = MockProfileRepository();
    final cachedProfile = UserProfile(
      userName: 'joy',
      gender: 1,
      profileVisibility: ProfileVisibility.public,
    );
    final provider = createUserProvider(repository, cachedProfile);
    final result = Completer<bool>();
    when(() => repository.updateProfile(any())).thenAnswer((_) => result.future);

    await pumpEditProfile(
      tester,
      userProvider: provider,
      authState: const AuthAuthenticatedState(
        userLevel: 2,
        capabilities: AuthCapabilities(canEditPublicProfile: true),
      ),
    );

    await tester.ensureVisible(find.text('Private'));
    await tester.tap(find.text('Private'));
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pump();

    final submitted = verify(() => repository.updateProfile(captureAny())).captured.single as UserProfile;
    expect(submitted, isNot(same(cachedProfile)));
    expect(submitted.profileVisibility, ProfileVisibility.private);
    expect(provider.user.profile, same(cachedProfile));

    result.complete(false);
    await tester.pump();

    expect(find.byType(UpdateProfilePage), findsOneWidget);
    expect(provider.user.profile, same(cachedProfile));
    expect(find.text('Unable to save profile visibility. Please try again.'), findsOneWidget);
  });

  testWidgets('level 4 can still edit profile visibility when the token payload is stale', (
    tester,
  ) async {
    final repository = MockProfileRepository();
    final provider = createUserProvider(
      repository,
      UserProfile(
        userName: 'joy',
        gender: 1,
        profileVisibility: ProfileVisibility.public,
      ),
    );
    final validation = TokenValidationResponse.fromJson(const {
      'isValid': true,
      'user_level': 4,
      'capabilities': {'can_edit_public_profile': false},
    });

    await pumpEditProfile(
      tester,
      userProvider: provider,
      authState: AuthAuthenticatedState(
        userLevel: 4,
        capabilities: validation.capabilities,
      ),
    );

    await tester.ensureVisible(find.text('Private'));
    await tester.tap(find.text('Private'));
    await tester.pump();

    expect(
      tester.widget<RadioListTile<ProfileVisibility>>(radioFor(ProfileVisibility.private)).selected,
      isTrue,
    );
  });

  testWidgets('preserves page and cache when profile save throws', (tester) async {
    final repository = MockProfileRepository();
    final cachedProfile = UserProfile(
      userName: 'joy',
      gender: 1,
      profileVisibility: ProfileVisibility.public,
    );
    final provider = createUserProvider(repository, cachedProfile);
    when(() => repository.updateProfile(any())).thenThrow(Exception('network failed'));

    await pumpEditProfile(
      tester,
      userProvider: provider,
      authState: const AuthAuthenticatedState(
        userLevel: 2,
        capabilities: AuthCapabilities(canEditPublicProfile: true),
      ),
    );

    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pump();

    expect(find.byType(UpdateProfilePage), findsOneWidget);
    expect(provider.user.profile, same(cachedProfile));
    expect(find.text('Unable to save profile visibility. Please try again.'), findsOneWidget);
  });

  testWidgets('pops and shows the success snackbar after a successful profile save', (tester) async {
    final repository = MockProfileRepository();
    final provider = createUserProvider(
      repository,
      UserProfile(userName: 'joy', gender: 1, profileVisibility: ProfileVisibility.public),
    );
    when(() => repository.updateProfile(any())).thenAnswer((_) async => true);

    await pumpEditProfile(
      tester,
      userProvider: provider,
      authState: const AuthAuthenticatedState(
        userLevel: 2,
        capabilities: AuthCapabilities(canEditPublicProfile: true),
      ),
    );

    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(UpdateProfilePage), findsNothing);
    expect(find.text('Profile updated successfully!'), findsOneWidget);
  });
}
