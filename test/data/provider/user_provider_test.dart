import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/data/models/user_education_background.dart';
import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/data/models/user_profile.dart';
import 'package:veryfyd/data/models/user_workplace.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/profile/models/profile_visibility.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';

class MockProfileRepository extends Mock implements ProfileRepository {}

void main() {
  late MockProfileRepository repository;
  late UserProvider provider;
  late UserProfile cachedProfile;

  setUpAll(() {
    registerFallbackValue(UserProfile());
    registerFallbackValue(
      UserEducationBackground(
        degree: '',
        schoolName: '',
        timeFrom: '',
        timeTo: '',
        isGraduated: false,
      ),
    );
    registerFallbackValue(UserWorkplace());
  });

  setUp(() {
    repository = MockProfileRepository();
    provider = UserProvider(profileRepository: repository);
    cachedProfile = UserProfile(
      userName: 'before',
      profileVisibility: ProfileVisibility.public,
    );
    provider.setUser(
      UserFullProfile(
        profile: cachedProfile,
        workplaces: [],
        educationalBackgrounds: [],
        contactInformations: [],
      ),
    );
  });

  test('does not replace cached profile before server success', () async {
    final result = Completer<bool>();
    when(
      () => repository.updateProfile(any()),
    ).thenAnswer((_) => result.future);
    final candidate = cachedProfile.copyWith(
      profileVisibility: ProfileVisibility.private,
    );

    final save = provider.updateUserProfile(candidate);
    candidate.profileVisibility = ProfileVisibility.public;

    expect(provider.user.profile, same(cachedProfile));
    expect(provider.user.profile?.profileVisibility, ProfileVisibility.public);

    result.complete(true);
    expect(await save, isTrue);
    expect(provider.user.profile, isNot(same(candidate)));
    expect(provider.user.profile?.profileVisibility, ProfileVisibility.private);
  });

  test(
    'returns false and preserves cached profile when server rejects save',
    () async {
      when(
        () => repository.updateProfile(any()),
      ).thenAnswer((_) async => false);
      final candidate = cachedProfile.copyWith(
        profileVisibility: ProfileVisibility.private,
      );

      final saved = await provider.updateUserProfile(candidate);

      expect(saved, isFalse);
      expect(provider.user.profile, same(cachedProfile));
    },
  );

  test('rethrows and preserves cached profile when save throws', () async {
    when(
      () => repository.updateProfile(any()),
    ).thenThrow(Exception('network failed'));
    final candidate = cachedProfile.copyWith(
      profileVisibility: ProfileVisibility.private,
    );

    await expectLater(
      provider.updateUserProfile(candidate),
      throwsA(isA<Exception>()),
    );
    expect(provider.user.profile, same(cachedProfile));
  });

  test('stores server-returned education id after saving education', () async {
    final draft = UserEducationBackground(
      degree: 'BSIT',
      schoolName: 'Ateneo De Manila University',
      timeFrom: '2020-01-01T00:00:00.000Z',
      timeTo: '2024-01-01T00:00:00.000Z',
      isGraduated: true,
    );
    final saved = UserEducationBackground(
      id: 'education-1',
      degree: draft.degree,
      schoolName: draft.schoolName,
      timeFrom: draft.timeFrom,
      timeTo: draft.timeTo,
      isGraduated: draft.isGraduated,
    );

    when(() => repository.updateEducation(any())).thenAnswer((_) async => saved);

    await provider.updateEducation(draft);

    expect(provider.user.educationalBackgrounds, hasLength(1));
    expect(provider.user.educationalBackgrounds.single.id, 'education-1');
  });

  test('replaces workplace with server-returned workplace after saving', () async {
    final cached = UserWorkplace(
      id: 'workplace-1',
      position: 'Developer',
      companyName: 'Old Company',
    );
    provider.setUser(
      UserFullProfile(
        profile: cachedProfile,
        workplaces: [cached],
        educationalBackgrounds: [],
        contactInformations: [],
      ),
    );
    final updated = UserWorkplace(
      id: 'workplace-1',
      position: 'Senior Developer',
      companyName: 'New Company',
    );

    when(
      () => repository.updateWorkplace(any()),
    ).thenAnswer((_) async => updated);

    await provider.updateWorkplace(updated);

    expect(provider.user.workplaces, hasLength(1));
    expect(provider.user.workplaces.single.position, 'Senior Developer');
    expect(provider.user.workplaces.single.companyName, 'New Company');
  });
}
