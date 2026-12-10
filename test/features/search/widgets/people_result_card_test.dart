import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/search/models/search_user_result.dart';
import 'package:veryfyd/features/search/widgets/people_result_card.dart';

void main() {
  testWidgets('shows a private badge when the result is private', (tester) async {
    final user = SearchUserResult(
      id: 'user-1',
      firstName: 'Joy',
      lastName: 'Divina',
      isPrivateProfile: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PeopleResultCard(user: user, onTap: () {}),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Joy Divina'), findsOneWidget);
    expect(find.text('Private'), findsOneWidget);
  });
}
