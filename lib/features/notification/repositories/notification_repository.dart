import 'package:get_it/get_it.dart';
import '../../../core/api/api_client.dart';
import '../../../core/config/environment.dart';
import '../models/notification_model.dart';

class NotificationRepository {
  final ApiClient _apiClient;
  final String _baseUrl;

  NotificationRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? GetIt.instance<ApiClient>(),
      _baseUrl = Environment.instance.notificationServiceUrl;

  String _url(String path) {
    if (_baseUrl.isEmpty) return path;
    return '$_baseUrl$path';
  }

  Future<PaginatedNotificationsResponse> getNotifications({int page = 1, int pageSize = 20}) async {
    final response = await _apiClient.get(
      _url('/notifications'),
      queryParameters: {'page': page, 'pageSize': pageSize},
    );
    return PaginatedNotificationsResponse.fromJson(response.data);
  }

  Future<int> getUnreadCount() async {
    final response = await _apiClient.get(_url('/notifications/unread-count'));
    return response.data['count'] ?? 0;
  }

  Future<void> markAsRead(String notificationId) async {
    await _apiClient.patch(_url('/notifications/$notificationId/read'));
  }

  Future<void> markAllAsRead() async {
    await _apiClient.post(_url('/notifications/mark-all-read'));
  }
}
