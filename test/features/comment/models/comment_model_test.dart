import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/comment/models/comment_model.dart';

Map<String, dynamic> _json(Map<String, dynamic> extra) => {
  'id': 'c1',
  'content': 'hello',
  'createdAt': '2026-10-26T10:00:00Z',
  'postId': 'p1',
  'author': const {'id': 'a1'},
  ...extra,
};

void main() {
  test('reads the total the comment service sends (it sends no reactionCounts)', () {
    final comment = Comment.fromJson(_json({'totalReactions': 3, 'reactions': const []}));

    expect(comment.totalReactions, 3);
    expect(comment.reactionCounts, isEmpty);
    expect(comment.hasReactions, isTrue);
  });

  test('a comment without reactions has none', () {
    final comment = Comment.fromJson(_json({'totalReactions': 0}));

    expect(comment.hasReactions, isFalse);
    expect(Comment.fromJson(_json({})).hasReactions, isFalse);
  });

  test('reactionCounts still count when the total is missing', () {
    final comment = Comment.fromJson(_json({'reactionCounts': {'like': 2}}));

    expect(comment.hasReactions, isTrue);
  });

  test('copyWith keeps and replaces the total', () {
    final comment = Comment.fromJson(_json({'totalReactions': 2}));

    expect(comment.copyWith().totalReactions, 2);
    expect(comment.copyWith(totalReactions: 5).totalReactions, 5);
  });
}
