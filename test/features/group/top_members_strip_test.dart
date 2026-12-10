// test/features/group/top_members_strip_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/group/models/group_top_member_model.dart';
import 'package:veryfyd/features/group/widgets/top_members_strip.dart';

GroupTopMember _top(String id, String first, int net) => GroupTopMember(
  userId: id,
  firstName: first,
  lastName: 'Last',
  profilePic: '',
  likeCount: net,
  dislikeCount: 0,
  netScore: net,
  postCount: 3,
);

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('renders header, See all, and member names', (tester) async {
    await tester.pumpWidget(
      _wrap(
        TopMembersStrip(
          topMembers: [_top('u1', 'Ava', 128), _top('u2', 'Jon', 96)],
          verifiedById: const {'u1': true},
          onSeeAll: () {},
        ),
      ),
    );

    expect(find.text('Top members'), findsOneWidget);
    expect(find.text('See all'), findsOneWidget);
    expect(find.text('Ava L.'), findsOneWidget);
    expect(find.text('Jon L.'), findsOneWidget);
    expect(find.text('128'), findsOneWidget);
    expect(find.byIcon(Icons.verified), findsOneWidget);
  });

  testWidgets('tapping See all invokes onSeeAll', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      _wrap(
        TopMembersStrip(
          topMembers: [_top('u1', 'Ava', 128)],
          verifiedById: const {},
          onSeeAll: () => tapped = true,
        ),
      ),
    );

    await tester.tap(find.text('See all'));
    await tester.pump();

    expect(tapped, isTrue);
  });

  testWidgets('renders nothing when there are no top members', (tester) async {
    await tester.pumpWidget(
      _wrap(TopMembersStrip(topMembers: const [], verifiedById: const {}, onSeeAll: () {})),
    );

    expect(find.text('Top members'), findsNothing);
  });
}
