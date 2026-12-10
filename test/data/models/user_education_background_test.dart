import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/data/models/user_education_background.dart';

void main() {
  test('parses PascalCase education payload from backend', () {
    final education = UserEducationBackground.fromJson({
      'Id': 'education-1',
      'Degree': 'BSIT',
      'SchoolName': 'Ateneo De Manila University',
      'SchoolLogo': 'logo-file-id',
      'Location': 'Quezon City',
      'Description': 'Computer studies',
      'TimeFrom': '2020-01-01T00:00:00.000Z',
      'TimeTo': '2024-01-01T00:00:00.000Z',
      'IsGraduated': true,
      'IsDeleted': false,
      'CreatedAt': '2020-01-01T00:00:00.000Z',
      'UpdatedAt': '2024-01-01T00:00:00.000Z',
    });

    expect(education.id, 'education-1');
    expect(education.degree, 'BSIT');
    expect(education.schoolName, 'Ateneo De Manila University');
    expect(education.isGraduated, isTrue);
  });
}
