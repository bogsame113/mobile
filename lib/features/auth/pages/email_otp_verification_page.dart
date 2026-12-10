import 'dart:async';
import 'package:veryfyd/core/constants/app_button_styles.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/constants/colors.dart';
import '../bloc/email_verification_bloc.dart';
import '../bloc/email_verification_event.dart';
import '../bloc/email_verification_state.dart';
import '../widgets/otp_incorrect_dialog.dart';

class EmailOtpVerificationPage extends StatefulWidget {
  const EmailOtpVerificationPage({
    super.key,
    required this.emailAddress,
    this.initialResendCount = 0,
  });

  final String emailAddress;
  final int initialResendCount;

  @override
  State<EmailOtpVerificationPage> createState() => _EmailOtpVerificationPageState();
}

class _EmailOtpVerificationPageState extends State<EmailOtpVerificationPage> {
  static const Duration _resendCooldown = Duration(minutes: 5);
  static const int _maxOtpRequests = 3;

  final _otpController = TextEditingController();
  final _otpFocusNode = FocusNode();
  bool _otpTouched = false;
  String? _otpError;
  Timer? _resendTimer;
  DateTime _resendAvailableAt = DateTime.now();
  int _resendCount = 0;

  String get _otpValue => _otpController.text.trim();

  bool get _isOtpValid => _validateOtp(_otpValue) == null;

  bool get _isResendCoolingDown => DateTime.now().isBefore(_resendAvailableAt);

  bool get _canResend => !_isResendCoolingDown && _resendCount < _maxOtpRequests;

  Duration get _resendRemaining {
    final remaining = _resendAvailableAt.difference(DateTime.now());
    return remaining.isNegative ? Duration.zero : remaining;
  }

  @override
  void initState() {
    super.initState();
    _resendCount = widget.initialResendCount;
    _startResendCooldown();
    _otpFocusNode.addListener(() {
      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _otpController.dispose();
    _otpFocusNode.dispose();
    super.dispose();
  }

  String? _validateOtp(String? value) {
    final otp = value?.trim() ?? '';
    if (otp.isEmpty) {
      return 'OTP is required';
    }
    if (!RegExp(r'^\d{6}$').hasMatch(otp)) {
      return 'Enter a valid 6-digit OTP';
    }
    return null;
  }

  void _submitOtp() {
    setState(() {
      _otpTouched = true;
      _otpError = _validateOtp(_otpValue);
    });

    if (_otpError != null) {
      return;
    }

    context.read<EmailVerificationBloc>().add(
      EmailOtpSubmitted(emailAddress: widget.emailAddress, otp: _otpValue),
    );
  }

  void _startResendCooldown() {
    _resendTimer?.cancel();
    _resendAvailableAt = DateTime.now().add(_resendCooldown);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (DateTime.now().isAfter(_resendAvailableAt)) {
        setState(() {});
        timer.cancel();
        return;
      }
      setState(() {});
    });
    if (mounted) {
      setState(() {});
    }
  }

  String _formatDuration(Duration duration) {
    final totalSeconds = duration.inSeconds;
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  int _extractAttemptsRemaining(String message) {
    final match = RegExp(r'(\d+)\s+attempt').firstMatch(message);
    if (match == null) {
      return 0;
    }
    return int.tryParse(match.group(1) ?? '') ?? 0;
  }

  void _showIncorrectOtpDialog(String message) {
    final attemptsRemaining = _extractAttemptsRemaining(message);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return OtpIncorrectDialog(
          attemptsRemaining: attemptsRemaining,
          onTryAgain: () {
            Navigator.of(dialogContext).pop();
            _otpFocusNode.requestFocus();
          },
        );
      },
    );
  }

  void _handleOtpChanged(String value) {
    final digitsOnly = value.replaceAll(RegExp(r'\D'), '');
    if (digitsOnly != value) {
      _otpController.value = TextEditingValue(
        text: digitsOnly,
        selection: TextSelection.collapsed(offset: digitsOnly.length),
      );
    }

    setState(() {
      _otpTouched = true;
      _otpError = _validateOtp(digitsOnly);
    });
  }

  String _digitAt(int index) {
    if (index >= _otpValue.length) {
      return '';
    }
    return _otpValue[index];
  }

  bool _isBoxFocused(int index) {
    if (_otpValue.length >= 6) {
      return index == 5 && _otpFocusNode.hasFocus;
    }
    return index == _otpValue.length && _otpFocusNode.hasFocus;
  }

  Widget _buildOtpBox(BuildContext context, int index) {
    final digit = _digitAt(index);
    final hasError = _otpTouched && _otpError != null;
    final isFilled = digit.isNotEmpty;
    final isFocused = _isBoxFocused(index);

    final borderColor =
        hasError
            ? AppColors.errorColor(context)
            : isFocused
            ? AppColors.getPrimary(context)
            : isFilled
            ? AppColors.getPrimary(context).withAlpha(180)
            : AppColors.getDivider(context);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      height: 58,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context).withAlpha(204),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: borderColor,
          width: isFocused ? 2 : 1.2,
        ),
      ),
      child: Text(
        digit,
        style: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w600,
          color: AppColors.getTextPrimary(context),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: BlocConsumer<EmailVerificationBloc, EmailVerificationState>(
        listener: (context, state) {
          if (state is EmailOtpClaimSuccessState) {
            Navigator.of(context).pop(state.claimToken);
          } else if (state is EmailVerificationErrorState) {
            final normalized = state.message.toLowerCase();
            if (normalized.contains('invalid otp') ||
                normalized.contains('otp has been locked') ||
                normalized.contains('otp has expired')) {
              _showIncorrectOtpDialog(state.message);
            } else {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(state.message)));
            }
          } else if (state is EmailOtpSentState) {
            setState(() {
              _resendCount = state.resendCount;
            });
            _startResendCooldown();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(state.message.isEmpty ? 'OTP sent' : state.message)),
            );
          }
        },
        builder: (context, state) {
          final isLoading = state is EmailVerificationLoadingState;

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconButton(
                    onPressed: isLoading ? null : () => Navigator.of(context).pop(),
                    icon: Icon(
                      Icons.arrow_back_ios_new_rounded,
                      color: AppColors.getTextPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: AppColors.getCardSurface(context).withAlpha(180),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.getPrimary(context).withAlpha(70),
                        ),
                      ),
                      child: Icon(
                        Icons.mark_email_read_rounded,
                        size: 72,
                        color: AppColors.getPrimary(context),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Enter verification code',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: AppColors.getTextPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    "We've sent a 6-digit code to your email address.",
                    style: TextStyle(fontSize: 16, color: AppColors.getTextSecondary(context)),
                  ),
                  const SizedBox(height: 40),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Verification Code',
                            style: TextStyle(
                              fontWeight: FontWeight.w500,
                              color: AppColors.getTextPrimary(context),
                            ),
                          ),
                          const SizedBox(height: 12),
                          GestureDetector(
                            onTap: isLoading ? null : () => _otpFocusNode.requestFocus(),
                            child: Stack(
                              children: [
                                Row(
                                  children: List.generate(6, (index) {
                                    return Expanded(
                                      child: Padding(
                                        padding: EdgeInsets.only(right: index == 5 ? 0 : 10),
                                        child: _buildOtpBox(context, index),
                                      ),
                                    );
                                  }),
                                ),
                                Positioned.fill(
                                  child: Opacity(
                                    opacity: 0.01,
                                    child: TextField(
                                      controller: _otpController,
                                      focusNode: _otpFocusNode,
                                      keyboardType: TextInputType.number,
                                      textInputAction: TextInputAction.done,
                                      autofocus: true,
                                      maxLength: 6,
                                      inputFormatters: [
                                        FilteringTextInputFormatter.digitsOnly,
                                        LengthLimitingTextInputFormatter(6),
                                      ],
                                      onChanged: _handleOtpChanged,
                                      onSubmitted: (_) {
                                        if (_isOtpValid && !isLoading) {
                                          _submitOtp();
                                        }
                                      },
                                      decoration: const InputDecoration(
                                        border: InputBorder.none,
                                        counterText: '',
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (_otpTouched && _otpError != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              _otpError!,
                              style: TextStyle(color: AppColors.errorColor(context), fontSize: 12),
                            ),
                          ],
                          const SizedBox(height: 16),
                          ElevatedButton(
                            onPressed: isLoading || !_canResend
                                ? null
                                : () {
                                    context.read<EmailVerificationBloc>().add(
                                      EmailOtpResent(emailAddress: widget.emailAddress),
                                    );
                                  },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.getCardSurface(context),
                              foregroundColor: AppColors.getPrimary(context),
                              elevation: 0,
                              side: BorderSide(color: AppColors.getPrimary(context).withAlpha(80)),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              disabledBackgroundColor: AppColors.getCardSurface(context).withAlpha(180),
                              disabledForegroundColor: AppColors.getTextSecondary(context),
                            ),
                            child: Text(
                              _canResend
                                  ? 'Resend OTP'
                                  : 'Resend OTP in ${_formatDuration(_resendRemaining)}',
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _resendCount >= _maxOtpRequests
                                ? 'Resend limit reached.'
                                : 'You can resend again after the timer ends.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppColors.getTextSecondary(context),
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              onPressed:
                                  _isOtpValid && !isLoading ? _submitOtp : null,
                              style: AppButtonStyles.primary(context).merge(
                                ElevatedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                              ),
                              child:
                                  isLoading
                                      ? const SizedBox(
                                        height: 20,
                                        width: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color:
                                              AppButtonStyles
                                                  .disabledForeground,
                                        ),
                                      )
                                      : const Text(
                                        'Claim OTP',
                                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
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
          );
        },
      ),
    );
  }
}
