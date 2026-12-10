import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/post/models/creator_studio_dashboard_model.dart';

void main() {
  group('CreatorStudioDashboard engagement', () {
    test('is interactions per view as a percentage', () {
      const dashboard = CreatorStudioDashboard(
        userId: 'u',
        totalViews: 24,
        totalReactions: 4,
        totalComments: 1,
        totalShareActions: 1,
      );

      expect(dashboard.totalInteractions, 6);
      expect(dashboard.engagementRate, closeTo(25.0, 0.0001));
    });

    test('is zero when there are no views', () {
      const dashboard = CreatorStudioDashboard(
        userId: 'u',
        totalViews: 0,
        totalReactions: 3,
      );

      expect(dashboard.engagementRate, 0);
    });

    test('is zero with views but no interactions', () {
      const dashboard = CreatorStudioDashboard(userId: 'u', totalViews: 10);

      expect(dashboard.totalInteractions, 0);
      expect(dashboard.engagementRate, 0);
    });

    test('reads the counts from the API payload', () {
      final dashboard = CreatorStudioDashboard.fromJson({
        'userId': 'u',
        'totalViews': 50,
        'totalReactions': 10,
        'totalComments': 5,
        'totalShareActions': 5,
      });

      expect(dashboard.engagementRate, closeTo(40.0, 0.0001));
    });
  });
}
