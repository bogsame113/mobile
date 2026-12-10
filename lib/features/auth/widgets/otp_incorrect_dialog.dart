import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/colors.dart';

class OtpIncorrectDialog extends StatefulWidget {
  const OtpIncorrectDialog({
    super.key,
    required this.attemptsRemaining,
    required this.onTryAgain,
    this.onCountdownFinished,
  });

  final int attemptsRemaining;
  final VoidCallback onTryAgain;
  final VoidCallback? onCountdownFinished;

  @override
  State<OtpIncorrectDialog> createState() => _OtpIncorrectDialogState();
}

class _OtpIncorrectDialogState extends State<OtpIncorrectDialog> {
  static const Duration _lockoutDuration = Duration(seconds: 10);

  Timer? _countdownTimer;
  Duration _remainingTime = _lockoutDuration;

  bool get _isLockedOut => widget.attemptsRemaining <= 0;

  @override
  void initState() {
    super.initState();
    if (_isLockedOut) {
      _remainingTime = _lockoutDuration;
      _startCountdown();
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    super.dispose();
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      if (_remainingTime <= const Duration(seconds: 1)) {
        setState(() {
          _remainingTime = Duration.zero;
        });
        timer.cancel();
        _completeLockout();
        return;
      }

      setState(() {
        _remainingTime -= const Duration(seconds: 1);
      });
    });
  }

  void _completeLockout() {
    if (!mounted) {
      return;
    }

    final callback = widget.onCountdownFinished;
    if (callback != null) {
      callback();
    } else {
      SystemNavigator.pop();
    }
  }

  String _attemptsLabel() {
    if (_isLockedOut) {
      return 'You have no attempts remaining.';
    }
    return 'You have ${widget.attemptsRemaining} attempts remaining.';
  }

  String _countdownLabel() {
    final totalSeconds = _remainingTime.inSeconds;
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return 'Closing in ${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.getCardSurface(context),
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 24,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 128,
                  height: 128,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFFFF5A3D).withValues(alpha: 0.18),
                  ),
                  child: Center(
                    child: Container(
                      width: 92,
                      height: 92,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(0xFFFF5A3D),
                      ),
                      child: const Icon(
                        Icons.priority_high_rounded,
                        size: 60,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  'Incorrect code',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: AppColors.getTextPrimary(context),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'The code you entered is incorrect.\nPlease try again.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.5,
                    color: AppColors.getTextSecondary(context),
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  _attemptsLabel(),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    color: AppColors.getTextSecondary(context),
                  ),
                ),
                if (_isLockedOut) ...[
                  const SizedBox(height: 12),
                  Text(
                    _countdownLabel(),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppColors.getPrimary(context),
                    ),
                  ),
                ],
                const SizedBox(height: 32),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _isLockedOut ? null : widget.onTryAgain,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.getPrimary(context),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      elevation: 0,
                    ),
                    child: const Text(
                      'Try Again',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
