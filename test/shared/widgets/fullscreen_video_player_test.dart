import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/features/post/models/paginated_posts_response.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/shared/widgets/fullscreen_video_player.dart';

void main() {
  test(
    'fullscreen popular video feed requests all-time posts instead of the 7-day default',
    () async {
      final repository = _CapturingPostRepository();

      await loadFullscreenPopularVideoFeedPage(repository, 3, 20);

      expect(repository.pageNumber, 3);
      expect(repository.pageSize, 20);
      expect(repository.timeRange, 'all');
    },
  );
}

class _CapturingPostRepository extends PostRepository {
  _CapturingPostRepository()
    : super(apiClient: ApiClient(baseUrl: 'http://localhost:18080/v1'));

  int? pageNumber;
  int? pageSize;
  String? timeRange;

  @override
  Future<PaginatedPostsResponse> getPopularPostsPaginated(
    int pageNumber,
    int pageSize, {
    String timeRange = '7d',
    String? hashtag,
  }) async {
    this.pageNumber = pageNumber;
    this.pageSize = pageSize;
    this.timeRange = timeRange;
    return PaginatedPostsResponse(
      items: const [],
      currentPage: pageNumber,
      pageSize: pageSize,
      totalCount: 0,
      totalPages: 0,
      hasPreviousPage: false,
      hasNextPage: false,
    );
  }
}
