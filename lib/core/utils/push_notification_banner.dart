import 'dart:async';

import 'package:flutter/material.dart';

enum PushNotificationBannerPosition { top, bottom }

class PushNotificationBanner {
  static const _messageColor = Colors.white;
  static const _backgroundColor = Color(0xFF1C1C1C);
  static const _accentColor = Color(0xFFFFD54F);
  static OverlayEntry? _bottomOverlayEntry;
  static Timer? _bottomOverlayTimer;

  static void _removeBottomOverlay() {
    _bottomOverlayTimer?.cancel();
    _bottomOverlayTimer = null;
    _bottomOverlayEntry?.remove();
    _bottomOverlayEntry = null;
  }

  static void _showBottomOverlay({
    required ScaffoldMessengerState messenger,
    required String message,
    required Duration duration,
  }) {
    _removeBottomOverlay();

    final overlay = Overlay.maybeOf(messenger.context, rootOverlay: true);
    if (overlay == null) {
      messenger.showSnackBar(
        SnackBar(
          duration: duration,
          backgroundColor: _backgroundColor,
          behavior: SnackBarBehavior.floating,
          content: Text(
            message,
            style: const TextStyle(
              color: _messageColor,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
      return;
    }

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) {
        final bottomInset = MediaQuery.of(context).padding.bottom;
        return Positioned(
          left: 14,
          right: 14,
          bottom: 8 + bottomInset,
          child: Material(
            color: Colors.transparent,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: _backgroundColor,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white24),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.32),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.notifications_active_outlined,
                      color: _messageColor,
                      size: 16,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      message,
                      style: const TextStyle(
                        color: _messageColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: _removeBottomOverlay,
                    behavior: HitTestBehavior.opaque,
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.close, size: 16, color: _accentColor),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    overlay.insert(entry);
    _bottomOverlayEntry = entry;
    _bottomOverlayTimer = Timer(duration, _removeBottomOverlay);
  }

  static void show({
    required ScaffoldMessengerState? messenger,
    required String message,
    Duration duration = const Duration(seconds: 2),
    PushNotificationBannerPosition position =
        PushNotificationBannerPosition.top,
  }) {
    if (messenger == null) return;

    _removeBottomOverlay();
    messenger.hideCurrentSnackBar();
    messenger.hideCurrentMaterialBanner();

    if (position == PushNotificationBannerPosition.bottom) {
      _showBottomOverlay(
        messenger: messenger,
        message: message,
        duration: duration,
      );
      return;
    }

    messenger.showMaterialBanner(
      MaterialBanner(
        backgroundColor: _backgroundColor,
        elevation: 2,
        leading: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.notifications_active_outlined,
            color: _messageColor,
            size: 18,
          ),
        ),
        content: Text(
          message,
          style: const TextStyle(
            color: _messageColor,
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          TextButton(
            onPressed: messenger.hideCurrentMaterialBanner,
            child: const Text('Close', style: TextStyle(color: _accentColor)),
          ),
        ],
      ),
    );

    unawaited(
      Future<void>.delayed(duration, () {
        messenger.hideCurrentMaterialBanner();
      }),
    );
  }
}
