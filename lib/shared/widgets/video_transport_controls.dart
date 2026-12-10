import 'package:flutter/material.dart';

/// Rewind 10 s, play/pause and forward 10 s, shown over a fullscreen video in
/// landscape. [visible] fades it in and out; while hidden it ignores touches.
class VideoTransportControls extends StatelessWidget {
  const VideoTransportControls({
    super.key,
    required this.isPlaying,
    required this.visible,
    required this.onRewind,
    required this.onTogglePlay,
    required this.onForward,
  });

  final bool isPlaying;
  final bool visible;
  final VoidCallback onRewind;
  final VoidCallback onTogglePlay;
  final VoidCallback onForward;

  Widget _button({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    double size = 30,
    double padding = 12,
  }) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.all(padding),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.45),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: Colors.white, size: size),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: visible ? 1 : 0,
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _button(
                icon: Icons.replay_10_rounded,
                label: 'Rewind 10 seconds',
                onTap: onRewind,
              ),
              const SizedBox(width: 28),
              _button(
                icon:
                    isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                label: isPlaying ? 'Pause' : 'Play',
                onTap: onTogglePlay,
                size: 44,
                padding: 14,
              ),
              const SizedBox(width: 28),
              _button(
                icon: Icons.forward_10_rounded,
                label: 'Forward 10 seconds',
                onTap: onForward,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
