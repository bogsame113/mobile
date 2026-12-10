import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/data/models/auth_models.dart';
import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/data/models/user_profile.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_event.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/features/comment/bloc/comment_bloc.dart';
import 'package:veryfyd/features/comment/models/comment_model.dart';
import 'package:veryfyd/features/comment/repositories/comment_repository.dart';
import 'package:veryfyd/features/comment/widgets/comments_bottom_sheet.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';
import 'package:veryfyd/features/reaction/repositories/reaction_repository.dart';
import 'package:veryfyd/shared/image/models/image_model.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';

class MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

class MockCommentRepository extends Mock implements CommentRepository {}

class MockProfileRepository extends Mock implements ProfileRepository {}

class MockReactionRepository extends Mock implements ReactionRepository {}

class MockImageRepository extends Mock implements ImageRepository {}

void main() {
  testWidgets(
    'Done closes the success dialog and comments sheet after reporting',
    (tester) async {
      final authBloc = MockAuthBloc();
      final commentRepository = MockCommentRepository();
      final profileRepository = MockProfileRepository();
      final reactionRepository = MockReactionRepository();
      final imageRepository = MockImageRepository();
      final comment = Comment(
        id: 'comment-1',
        content: 'Reportable comment',
        createdAt: DateTime(2026),
        postId: 'post-1',
        author: Author(
          id: 'other-user',
          firstName: 'Other',
          lastName: 'User',
          email: 'other@example.com',
          profile: Profile(
            id: 'profile-1',
            userName: 'other',
            useNickname: true,
            profilePic: '',
            aboutMe: '',
            gender: '',
            birthdate: DateTime(2000),
          ),
          educationalBackground: const [],
          contactInformation: const [],
          workplace: const [],
        ),
      );
      final userProvider = UserProvider(profileRepository: profileRepository)
        ..setUser(
          UserFullProfile(
            id: 'current-user',
            profile: UserProfile(),
            workplaces: [],
            educationalBackgrounds: [],
            contactInformations: [],
          ),
        );

      when(() => authBloc.state).thenReturn(
        const AuthAuthenticatedState(
          capabilities: AuthCapabilities(canBlockAndReport: true),
        ),
      );
      when(
        () => commentRepository.getPostComments('post-1'),
      ).thenAnswer((_) async => [comment]);
      var reportAttempts = 0;
      when(
        () => commentRepository.reportComment('comment-1', reason: 'Spam'),
      ).thenAnswer((_) async {
        reportAttempts++;
        if (reportAttempts == 1) {
          throw Exception('network unavailable');
        }
      });
      when(
        () => profileRepository.getUserId(),
      ).thenAnswer((_) async => 'current-user');
      when(
        () => reactionRepository.getUserReactionBatched(
          contentType: 'comment',
          contentId: 'comment-1',
        ),
      ).thenAnswer((_) async => null);
      when(
        () => reactionRepository.getReactionSummary2(
          'comment',
          'comment-1',
          page: 1,
          size: 6,
          includeUsers: true,
        ),
      ).thenAnswer((_) async => const <String, dynamic>{});
      when(
        () => imageRepository.getImageFileUrl(
          'user',
          '',
          width: ImageRepository.thumbnailImageWidth,
        ),
      ).thenAnswer((_) async => ImageModel(imageUrl: ''));

      final commentBloc = CommentBloc(commentRepository: commentRepository);
      addTearDown(commentBloc.close);
      addTearDown(authBloc.close);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            BlocProvider<AuthBloc>.value(value: authBloc),
            BlocProvider<CommentBloc>.value(value: commentBloc),
            ChangeNotifierProvider<UserProvider>.value(value: userProvider),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder:
                    (context) => TextButton(
                      onPressed: () {
                        showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          builder:
                              (_) => SizedBox(
                                height: 600,
                                child: CommentsBottomSheet(
                                  postId: 'post-1',
                                  allowNewComments: false,
                                  commentRepository: commentRepository,
                                  profileRepository: profileRepository,
                                  reactionRepository: reactionRepository,
                                  imageRepository: imageRepository,
                                ),
                              ),
                        );
                      },
                      child: const Text('Open comments'),
                    ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open comments'));
      await tester.pumpAndSettle();
      expect(find.text('@other'), findsOneWidget);
      expect(find.text('Other User'), findsNothing);
      await tester.tap(find.byTooltip('Show real name'));
      await tester.pumpAndSettle();
      expect(find.text('Other User'), findsOneWidget);
      await tester.tap(find.byTooltip('Show nickname'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PopupMenuItem<String>, 'Report'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Spam'));
      await tester.pump();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Report'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Unable to Submit Report'), findsOneWidget);
      expect(find.text('Comments'), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Try Again'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      verify(
        () => commentRepository.reportComment('comment-1', reason: 'Spam'),
      ).called(2);
      expect(find.text('Report Comment'), findsNothing);
      expect(find.text('Comments'), findsOneWidget);
      expect(find.text('Comment Reported'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('Reportable comment'), findsNothing);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Done'));
      await tester.pumpAndSettle();

      expect(find.text('Comment Reported'), findsNothing);
      expect(find.text('Comments'), findsNothing);
    },
  );
}
