import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/notification/models/notification_model.dart';

void main() {
  group('NotificationContent.fromJson', () {
    test('parses explicit postId', () {
      final content = NotificationContent.fromJson({
        'id': 'content-1',
        'type': 'comment',
        'postId': 'post-123',
      });

      expect(content.id, 'content-1');
      expect(content.type, 'comment');
      expect(content.postId, 'post-123');
    });

    test('parses nested post id', () {
      final content = NotificationContent.fromJson({
        'id': 'content-2',
        'type': 'reply',
        'post': {'id': 'post-456'},
      });

      expect(content.id, 'content-2');
      expect(content.type, 'reply');
      expect(content.postId, 'post-456');
    });

    test('treats empty postId as null', () {
      final content = NotificationContent.fromJson({
        'id': 'content-3',
        'type': 'comment',
        'postId': '   ',
      });

      expect(content.postId, isNull);
    });

    test('parses community id from metadata aliases', () {
      final content = NotificationContent.fromJson({
        'id': 'post-1',
        'type': 'post',
        'metadata': {'organizationId': 'community-123'},
      });

      expect(content.communityId, 'community-123');
    });

    test('parses nested group id', () {
      final content = NotificationContent.fromJson({
        'id': 'content-4',
        'type': 'community',
        'group': {'id': 'group-456'},
      });

      expect(content.communityId, 'group-456');
    });
  });
}
