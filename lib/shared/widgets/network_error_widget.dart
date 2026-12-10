import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:flutter/material.dart';
import '../../core/network/network_error_analyzer.dart';
import '../../core/constants/colors.dart';

class NetworkErrorWidget extends StatelessWidget {
  final NetworkErrorInfo errorInfo;
  final VoidCallback? onRetry;
  final bool showCachedData;
  final Widget? cachedDataWidget;
  final bool isCompact; // For smaller error displays

  const NetworkErrorWidget({
    super.key,
    required this.errorInfo,
    this.onRetry,
    this.showCachedData = false,
    this.cachedDataWidget,
    this.isCompact = false,
  });

  @override
  Widget build(BuildContext context) {
    if (isCompact) {
      return _buildCompactErrorWidget(context);
    }

    return _buildFullErrorWidget(context);
  }

  Widget _buildCompactErrorWidget(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: _getErrorBackgroundColor(context).withValues(alpha: 0.1),
        border: Border.all(color: _getErrorColor(context).withValues(alpha: 0.3)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(_getErrorIcon(), color: _getErrorColor(context), size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  errorInfo.userFriendlyMessage,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: _getErrorColor(context),
                  ),
                ),
                if (errorInfo.troubleshootingSteps.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    errorInfo.troubleshootingSteps.first,
                    style: TextStyle(fontSize: 12, color: AppColors.getTextSecondary(context)),
                  ),
                ],
              ],
            ),
          ),
          if (errorInfo.isRetryable && onRetry != null) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                foregroundColor: _getErrorColor(context),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                'Retry',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFullErrorWidget(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final infoBackgroundColor = isDark ? const Color(0xFF1E3A5F) : const Color(0xFFE3F2FD);
    final infoBorderColor = isDark ? const Color(0xFF2563EB) : const Color(0xFF90CAF9);
    final infoIconColor = isDark ? const Color(0xFF60A5FA) : const Color(0xFF1976D2);
    final infoTextColor = isDark ? const Color(0xFF93C5FD) : const Color(0xFF0D47A1);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Error Icon
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: _getErrorBackgroundColor(context),
                shape: BoxShape.circle,
              ),
              child: Icon(_getErrorIcon(), size: 48, color: _getErrorColor(context)),
            ),

            const SizedBox(height: 24),

            // Main error message
            Text(
              errorInfo.userFriendlyMessage,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: AppColors.getTextPrimary(context),
              ),
              textAlign: TextAlign.center,
            ),

            const SizedBox(height: 8),

            // Technical details (if helpful)
            if (errorInfo.technicalMessage.isNotEmpty) ...[
              Text(
                errorInfo.technicalMessage,
                style: TextStyle(fontSize: 14, color: AppColors.getTextSecondary(context)),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
            ],

            // Troubleshooting steps
            if (errorInfo.troubleshootingSteps.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.getSurface(context),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.getDivider(context)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.lightbulb_outline,
                          size: 16,
                          color: AppColors.getTextSecondary(context),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Try this:',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.getTextPrimary(context),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ...errorInfo.troubleshootingSteps.map(
                      (step) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '• ',
                              style: TextStyle(color: AppColors.getTextSecondary(context)),
                            ),
                            Expanded(
                              child: Text(
                                step,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: AppColors.getTextSecondary(context),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
            ],

            // Action buttons
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (errorInfo.isRetryable && onRetry != null) ...[
                  ElevatedButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Retry'),
                    style: (errorInfo.type == NetworkErrorType.timeout
                            ? AppButtonStyles.yellow(_getErrorColor(context))
                            : const ButtonStyle())
                        .merge(
                          ElevatedButton.styleFrom(
                            backgroundColor: _getErrorColor(context),
                            foregroundColor:
                                errorInfo.type == NetworkErrorType.timeout
                                    ? AppButtonStyles.foreground
                                    : (isDark
                                        ? const Color(0xFF121212)
                                        : Colors.white),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                  ),
                  const SizedBox(width: 12),
                ],

                // Settings button for connectivity issues
                if (errorInfo.type == NetworkErrorType.noInternet) ...[
                  OutlinedButton.icon(
                    onPressed: () => _openNetworkSettings(context),
                    icon: const Icon(Icons.settings, size: 18),
                    label: const Text('Settings'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _getErrorColor(context),
                      side: BorderSide(color: _getErrorColor(context)),
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ],
              ],
            ),

            // Show cached data if available
            if (showCachedData && cachedDataWidget != null) ...[
              const SizedBox(height: 32),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: infoBackgroundColor,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: infoBorderColor),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Icon(Icons.offline_bolt, size: 16, color: infoIconColor),
                        const SizedBox(width: 8),
                        Text(
                          'Showing cached content',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: infoTextColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    cachedDataWidget!,
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  IconData _getErrorIcon() {
    switch (errorInfo.type) {
      case NetworkErrorType.noInternet:
        return Icons.wifi_off;
      case NetworkErrorType.timeout:
        return Icons.access_time;
      case NetworkErrorType.serverError:
        return Icons.dns;
      case NetworkErrorType.rateLimited:
        return Icons.speed;
      case NetworkErrorType.unauthorized:
        return Icons.lock;
      case NetworkErrorType.notFound:
        return Icons.search_off;
      default:
        return Icons.error_outline;
    }
  }

  Color _getErrorColor(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    switch (errorInfo.type) {
      case NetworkErrorType.noInternet:
        return isDark ? const Color(0xFFFFA726) : const Color(0xFFFF9800);
      case NetworkErrorType.timeout:
        return isDark ? const Color(0xFFFFCA28) : const Color(0xFFFFC107);
      case NetworkErrorType.serverError:
        return isDark ? const Color(0xFFEF5350) : const Color(0xFFF44336);
      case NetworkErrorType.rateLimited:
        return isDark ? const Color(0xFF42A5F5) : const Color(0xFF2196F3);
      case NetworkErrorType.unauthorized:
        return isDark ? const Color(0xFFAB47BC) : const Color(0xFF9C27B0);
      default:
        return AppColors.error;
    }
  }

  Color _getErrorBackgroundColor(BuildContext context) {
    return _getErrorColor(context).withValues(alpha: 0.1);
  }

  void _openNetworkSettings(BuildContext context) {
    // On mobile devices, this would open network settings
    // For now, just show a dialog with instructions
    showDialog(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Network Settings'),
            content: const Text(
              'Please check your device\'s network settings:\n\n'
              '• Make sure Wi-Fi or mobile data is enabled\n'
              '• Try connecting to a different network\n'
              '• Restart your router if using Wi-Fi',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('OK')),
            ],
          ),
    );
  }
}

/// Specialized widget for "No Internet" scenarios
class NoInternetWidget extends StatelessWidget {
  final VoidCallback? onRetry;
  final bool showRetryButton;

  const NoInternetWidget({super.key, this.onRetry, this.showRetryButton = true});

  @override
  Widget build(BuildContext context) {
    const errorInfo = NetworkErrorInfo(
      type: NetworkErrorType.noInternet,
      userFriendlyMessage: 'No internet connection',
      technicalMessage: 'Please check your internet connection and try again.',
      isRetryable: true,
      troubleshootingSteps: [
        'Check your Wi-Fi or mobile data connection',
        'Move to an area with better signal strength',
        'Try restarting your network connection',
      ],
    );

    return NetworkErrorWidget(errorInfo: errorInfo, onRetry: showRetryButton ? onRetry : null);
  }
}
