import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/data/models/user_workplace.dart';

void main() {
  test('parses PascalCase workplace payload from backend', () {
    final workplace = UserWorkplace.fromJson({
      'Id': 'workplace-1',
      'Position': 'Senior Developer',
      'CompanyName': 'Veryfyd',
      'CompanyLogo': 'logo-file-id',
      'Location': 'Makati',
      'Description': 'Mobile engineering',
      'TimeFrom': '2020-01-01T00:00:00.000Z',
      'TimeTo': '2024-01-01T00:00:00.000Z',
      'IsEnded': true,
      'IsDeleted': false,
      'CreatedAt': '2020-01-01T00:00:00.000Z',
      'UpdatedAt': '2024-01-01T00:00:00.000Z',
    });

    expect(workplace.id, 'workplace-1');
    expect(workplace.position, 'Senior Developer');
    expect(workplace.companyName, 'Veryfyd');
    expect(workplace.isEnded, isTrue);
  });
}
