import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

enum NetworkErrorType {
  noInternet,
  timeout,
  serverError,
  rateLimited,
  unauthorized,
  notFound,
  badRequest,
  unknown,
}

class NetworkErrorInfo {
  final NetworkErrorType type;
  final String userFriendlyMessage;
  final String technicalMessage;
  final bool isRetryable;
  final Duration? suggestedRetryDelay;
  final List<String> troubleshootingSteps;

  const NetworkErrorInfo({
    required this.type,
    required this.userFriendlyMessage,
    required this.technicalMessage,
    required this.isRetryable,
    this.suggestedRetryDelay,
    this.troubleshootingSteps = const [],
  });
}

class NetworkErrorAnalyzer {
  static NetworkErrorInfo analyzeError(DioException error) {
    // Check for connection/DNS issues first
    if (_isNetworkConnectivityIssue(error)) {
      return const NetworkErrorInfo(
        type: NetworkErrorType.noInternet,
        userFriendlyMessage: 'No internet connection',
        technicalMessage:
            'Unable to connect to the server. Please check your internet connection.',
        isRetryable: true,
        suggestedRetryDelay: Duration(seconds: 2),
        troubleshootingSteps: [
          'Check your Wi-Fi or mobile data connection',
          'Try opening a web browser to test connectivity',
          'Restart your network connection',
          'Contact your network administrator if the problem persists',
        ],
      );
    }

    // Check for timeout errors
    if (_isTimeoutError(error)) {
      return const NetworkErrorInfo(
        type: NetworkErrorType.timeout,
        userFriendlyMessage: 'Connection timeout',
        technicalMessage:
            'The request took too long to complete. This might be due to a slow internet connection or server issues.',
        isRetryable: true,
        suggestedRetryDelay: Duration(seconds: 5),
        troubleshootingSteps: [
          'Check your internet connection speed',
          'Try again in a few moments',
          'Close other apps that might be using bandwidth',
        ],
      );
    }

    // Check HTTP status codes
    if (error.response != null) {
      return _analyzeHttpError(error);
    }

    // Fallback for unknown errors
    return NetworkErrorInfo(
      type: NetworkErrorType.unknown,
      userFriendlyMessage: 'Something went wrong',
      technicalMessage: error.message ?? 'An unexpected error occurred',
      isRetryable: false,
      troubleshootingSteps: const [
        'Try refreshing the page',
        'Close and reopen the app',
        'Contact support if the problem continues',
      ],
    );
  }

  static bool _isNetworkConnectivityIssue(DioException error) {
    // Check for DNS resolution failures and connection errors
    final message = error.message?.toLowerCase() ?? '';

    return error.type == DioExceptionType.connectionError ||
        error.type == DioExceptionType.unknown ||
        message.contains('failed host lookup') ||
        message.contains('network is unreachable') ||
        message.contains('connection refused') ||
        message.contains('no address associated with hostname');
  }

  static bool _isTimeoutError(DioException error) {
    return error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout;
  }

  static NetworkErrorInfo _analyzeHttpError(DioException error) {
    final statusCode = error.response!.statusCode!;

    switch (statusCode) {
      case 401:
        return const NetworkErrorInfo(
          type: NetworkErrorType.unauthorized,
          userFriendlyMessage: 'Authentication required',
          technicalMessage: 'You need to log in again to continue.',
          isRetryable: false,
          troubleshootingSteps: [
            'Please log in again to continue using the app',
          ],
        );

      case 404:
        return const NetworkErrorInfo(
          type: NetworkErrorType.notFound,
          userFriendlyMessage: 'Content not found',
          technicalMessage: 'The requested content could not be found.',
          isRetryable: false,
          troubleshootingSteps: ['The content may have been removed or moved'],
        );

      case 429:
        return const NetworkErrorInfo(
          type: NetworkErrorType.rateLimited,
          userFriendlyMessage: 'Too many requests',
          technicalMessage:
              "You're making requests too quickly. Please wait a moment before trying again.",
          isRetryable: true,
          suggestedRetryDelay: Duration(minutes: 1),
          troubleshootingSteps: ['Wait a few minutes before trying again'],
        );

      case >= 500:
        return const NetworkErrorInfo(
          type: NetworkErrorType.serverError,
          userFriendlyMessage: 'Server temporarily unavailable',
          technicalMessage:
              'The server is experiencing issues. Please try again later.',
          isRetryable: true,
          suggestedRetryDelay: Duration(seconds: 10),
          troubleshootingSteps: [
            'Try again in a few minutes',
            'The server team has been notified of this issue',
          ],
        );

      default:
        return NetworkErrorInfo(
          type: NetworkErrorType.badRequest,
          userFriendlyMessage: 'Request failed',
          technicalMessage:
              'The request could not be processed (Status: $statusCode).',
          isRetryable: false,
          troubleshootingSteps: const ['Please try refreshing the page'],
        );
    }
  }

  /// Check if device has internet connectivity by connecting to the API endpoint
  static Future<bool> hasInternetConnection() async {
    return await hasApiConnection();
  }

  /// Check if the API endpoint is reachable
  static Future<bool> hasApiConnection() async {
    try {
      // Load the API base URL from environment variables
      await dotenv.load();
      final apiUrl =
          dotenv.env['API_BASE_URL']?.trim() ?? dotenv.env['API_URL']?.trim();

      if (apiUrl == null || apiUrl.isEmpty) {
        // Fallback to google.com if API URL is not configured
        final result = await InternetAddress.lookup('google.com');
        return result.isNotEmpty && result[0].rawAddress.isNotEmpty;
      }

      // Extract the hostname from the URL
      final uri = Uri.parse(apiUrl);
      final host = uri.host;

      // Ping the API host
      final result = await InternetAddress.lookup(host);
      return result.isNotEmpty && result[0].rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }
}
