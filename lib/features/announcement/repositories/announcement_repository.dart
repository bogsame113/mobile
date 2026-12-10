import 'package:get_it/get_it.dart';

import '../../../core/api/api_client.dart';
import '../models/app_announcement.dart';

class AnnouncementRepository {
  AnnouncementRepository({ApiClient? apiClient}) : _apiClient = apiClient ?? GetIt.instance<ApiClient>();

  final ApiClient _apiClient;

  /// What the admin wants this app to show now (newest first). One GET; the server needs no sign-in for it.
  Future<List<AppAnnouncement>> active({required String platform, required String version}) async {
    final response = await _apiClient.get(
      '/admin/announcements/active',
      queryParameters: {'platform': platform, 'version': version},
    );
    final data = response.data;
    final items = data is Map && data['items'] is List ? data['items'] as List : const [];
    return [
      for (final row in items)
        if (AppAnnouncement.tryParse(row) case final a?) a,
    ];
  }
}
