import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/profile/repositories/verification_repository.dart';

void main() {
  test('document reads retain signed image URLs separately from blob IDs', () {
    final record = VerificationRecord.fromPayload({
      'passport': {
        'file_id': 'passport/u/a.jpg',
        'image_url': 'https://media.test/user/passport/u/a.jpg?sig=test',
      },
      'identification_card': [
        {
          'slot': 1,
          'file_id': 'verification/id/u/a.png',
          'image_url':
              'https://media.test/user/verification/id/u/a.png?sig=test',
        },
        {'slot': 2, 'file_id': ''},
      ],
      'attachments': [
        {
          'id': 'permit',
          'file_id': 'verification/document/u/permit.png',
          'image_url':
              'https://media.test/user/verification/document/u/permit.png?sig=test',
        },
      ],
    });
    expect(record.passport.imageUrl, contains('?sig=test'));
    expect(record.passport.fileId, 'passport/u/a.jpg');
    expect(record.cards.first.imageUrl, contains('?sig=test'));
    expect(record.cards.last.imageUrl, isEmpty);
    expect(
      record.attachments.single.copyWith(position: 2).imageUrl,
      contains('?sig=test'),
    );
  });
}
