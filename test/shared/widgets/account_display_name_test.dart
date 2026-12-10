import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/widgets/account_display_name.dart';
import 'package:provider/provider.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/data/models/user_profile.dart';
import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';

class _Profiles extends Mock implements ProfileRepository {}

void main() {
  testWidgets('own saved preference updates existing author widgets', (tester) async {
    final repository = _Profiles();
    when(() => repository.updateNicknamePreference(any())).thenAnswer((_) async => true);
    final user = UserProvider(profileRepository: repository)..setUser(UserFullProfile(
      id: 'owner', profile: UserProfile(userName: 'current-nick'),
      workplaces: [], educationalBackgrounds: [], contactInformations: [],
    ));
    await tester.pumpWidget(ChangeNotifierProvider.value(value: user, child: const MaterialApp(
      home: Scaffold(body: AccountDisplayName(authorId: 'owner', realName: 'Real Name',
        nickname: 'old-nick', useNickname: false)),
    )));
    expect(find.text('Real Name'), findsOneWidget);
    await user.updateNicknamePreference(true);
    await tester.pump();
    expect(find.text('@current-nick'), findsOneWidget);
    expect(find.byTooltip('Show real name'), findsOneWidget);
    await user.updateNicknamePreference(false);
    await tester.pump();
    expect(find.text('Real Name'), findsOneWidget);
    expect(find.byTooltip('Show real name'), findsNothing);
  });
  test('profile preference survives serialization and defaults off for older responses', () {
    expect(UserProfile.fromJson({'userName': 'nick'}).useNickname, isFalse);
    final profile = UserProfile.fromJson({'userName': 'nick', 'useNickname': true});
    expect(UserProfile.fromJson(profile.copyWith().toJson()).useNickname, isTrue);
  });
  Future<void> showName(
    WidgetTester tester, {
    required bool enabled,
    String nickname = 'nickname',
  }) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: AccountDisplayName(
          realName: 'Real Name',
          nickname: nickname,
          useNickname: enabled,
        ),
      ),
    ),
  );

  testWidgets('enabled nickname has an eye that reveals the real name', (
    tester,
  ) async {
    await showName(tester, enabled: true);
    expect(find.text('@nickname'), findsOneWidget);
    expect(find.text('Real Name'), findsNothing);
    await tester.tap(find.byTooltip('Show real name'));
    await tester.pumpAndSettle();
    expect(find.text('Real Name'), findsOneWidget);
    expect(find.text('@nickname'), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.byTooltip('Show nickname'));
    await tester.pumpAndSettle();
    expect(find.text('@nickname'), findsOneWidget);
  });
  testWidgets('disabled nickname shows real name without an eye', (
    tester,
  ) async {
    await showName(tester, enabled: false);
    expect(find.text('Real Name'), findsOneWidget);
    expect(find.byTooltip('Show real name'), findsNothing);
  });
  testWidgets('revealed name survives rebuilds and resets for a different author', (
    tester,
  ) async {
    Future<void> showAuthor(String authorId, String realName, String nickname) =>
        tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AccountDisplayName(
                authorId: authorId,
                realName: realName,
                nickname: nickname,
                useNickname: true,
              ),
            ),
          ),
        );

    await showAuthor('first', 'First Author', 'first-nick');
    await tester.tap(find.byTooltip('Show real name'));
    await tester.pump();
    await showAuthor('first', 'First Author', 'first-nick');
    expect(find.text('First Author'), findsOneWidget);
    expect(find.byTooltip('Show nickname'), findsOneWidget);

    await showAuthor('second', 'Second Author', 'second-nick');
    expect(find.text('@second-nick'), findsOneWidget);
    expect(find.text('Second Author'), findsNothing);
    expect(find.byTooltip('Show real name'), findsOneWidget);
  });
  testWidgets('blank nickname falls back to real name without an eye', (
    tester,
  ) async {
    await showName(tester, enabled: true, nickname: '  ');
    expect(find.text('Real Name'), findsOneWidget);
    expect(find.byTooltip('Show real name'), findsNothing);
  });
}
