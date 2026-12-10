import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/search/models/search_user_result.dart';

void main() {
  test('parses isPrivateProfile from backend payload', () {
    final result = SearchUserResult.fromJson({
      'id': 'user-1',
      'firstName': 'Joy',
      'lastName': 'Divina',
      'isVerified': true,
      'isPrivateProfile': true,
    });

    expect(result.id, 'user-1');
    expect(result.fullName, 'Joy Divina');
    expect(result.isPrivateProfile, isTrue);
  });

  test('defaults isPrivateProfile to false when missing', () {
    final result = SearchUserResult.fromJson({
      'id': 'user-2',
      'firstName': 'John',
      'lastName': 'Doe',
    });

    expect(result.isPrivateProfile, isFalse);
  });
}
