import 'dart:convert';

import 'package:get_it/get_it.dart';

import '../../../core/api/api_client.dart';
import '../models/minor_child_summary.dart';

class MinorSupportRequestResult {
  final String message;
  final String guideUrl;
  final String supportEmail;

  const MinorSupportRequestResult({
    required this.message,
    required this.guideUrl,
    required this.supportEmail,
  });

  factory MinorSupportRequestResult.fromJson(Map<String, dynamic> json) {
    return MinorSupportRequestResult(
      message: json['message']?.toString() ?? '',
      guideUrl: json['guide_url']?.toString() ?? '',
      supportEmail: json['support_email']?.toString() ?? '',
    );
  }
}

class MinorAccountsRepository {
  final ApiClient _apiClient;

  MinorAccountsRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? GetIt.instance<ApiClient>();

  Future<List<MinorChildSummary>> getMyChildren() async {
    final response = await _apiClient.get('/auth/children');
    final data = response.data is String ? jsonDecode(response.data as String) : response.data;
    final items = (data is Map<String, dynamic> ? data['items'] : null) as List<dynamic>? ?? const [];
    return items
        .whereType<Map>()
        .map((item) => MinorChildSummary.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  Future<MinorSupportRequestResult> requestMinorSupport() async {
    final response = await _apiClient.post('/auth/children/request-minor-support');
    final data = response.data is String ? jsonDecode(response.data as String) : response.data;
    if (data is Map<String, dynamic>) {
      return MinorSupportRequestResult.fromJson(data);
    }
    if (data is Map) {
      return MinorSupportRequestResult.fromJson(Map<String, dynamic>.from(data));
    }
    return const MinorSupportRequestResult(message: '', guideUrl: '', supportEmail: '');
  }
}

