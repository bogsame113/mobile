import 'package:flutter_test/flutter_test.dart';
import 'package:safe_text/safe_text.dart';
import 'package:veryfyd/features/group/pages/group_create_page.dart';
import 'package:veryfyd/features/group/repositories/group_repository.dart';

void main() {
  setUpAll(() async {
    await SafeTextFilter.init(languages: [Language.english, Language.filipino]);
  });

  group('community creation profanity validation', () {
    test('allows incomplete single-letter input in every community field', () {
      expect(communityProfanityError('f', 'Community name'), isNull);
      expect(communityProfanityError('b', 'Description'), isNull);
      expect(communityProfanityError('f4', 'Tag'), isNull);
    });

    test('still rejects completed profanity in every community field', () {
      expect(
        communityProfanityError('shit community', 'Community name'),
        'Community name contains inappropriate words',
      );
      expect(
        communityProfanityError('sh1t description', 'Description'),
        'Description contains inappropriate words',
      );
      expect(
        communityProfanityError('dick', 'Tag'),
        'Tag contains inappropriate words',
      );
    });
  });

  group('community creation conversation provisioning', () {
    test(
      'returns the created community when conversation setup fails',
      () async {
        var provisionAttempts = 0;

        final result = await createCommunityWithBestEffortConversation(
          createCommunity: () async => 'created-community',
          provisionConversation: (_) async {
            provisionAttempts += 1;
            throw const GroupRepositoryException(
              'Failed to create group conversation.',
              'createGroupConversation',
            );
          },
        );

        expect(result, 'created-community');
        expect(provisionAttempts, 1);
      },
    );

    test('still provisions the conversation after creation', () async {
      String? provisionedCommunity;

      final result = await createCommunityWithBestEffortConversation(
        createCommunity: () async => 'created-community',
        provisionConversation: (community) async {
          provisionedCommunity = community;
        },
      );

      expect(result, 'created-community');
      expect(provisionedCommunity, 'created-community');
    });

    test('does not provision a conversation when creation fails', () async {
      var provisionAttempts = 0;

      await expectLater(
        createCommunityWithBestEffortConversation<String>(
          createCommunity:
              () async =>
                  throw const GroupRepositoryException(
                    'Failed to create community.',
                    'createGroup',
                  ),
          provisionConversation: (_) async {
            provisionAttempts += 1;
          },
        ),
        throwsA(isA<GroupRepositoryException>()),
      );

      expect(provisionAttempts, 0);
    });
  });
}
