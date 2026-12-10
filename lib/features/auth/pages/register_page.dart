import 'dart:async';
import 'package:veryfyd/core/constants/app_button_styles.dart';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/constants/colors.dart';
import '../../../data/models/invitation_models.dart';
import '../../../data/repositories/invitation_repository.dart';
import '../bloc/email_verification_bloc.dart';
import '../bloc/email_verification_event.dart';
import '../bloc/email_verification_state.dart';
import '../bloc/registration_bloc.dart';
import '../bloc/registration_event.dart';
import '../bloc/registration_state.dart';
import '../../../features/auth/pages/login_page.dart';
import 'email_otp_verification_page.dart';
import '../widgets/email_already_registered_dialog.dart';
import '../widgets/otp_incorrect_dialog.dart';
import '../widgets/registration_complete_dialog.dart';
import '../widgets/registration_error_dialog.dart';
import '../../legal/legal_versions.dart';

enum _RegistrationStep { birthdate, email, details }

class RegisterPage extends StatefulWidget {
  const RegisterPage({
    super.key,
    this.invitationRepository,
    this.initialInviteCode,
  });

  /// Injectable for tests; falls back to a GetIt-backed repository at runtime.
  final InvitationRepository? invitationRepository;

  /// Invitation code from a scanned/tapped signup link; prefilled and
  /// validated on open.
  final String? initialInviteCode;

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _birthdateFormKey = GlobalKey<FormState>();
  final _emailFormKey = GlobalKey<FormState>();
  final _detailsFormKey = GlobalKey<FormState>();

  final _birthdateController = TextEditingController();
  final _emailController = TextEditingController();
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _inviteCodeController = TextEditingController();

  late final InvitationRepository _invitationRepository =
      widget.invitationRepository ?? InvitationRepository();
  bool _inviteChecking = false;
  InviteValidation? _inviteValidation;
  String? _inviteError;
  Timer? _inviteDebounce;

  /// Codes with a validate request in flight, so the same code is never sent
  /// twice at once; the response already on its way settles the status.
  final Set<String> _inviteInFlight = {};

  DateTime? _birthDate;
  String? _verifiedEmail;

  /// Proof of the OTP claim, sent once with the registration. Memory only.
  String? _claimToken;

  /// True from the moment Create is tapped until the bloc reports a result.
  bool _submitting = false;
  _RegistrationStep _step = _RegistrationStep.birthdate;
  String? selectedGender;
  final List<String> genderOptions = ['Male', 'Female', 'Prefer not to say'];

  bool _termsAccepted = false;
  bool _hasReadTerms = false;
  bool _hasReadPrivacy = false;
  bool _eulaAccepted = false;
  bool _legalConsentInProgress = false;
  bool _birthdateTouched = false;
  bool _emailTouched = false;
  bool _firstNameTouched = false;
  bool _lastNameTouched = false;
  bool _passwordTouched = false;
  bool _confirmPasswordTouched = false;
  bool _consentTouched = false;

  String? _birthdateError;
  String? _emailError;
  String? _firstNameError;
  String? _lastNameError;
  String? _passwordError;
  String? _confirmPasswordError;

  bool _isPasswordVisible = false;
  bool _isConfirmPasswordVisible = false;
  bool _otpDialogVisible = false;

  bool get _isEmailValid => _validateEmail(_emailController.text) == null;
  bool get _hasReadAllLegalDocuments => _hasReadTerms && _hasReadPrivacy;

  @override
  void initState() {
    super.initState();
    _passwordController.addListener(_validatePasswordRequirements);
    final initialInviteCode = widget.initialInviteCode?.trim() ?? '';
    if (initialInviteCode.isNotEmpty) {
      _inviteCodeController.text = initialInviteCode;
      _onInviteCodeChanged(initialInviteCode);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showRegistrationEula();
    });
  }

  @override
  void dispose() {
    _birthdateController.dispose();
    _emailController.dispose();
    _firstNameController.dispose();
    _lastNameController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _inviteCodeController.dispose();
    _inviteDebounce?.cancel();
    super.dispose();
  }

  int _calculateAge(DateTime date) {
    final today = DateTime.now();
    var age = today.year - date.year;
    if (today.month < date.month ||
        (today.month == date.month && today.day < date.day)) {
      age--;
    }
    return age;
  }

  String _formatDate(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$month/$day/${date.year}';
  }

  Future<void> _pickBirthdate() async {
    final selectedDate = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? DateTime(DateTime.now().year - 18),
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
    );

    if (selectedDate == null) {
      return;
    }

    setState(() {
      _birthDate = selectedDate;
      _birthdateController.text = _formatDate(selectedDate);
      _birthdateTouched = true;
      _birthdateError = _validateBirthdate(_birthdateController.text);
    });
  }

  String? _validateBirthdate(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Birthdate is required';
    }

    final parts = value.trim().split('/');
    if (parts.length != 3) {
      return 'Please enter a valid birthdate';
    }

    final month = int.tryParse(parts[0]);
    final day = int.tryParse(parts[1]);
    final year = int.tryParse(parts[2]);
    if (month == null || day == null || year == null) {
      return 'Please enter a valid birthdate';
    }

    final date = DateTime.tryParse(
      '$year-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}',
    );
    if (date == null) {
      return 'Please enter a valid birthdate';
    }

    if (date.isAfter(DateTime.now())) {
      return 'Birthdate cannot be in the future';
    }

    if (_calculateAge(date) < 18) {
      return 'You must be 18 or older to create an account';
    }

    return null;
  }

  String? _validateEmail(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'The email address field is required.';
    }

    final emailRegExp = RegExp(r'^[\w\-.]+@([\w-]+\.)+[\w-]{2,4}$');
    if (!emailRegExp.hasMatch(value.trim())) {
      return 'Please enter a valid email address.';
    }

    return null;
  }

  String? _validateFirstName(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'First name is required';
    }
    return null;
  }

  String? _validateLastName(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Last name is required';
    }
    return null;
  }

  String? _validatePassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Password is required';
    }

    if (value.length < 8) {
      return 'Password must be at least 8 characters';
    }

    if (value.length > 12) {
      return 'Password must not exceed 12 characters';
    }

    if (!RegExp(r'[0-9]').hasMatch(value)) {
      return 'Password must contain at least one number';
    }

    if (!RegExp(r'[A-Z]').hasMatch(value)) {
      return 'Password must contain at least one uppercase letter';
    }

    if (!RegExp(r'[a-z]').hasMatch(value)) {
      return 'Password must contain at least one lowercase letter';
    }

    if (!RegExp(r'[!@#$%^&*(),.?":{}|<>]').hasMatch(value)) {
      return 'Password must contain at least one special character';
    }

    return null;
  }

  String? _validateConfirmPassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Please confirm your password';
    }

    if (value != _passwordController.text) {
      return 'Passwords do not match';
    }

    return null;
  }

  void _validatePasswordRequirements() {
    setState(() {});
  }

  void _showUnderageDialog() {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder:
          (dialogContext) => Dialog(
            backgroundColor: AppColors.getCardSurface(dialogContext),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: AppColors.getPrimary(dialogContext).withAlpha(26),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.verified_user_outlined,
                      size: 56,
                      color: AppColors.getPrimary(dialogContext),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    "You're not eligible yet",
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: AppColors.getTextPrimary(dialogContext),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'You must be 18 or older to create your own account. Please ask your parent or guardian to create an account for you.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.5,
                      color: AppColors.getTextSecondary(dialogContext),
                    ),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      style: AppButtonStyles.primary(dialogContext).merge(
                        ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                      child: const Text('Go Back'),
                    ),
                  ),
                ],
              ),
            ),
          ),
    );
  }

  void _moveToEmailStep() {
    setState(() {
      _step = _RegistrationStep.email;
    });
  }

  void _goToLogin() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (context) => const LoginPage()),
    );
  }

  void _goBackOneStep() {
    // Back is blocked while a registration is in flight, so no newer claim can
    // exist when its response arrives (see the RegistrationBloc listener).
    if (context.read<RegistrationBloc>().state is RegistrationLoadingState) {
      return;
    }
    setState(() {
      _verifiedEmail = null;
      _claimToken = null;
      _step = switch (_step) {
        _RegistrationStep.details => _RegistrationStep.email,
        _RegistrationStep.email => _RegistrationStep.birthdate,
        _RegistrationStep.birthdate => _RegistrationStep.birthdate,
      };
    });
  }

  void _handleHeaderBack() {
    if (_step == _RegistrationStep.birthdate) {
      _goToLogin();
      return;
    }
    _goBackOneStep();
  }

  void _showRegistrationEula() {
    if (context.read<RegistrationBloc>().state is RegistrationSuccessState) {
      return;
    }
    Navigator.of(context).pushNamed(
      '/eula',
      arguments: {
        'onAgree': () {
          if (!mounted) return;
          setState(() => _eulaAccepted = true);
        },
        'onDecline': () {
          if (mounted) _goToLogin();
        },
      },
    );
  }

  /// Whether the entered invitation code has validated as usable. `hasCapacity`
  /// is a real bool whenever `valid` is true; the `!= false` guard just keeps a
  /// null (never sent by the backend for a valid code) from blocking.
  bool get _inviteAccepted =>
      _inviteValidation?.valid == true &&
      _inviteValidation?.hasCapacity != false;

  /// Length of a full invitation code (auth-service `TOKEN_LENGTH`).
  static const int _inviteCodeLength = 12;

  void _onInviteCodeChanged(String value) {
    _inviteDebounce?.cancel();
    final code = value.trim();
    // A code still being typed is not checked: every check counts against the
    // IP rate limit, so validating each typing pause would exhaust it before
    // the code is complete.
    if (code.length < _inviteCodeLength) {
      setState(() {
        _inviteChecking = false;
        _inviteValidation = null;
        _inviteError = null;
      });
      return;
    }
    setState(() {
      _inviteChecking = true;
      _inviteError = null;
      // Drop the previous code's result: it must not keep the gate "accepted"
      // while the field now holds a different, not-yet-validated code.
      _inviteValidation = null;
    });
    // Debounced so we don't fire the IP-rate-limited validate on every keystroke.
    _inviteDebounce = Timer(const Duration(milliseconds: 400), () {
      _validateInviteCode(code);
    });
  }

  Future<void> _validateInviteCode(String code) async {
    if (code.isEmpty) {
      setState(() {
        _inviteChecking = false;
        _inviteValidation = null;
        _inviteError = null;
      });
      return;
    }
    setState(() {
      _inviteChecking = true;
      _inviteError = null;
    });
    if (!_inviteInFlight.add(code)) return;
    try {
      final result = await _invitationRepository.validateInviteCode(code);
      // Discard a response the field has moved past (out-of-order landing, or the
      // field was edited/cleared while this call was in flight) so a stale result
      // can't paint over the current input or leave the gate falsely accepted.
      if (!mounted || code != _inviteCodeController.text.trim()) return;
      setState(() {
        _inviteValidation = result;
        _inviteChecking = false;
      });
    } catch (_) {
      if (!mounted || code != _inviteCodeController.text.trim()) return;
      setState(() {
        _inviteChecking = false;
        _inviteValidation = null;
        _inviteError =
            'Unable to verify the invitation code. Please try again.';
      });
    } finally {
      _inviteInFlight.remove(code);
    }
  }

  void _submitBirthdate() {
    setState(() {
      _birthdateTouched = true;
      _birthdateError = _validateBirthdate(_birthdateController.text);
    });

    if (!_eulaAccepted ||
        !(_birthdateFormKey.currentState?.validate() ?? false)) {
      if (_birthDate != null && _calculateAge(_birthDate!) < 18) {
        _showUnderageDialog();
      }
      return;
    }

    if (_birthDate == null || _calculateAge(_birthDate!) < 18) {
      _showUnderageDialog();
      return;
    }

    if (!_inviteAccepted) {
      final code = _inviteCodeController.text.trim();
      if (code.isEmpty) {
        setState(() {
          _inviteError = 'An invitation code is required to register.';
        });
      } else if (_inviteValidation == null) {
        // No verdict for this code yet (the last check failed, or the code was
        // too short to be checked while typing): check it now. The result only
        // updates the status; advancing takes another tap, so the step never
        // changes while the birthdate can still be edited mid-check.
        _inviteDebounce?.cancel(); // this check replaces any still-pending one
        _validateInviteCode(code);
      }
      // Otherwise the code was rejected and the reason is already on screen.
      return;
    }

    _moveToEmailStep();
  }

  Future<bool> _openLegalDocument(
    String routeName,
    VoidCallback markAsRead,
  ) async {
    var accepted = false;
    await Navigator.of(context).pushNamed(
      routeName,
      arguments: {
        'onAgree': () {
          accepted = true;
        },
      },
    );
    if (!mounted || !accepted) return false;
    setState(() {
      final hadReadAllLegalDocuments = _hasReadAllLegalDocuments;
      markAsRead();
      if (!hadReadAllLegalDocuments && _hasReadAllLegalDocuments) {
        _termsAccepted = true;
      }
    });
    return true;
  }

  Future<void> _acceptLegalConsent(bool? value) async {
    if (_legalConsentInProgress) return;
    setState(() {
      _consentTouched = true;
      _termsAccepted = false;
    });
    if (value != true) return;

    setState(() {
      _legalConsentInProgress = true;
      _hasReadTerms = false;
      _hasReadPrivacy = false;
    });
    try {
      final acceptedTerms = await _openLegalDocument(
        '/terms-conditions',
        () => _hasReadTerms = true,
      );
      if (!mounted || !acceptedTerms) return;
      await _openLegalDocument('/privacy-policy', () => _hasReadPrivacy = true);
    } finally {
      if (mounted) setState(() => _legalConsentInProgress = false);
    }
  }

  void _submitEmail() {
    setState(() {
      _emailTouched = true;
      _emailError = _validateEmail(_emailController.text);
    });

    if (!(_emailFormKey.currentState?.validate() ?? false)) {
      return;
    }

    context.read<EmailVerificationBloc>().add(
      EmailOtpRequested(emailAddress: _emailController.text.trim()),
    );
  }

  bool _isEmailAlreadyRegisteredMessage(String message) {
    final normalized = message.toLowerCase();
    return normalized.contains('email already registered') ||
        normalized.contains('already associated with an account');
  }

  void _showEmailAlreadyRegisteredDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return EmailAlreadyRegisteredDialog(
          onGoToSignIn: () {
            Navigator.of(dialogContext).pop();
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(builder: (context) => const LoginPage()),
            );
          },
          onEditEmail: () {
            setState(() {
              _step = _RegistrationStep.email;
              _emailTouched = true;
            });
          },
        );
      },
    );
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
          },
        );
      },
    );
  }

  void _showRegistrationCompleteDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return RegistrationCompleteDialog(
          onCompleteRegistration: () {
            Navigator.of(dialogContext).pop();
            if (!mounted) {
              return;
            }
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(builder: (context) => const LoginPage()),
            );
          },
        );
      },
    );
  }

  Future<void> _openOtpVerificationPage(String emailAddress) async {
    if (_otpDialogVisible) {
      return;
    }

    _otpDialogVisible = true;
    final claimToken = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => EmailOtpVerificationPage(emailAddress: emailAddress),
      ),
    );

    if (!mounted) {
      return;
    }

    setState(() {
      _otpDialogVisible = false;
      if (claimToken != null && claimToken.isNotEmpty) {
        _verifiedEmail = emailAddress;
        _claimToken = claimToken;
        _step = _RegistrationStep.details;
      }
    });
    if (claimToken != null && claimToken.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not verify your email. Please request a new code.'),
        ),
      );
    }
  }

  void _submitDetails() {
    setState(() {
      _firstNameTouched = true;
      _lastNameTouched = true;
      _passwordTouched = true;
      _confirmPasswordTouched = true;
      _consentTouched = true;

      _firstNameError = _validateFirstName(_firstNameController.text);
      _lastNameError = _validateLastName(_lastNameController.text);
      _passwordError = _validatePassword(_passwordController.text);
      _confirmPasswordError = _validateConfirmPassword(
        _confirmPasswordController.text,
      );
    });

    if (!(_detailsFormKey.currentState?.validate() ?? false) ||
        !_termsAccepted) {
      return;
    }

    _submitting = true;
    context.read<RegistrationBloc>().add(
      RegistrationSubmitEvent(
        firstName: _firstNameController.text.trim(),
        lastName: _lastNameController.text.trim(),
        birthDate: _birthDate?.toIso8601String() ?? '',
        gender: switch (selectedGender) {
          'Male' => 'Male',
          'Female' => 'Female',
          'Prefer not to say' => 'PreferNotToSay',
          _ => 'NotSet',
        },
        email: _verifiedEmail ?? _emailController.text.trim(),
        password: _passwordController.text,
        termsAccepted: _termsAccepted,
        termsVersion: LegalVersions.termsVersion,
        privacyVersion: LegalVersions.privacyVersion,
        inviteToken: _inviteCodeController.text.trim(),
        claimToken: _claimToken,
      ),
    );
  }

  Widget _buildLegalConsent(BuildContext context) {
    final legalLinkStyle = TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      minimumSize: const Size.fromHeight(48),
      alignment: Alignment.centerLeft,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              value: _termsAccepted,
              activeColor: AppColors.getPrimary(context),
              onChanged: _legalConsentInProgress ? null : _acceptLegalConsent,
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 12.0),
                child: Text(
                  'I have read and agree to:',
                  style: TextStyle(
                    color: AppColors.getTextSecondary(context),
                    fontSize: 14,
                    height: 1.4,
                  ),
                ),
              ),
            ),
          ],
        ),
        TextButton(
          onPressed:
              _legalConsentInProgress
                  ? null
                  : () => _openLegalDocument(
                    '/terms-conditions',
                    () => _hasReadTerms = true,
                  ),
          style: legalLinkStyle,
          child: Row(
            children: [
              const Text('Terms of Service'),
              const Spacer(),
              if (_hasReadTerms) const Icon(Icons.check_circle, size: 20),
            ],
          ),
        ),
        TextButton(
          onPressed:
              _legalConsentInProgress
                  ? null
                  : () => _openLegalDocument(
                    '/privacy-policy',
                    () => _hasReadPrivacy = true,
                  ),
          style: legalLinkStyle,
          child: Row(
            children: [
              const Text('Privacy Policy'),
              const Spacer(),
              if (_hasReadPrivacy) const Icon(Icons.check_circle, size: 20),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 12.0, top: 8.0),
          child: Text(
            'Veryfyd grants you a limited license to use the app for lawful personal use. Your posts, comments, media, profile details, communities, reports, and account activity must follow platform safety rules.',
            style: TextStyle(
              color: AppColors.getTextSecondary(context),
              fontSize: 14,
              height: 1.4,
            ),
          ),
        ),
        if (_consentTouched && !_hasReadAllLegalDocuments)
          Padding(
            padding: const EdgeInsets.only(left: 12.0, top: 4.0),
            child: Text(
              'Open both legal documents, read to the end, and tap Agree to continue.',
              style: TextStyle(
                color: AppColors.errorColor(context),
                fontSize: 14,
                height: 1.4,
              ),
            ),
          )
        else if (_consentTouched && !_termsAccepted)
          Padding(
            padding: const EdgeInsets.only(left: 12.0, top: 4.0),
            child: Text(
              'You must agree to the Terms of Service and Privacy Policy to continue.',
              style: TextStyle(
                color: AppColors.errorColor(context),
                fontSize: 14,
                height: 1.4,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildInviteStatus(BuildContext context) {
    String? text;
    Color color = AppColors.getTextSecondary(context);
    if (_inviteChecking) {
      text = 'Checking…';
    } else if (_inviteError != null) {
      text = _inviteError;
      color = AppColors.errorColor(context);
    } else if (_inviteValidation?.valid == false) {
      text = 'This invitation code is invalid.';
      color = AppColors.errorColor(context);
    } else if (_inviteValidation?.valid == true &&
        _inviteValidation?.hasCapacity == false) {
      text = 'This invitation code has reached its limit.';
      color = AppColors.errorColor(context);
    } else if (_inviteAccepted) {
      text = 'Invitation code applied';
      color = AppColors.getPrimary(context);
    }
    return SizedBox(
      height: 20,
      child:
          text == null
              ? const SizedBox.shrink()
              : Align(
                alignment: Alignment.centerLeft,
                child: Text(text, style: TextStyle(color: color, fontSize: 12)),
              ),
    );
  }

  Widget _buildLabel(BuildContext context, String text) {
    return Text(
      text,
      style: TextStyle(
        fontWeight: FontWeight.w500,
        color: AppColors.getTextPrimary(context),
      ),
    );
  }

  InputDecoration _buildDecoration(
    BuildContext context, {
    required String hintText,
    String? errorText,
    Widget? suffixIcon,
  }) {
    final hasError = errorText != null;
    return InputDecoration(
      hintText: hintText,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(
          color:
              hasError
                  ? AppColors.errorColor(context)
                  : AppColors.getDivider(context),
          width: 1,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(
          color:
              hasError
                  ? AppColors.errorColor(context)
                  : AppColors.getPrimary(context),
          width: 2,
        ),
      ),
      errorText: errorText,
      errorStyle: TextStyle(color: AppColors.errorColor(context)),
      suffixIcon: suffixIcon,
    );
  }

  InputDecoration _buildBirthdateDecoration(
    BuildContext context, {
    required String hintText,
    required bool hasError,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      hintText: hintText,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(
          color:
              hasError
                  ? AppColors.errorColor(context)
                  : AppColors.getDivider(context),
          width: 1,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(
          color:
              hasError
                  ? AppColors.errorColor(context)
                  : AppColors.getPrimary(context),
          width: 2,
        ),
      ),
      suffixIcon: suffixIcon,
    );
  }

  Widget _buildBirthdateStep(BuildContext context, bool isEmailLoading) {
    final error = _birthdateTouched ? _birthdateError : null;
    return Form(
      key: _birthdateFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "What's your date of birth?",
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: AppColors.getTextPrimary(context),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Please enter your birthdate to continue.',
            style: TextStyle(
              fontSize: 16,
              color: AppColors.getTextSecondary(context),
            ),
          ),
          const SizedBox(height: 48),
          _buildLabel(context, 'Birthdate'),
          const SizedBox(height: 8),
          TextFormField(
            controller: _birthdateController,
            readOnly: true,
            onTap: _pickBirthdate,
            decoration: _buildBirthdateDecoration(
              context,
              hintText: 'MM/DD/YYYY',
              hasError: error != null,
              suffixIcon: IconButton(
                onPressed: _pickBirthdate,
                icon: const Icon(Icons.calendar_today_outlined),
              ),
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 20,
            child:
                error == null
                    ? const SizedBox.shrink()
                    : Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        error,
                        style: TextStyle(
                          color: AppColors.errorColor(context),
                          fontSize: 12,
                        ),
                      ),
                    ),
          ),
          const SizedBox(height: 8),
          _buildLabel(context, 'Invitation code'),
          const SizedBox(height: 8),
          TextFormField(
            controller: _inviteCodeController,
            onChanged: _onInviteCodeChanged,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.none,
            decoration: _buildDecoration(
              context,
              hintText: 'Enter your invitation code',
            ),
          ),
          const SizedBox(height: 6),
          _buildInviteStatus(context),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              // Disabled while a code is being verified so Continue can't be
              // tapped mid-check (no silent no-op, and no acting on a stale result).
              onPressed:
                  (isEmailLoading || _inviteChecking) ? null : _submitBirthdate,
              style: AppButtonStyles.primary(context).merge(
                ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              child: const Text(
                'Continue',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: isEmailLoading ? null : _goToLogin,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.getCardSurface(context),
                foregroundColor: AppColors.getPrimary(context),
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: BorderSide(
                    color: AppColors.getPrimary(context).withAlpha(96),
                  ),
                ),
                elevation: 0,
                disabledBackgroundColor: AppColors.getCardSurface(
                  context,
                ).withAlpha(200),
              ),
              child: const Text(
                'Cancel',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmailStep(BuildContext context, bool isEmailLoading) {
    final error = _emailTouched ? _emailError : null;
    return Form(
      key: _emailFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Verify your email',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: AppColors.getTextPrimary(context),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Enter your email address and we will send you a verification code.',
            style: TextStyle(
              fontSize: 16,
              color: AppColors.getTextSecondary(context),
            ),
          ),
          const SizedBox(height: 48),
          _buildLabel(context, 'Email Address'),
          const SizedBox(height: 8),
          TextFormField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) {
              if (_isEmailValid && !isEmailLoading) {
                _submitEmail();
              }
            },
            onChanged: (value) {
              setState(() {
                _emailTouched = true;
                _emailError = _validateEmail(value);
              });
            },
            validator: _validateEmail,
            decoration: _buildDecoration(
              context,
              hintText: 'Enter your email address',
              errorText: error,
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _isEmailValid && !isEmailLoading ? _submitEmail : null,
              style: AppButtonStyles.primary(context).merge(
                ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              child:
                  isEmailLoading
                      ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppButtonStyles.disabledForeground,
                        ),
                      )
                      : const Text(
                        'Submit email',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () {
                setState(() {
                  _step = _RegistrationStep.birthdate;
                });
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.getCardSurface(context),
                foregroundColor: AppColors.getPrimary(context),
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: BorderSide(
                    color: AppColors.getPrimary(context).withAlpha(96),
                  ),
                ),
                elevation: 0,
                disabledBackgroundColor: AppColors.getCardSurface(
                  context,
                ).withAlpha(200),
              ),
              child: const Text(
                'Cancel',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailsStep(BuildContext context, bool isRegistrationLoading) {
    final verifiedEmail = _verifiedEmail ?? _emailController.text.trim();

    return Form(
      key: _detailsFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Create an account',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: AppColors.getTextPrimary(context),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Let’s create your account now and enjoy the features.',
            style: TextStyle(
              fontSize: 16,
              color: AppColors.getTextSecondary(context),
            ),
          ),
          const SizedBox(height: 24),
          if (verifiedEmail.isNotEmpty) ...[
            Text(
              'Verified email',
              style: TextStyle(
                fontWeight: FontWeight.w500,
                color: AppColors.getTextPrimary(context),
              ),
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.getDivider(context).withAlpha(40),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.getDivider(context)),
              ),
              child: Text(
                verifiedEmail,
                style: TextStyle(color: AppColors.getTextPrimary(context)),
              ),
            ),
            const SizedBox(height: 24),
          ],
          _buildLabel(context, 'First Name'),
          const SizedBox(height: 8),
          TextFormField(
            controller: _firstNameController,
            textInputAction: TextInputAction.next,
            validator: _validateFirstName,
            onChanged: (value) {
              if (_firstNameTouched) {
                setState(() {
                  _firstNameError = _validateFirstName(value);
                });
              }
            },
            onTap: () {
              if (!_firstNameTouched) {
                setState(() => _firstNameTouched = true);
              }
            },
            decoration: _buildDecoration(
              context,
              hintText: 'First Name',
              errorText: _firstNameTouched ? _firstNameError : null,
            ),
          ),
          const SizedBox(height: 16),
          _buildLabel(context, 'Last Name'),
          const SizedBox(height: 8),
          TextFormField(
            controller: _lastNameController,
            textInputAction: TextInputAction.next,
            validator: _validateLastName,
            onChanged: (value) {
              if (_lastNameTouched) {
                setState(() {
                  _lastNameError = _validateLastName(value);
                });
              }
            },
            onTap: () {
              if (!_lastNameTouched) {
                setState(() => _lastNameTouched = true);
              }
            },
            decoration: _buildDecoration(
              context,
              hintText: 'Last Name',
              errorText: _lastNameTouched ? _lastNameError : null,
            ),
          ),
          const SizedBox(height: 16),
          _buildLabel(context, 'Gender'),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            decoration: _buildDecoration(context, hintText: 'Select gender'),
            initialValue: selectedGender,
            items:
                genderOptions
                    .map(
                      (gender) => DropdownMenuItem<String>(
                        value: gender,
                        child: Text(gender),
                      ),
                    )
                    .toList(),
            onChanged: (value) {
              setState(() {
                selectedGender = value;
              });
            },
            validator: (value) {
              if (value == null || value.isEmpty) {
                return 'Please select a valid gender';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),
          _buildLabel(context, 'Password'),
          const SizedBox(height: 8),
          TextFormField(
            controller: _passwordController,
            obscureText: !_isPasswordVisible,
            textInputAction: TextInputAction.next,
            validator: _validatePassword,
            onChanged: (value) {
              if (_passwordTouched) {
                setState(() {
                  _passwordError = _validatePassword(value);
                });
              }
            },
            onTap: () {
              if (!_passwordTouched) {
                setState(() => _passwordTouched = true);
              }
            },
            decoration: _buildDecoration(
              context,
              hintText: 'Password',
              errorText: _passwordTouched ? _passwordError : null,
              suffixIcon: IconButton(
                onPressed: () {
                  setState(() {
                    _isPasswordVisible = !_isPasswordVisible;
                  });
                },
                icon: Icon(
                  _isPasswordVisible ? Icons.visibility_off : Icons.visibility,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          _buildLabel(context, 'Confirm Password'),
          const SizedBox(height: 8),
          TextFormField(
            controller: _confirmPasswordController,
            obscureText: !_isConfirmPasswordVisible,
            textInputAction: TextInputAction.done,
            validator: _validateConfirmPassword,
            onChanged: (value) {
              if (_confirmPasswordTouched) {
                setState(() {
                  _confirmPasswordError = _validateConfirmPassword(value);
                });
              }
            },
            onTap: () {
              if (!_confirmPasswordTouched) {
                setState(() => _confirmPasswordTouched = true);
              }
            },
            decoration: _buildDecoration(
              context,
              hintText: 'Confirm Password',
              errorText: _confirmPasswordTouched ? _confirmPasswordError : null,
              suffixIcon: IconButton(
                onPressed: () {
                  setState(() {
                    _isConfirmPasswordVisible = !_isConfirmPasswordVisible;
                  });
                },
                icon: Icon(
                  _isConfirmPasswordVisible
                      ? Icons.visibility_off
                      : Icons.visibility,
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),
          _buildLegalConsent(context),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: isRegistrationLoading ? null : _submitDetails,
              style: AppButtonStyles.primary(context).merge(
                ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              child:
                  isRegistrationLoading
                      ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppButtonStyles.disabledForeground,
                        ),
                      )
                      : const Text(
                        'Create an account',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'Already have an account?',
                style: TextStyle(color: AppColors.getTextPrimary(context)),
              ),
              TextButton(
                onPressed: () {
                  Navigator.of(context).pushReplacement(
                    MaterialPageRoute(builder: (context) => const LoginPage()),
                  );
                },
                child: Text(
                  'Sign In',
                  style: TextStyle(
                    color: AppColors.getPrimary(context),
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _step == _RegistrationStep.birthdate,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          _goBackOneStep();
        }
      },
      child: MultiBlocListener(
        listeners: [
          BlocListener<EmailVerificationBloc, EmailVerificationState>(
            listener: (context, state) async {
              if (state is EmailOtpSentState &&
                  _step == _RegistrationStep.email) {
                await _openOtpVerificationPage(state.emailAddress);
              } else if (state is EmailVerificationErrorState) {
                if (_otpDialogVisible) {
                  return;
                }
                final normalized = state.message.toLowerCase();
                if (normalized.contains('invalid otp') ||
                    normalized.contains('otp has been locked') ||
                    normalized.contains('otp has expired')) {
                  _showIncorrectOtpDialog(state.message);
                } else if (_step == _RegistrationStep.email &&
                    _isEmailAlreadyRegisteredMessage(state.message)) {
                  _showEmailAlreadyRegisteredDialog();
                } else if (_step == _RegistrationStep.email &&
                    state.statusCode == 429) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Too many code requests. Please try again later.',
                      ),
                    ),
                  );
                } else if (_step == _RegistrationStep.email &&
                    !_otpDialogVisible) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Unable to send OTP. Please check your connection.',
                      ),
                    ),
                  );
                } else {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(state.message)));
                }
              }
            },
          ),
          BlocListener<RegistrationBloc, RegistrationState>(
            listener: (context, state) {
              if (state is RegistrationSuccessState) {
                _submitting = false;
                _showRegistrationCompleteDialog();
              } else if (state is RegistrationErrorState) {
                final ownRequest = _submitting;
                _submitting = false;
                // Both blocs are app-wide: only the page whose own request is
                // in flight, on the details step, may step back to re-verify.
                // Back is blocked while loading, so no newer claim can exist
                // when that response arrives.
                if (state.claimRejected &&
                    ownRequest &&
                    _step == _RegistrationStep.details) {
                  setState(() {
                    _verifiedEmail = null;
                    _claimToken = null;
                    _step = _RegistrationStep.email;
                  });
                }
                showDialog(
                  context: context,
                  barrierDismissible: false,
                  builder: (BuildContext dialogContext) {
                    return RegistrationErrorDialog(errorMessage: state.message);
                  },
                );
              }
            },
          ),
        ],
        child: BlocBuilder<RegistrationBloc, RegistrationState>(
          builder: (context, registrationState) {
            return BlocBuilder<EmailVerificationBloc, EmailVerificationState>(
              builder: (context, emailState) {
                return Scaffold(
                  body: SafeArea(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 700),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 16),
                            Builder(
                              builder:
                                  (context) => Row(
                                    children: [
                                      IconButton(
                                        onPressed: _handleHeaderBack,
                                        icon: Icon(
                                          Icons.arrow_back_ios_new_rounded,
                                          color: AppColors.getTextPrimary(
                                            context,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                            ),
                            const SizedBox(height: 8),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 220),
                              child:
                                  _step == _RegistrationStep.birthdate
                                      ? _buildBirthdateStep(
                                        context,
                                        emailState
                                            is EmailVerificationLoadingState,
                                      )
                                      : _step == _RegistrationStep.email
                                      ? _buildEmailStep(
                                        context,
                                        emailState
                                            is EmailVerificationLoadingState,
                                      )
                                      : _buildDetailsStep(
                                        context,
                                        registrationState
                                            is RegistrationLoadingState,
                                      ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class OtpClaimDialog extends StatefulWidget {
  const OtpClaimDialog({
    super.key,
    required this.emailAddress,
    required this.resendCount,
    required this.onEditEmail,
    required this.onVerified,
    required this.onClosed,
  });

  final String emailAddress;
  final int resendCount;
  final VoidCallback onEditEmail;
  final ValueChanged<String> onVerified;
  final VoidCallback onClosed;

  @override
  State<OtpClaimDialog> createState() => _OtpClaimDialogState();
}

class _OtpClaimDialogState extends State<OtpClaimDialog> {
  static const Duration _resendCooldown = Duration(minutes: 5);
  static const int _maxOtpRequests = 3;

  final _otpController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _otpTouched = false;
  String? _otpError;
  int _resendCount = 0;
  Timer? _resendTimer;
  DateTime _resendAvailableAt = DateTime.now();

  bool get _isOtpValid => _validateOtp(_otpController.text) == null;
  bool get _isResendCoolingDown => DateTime.now().isBefore(_resendAvailableAt);
  bool get _canResend =>
      !_isResendCoolingDown && _resendCount < _maxOtpRequests;

  Duration get _resendRemaining {
    final remaining = _resendAvailableAt.difference(DateTime.now());
    return remaining.isNegative ? Duration.zero : remaining;
  }

  @override
  void initState() {
    super.initState();
    _resendCount = widget.resendCount;
    _startResendCooldown();
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _otpController.dispose();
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

  void _submitOtp(BuildContext context) {
    setState(() {
      _otpTouched = true;
      _otpError = _validateOtp(_otpController.text);
    });

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    context.read<EmailVerificationBloc>().add(
      EmailOtpSubmitted(
        emailAddress: widget.emailAddress,
        otp: _otpController.text.trim(),
      ),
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

  void _showIncorrectOtpDialog(BuildContext context, String message) {
    final attemptsRemaining = _extractAttemptsRemaining(message);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return OtpIncorrectDialog(
          attemptsRemaining: attemptsRemaining,
          onTryAgain: () {
            Navigator.of(dialogContext).pop();
          },
        );
      },
    );
  }

  InputDecoration _buildDecoration(
    BuildContext context, {
    required String hintText,
    String? errorText,
  }) {
    final hasError = errorText != null;
    return InputDecoration(
      hintText: hintText,
      counterText: '',
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(
          color:
              hasError
                  ? AppColors.errorColor(context)
                  : AppColors.getDivider(context),
          width: 1,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(
          color:
              hasError
                  ? AppColors.errorColor(context)
                  : AppColors.getPrimary(context),
          width: 2,
        ),
      ),
      errorText: errorText,
      errorStyle: TextStyle(color: AppColors.errorColor(context)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<EmailVerificationBloc, EmailVerificationState>(
      listener: (context, state) {
        if (state is EmailOtpClaimSuccessState) {
          Navigator.of(context).pop();
          widget.onVerified(state.claimToken);
        } else if (state is EmailOtpSentState) {
          setState(() {
            _resendCount = state.resendCount;
          });
          _startResendCooldown();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.message.isEmpty ? 'OTP sent' : state.message),
            ),
          );
        } else if (state is EmailVerificationErrorState) {
          final normalized = state.message.toLowerCase();
          if (normalized.contains('invalid otp') ||
              normalized.contains('otp has been locked') ||
              normalized.contains('otp has expired')) {
            _showIncorrectOtpDialog(context, state.message);
          } else {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(state.message)));
          }
        }
      },
      builder: (context, state) {
        final isLoading = state is EmailVerificationLoadingState;

        return Dialog(
          backgroundColor: AppColors.getCardSurface(context),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.topRight,
                    child: IconButton(
                      onPressed: () {
                        Navigator.of(context).pop();
                        widget.onEditEmail();
                        widget.onClosed();
                      },
                      icon: Icon(
                        Icons.close,
                        color: AppColors.getTextPrimary(context),
                      ),
                    ),
                  ),
                  Text(
                    'Enter verification code',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: AppColors.getTextPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'We sent a 6-digit code to ${widget.emailAddress}.',
                    style: TextStyle(
                      fontSize: 15,
                      color: AppColors.getTextSecondary(context),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Verification Code',
                    style: TextStyle(
                      fontWeight: FontWeight.w500,
                      color: AppColors.getTextPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _otpController,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    maxLength: 6,
                    onFieldSubmitted: (_) {
                      if (_isOtpValid && !isLoading) {
                        _submitOtp(context);
                      }
                    },
                    onChanged: (value) {
                      setState(() {
                        _otpTouched = true;
                        _otpError = _validateOtp(value);
                      });
                    },
                    validator: _validateOtp,
                    decoration: _buildDecoration(
                      context,
                      hintText: '000000',
                      errorText: _otpTouched ? _otpError : null,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed:
                        isLoading || !_canResend
                            ? null
                            : () {
                              context.read<EmailVerificationBloc>().add(
                                EmailOtpResent(
                                  emailAddress: widget.emailAddress,
                                ),
                              );
                            },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.getCardSurface(context),
                      foregroundColor: AppColors.getPrimary(context),
                      elevation: 0,
                      side: BorderSide(
                        color: AppColors.getPrimary(context).withAlpha(80),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      disabledBackgroundColor: AppColors.getCardSurface(
                        context,
                      ).withAlpha(180),
                      disabledForegroundColor: AppColors.getTextSecondary(
                        context,
                      ),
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
                  ElevatedButton(
                    onPressed:
                        _isOtpValid && !isLoading
                            ? () => _submitOtp(context)
                            : null,
                    style: AppButtonStyles.primary(context).merge(
                      ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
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
                                color: AppButtonStyles.disabledForeground,
                              ),
                            )
                            : const Text(
                              'Claim OTP',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
