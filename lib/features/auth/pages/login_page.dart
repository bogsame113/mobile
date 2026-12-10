import 'dart:async';
import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/constants/colors.dart';
import '../../../shared/widgets/contact_support_dialog.dart';
import '../../../features/home/pages/home_page.dart';
import '../bloc/auth_bloc.dart';
import '../bloc/auth_event.dart';
import '../bloc/auth_state.dart';
import '../widgets/auth_error_dialog.dart';
import '../widgets/reactivation_prompt_dialog.dart';
import '../../legal/pages/eula_page.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, this.launchUrlOverride});

  final SupportUrlLauncher? launchUrlOverride;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  static const String _rememberMeKey = 'remember_me';
  static const String _rememberedEmailKey = 'remembered_email';

  /// Set once the user has agreed to the EULA on this device, so the box is
  /// already ticked on later visits to the login page (and after logging out).
  static const String _eulaAcceptedKey = 'eula_accepted';

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _isPasswordVisible = false;
  bool _rememberMe = false;
  String? _emailError;
  String? _passwordError;
  bool _emailTouched = false;
  bool _passwordTouched = false;
  bool _eulaPromptOpen = false;
  bool _hasAcceptedEula = false;

  // Login attempt tracking
  int _loginAttempts = 0;
  bool _isLocked = false;
  int _lockoutSeconds = 30;
  Timer? _lockoutTimer;

  // Guards against stacking two reactivation prompts — a double Connect tap, or
  // the listener and the first-frame handler both firing for the same state.
  bool _reactivationPromptOpen = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadRememberedLogin());
    // When the root router re-mounts LoginPage directly onto a deactivated /
    // reactivation-failed state (the cold-start login path), BlocConsumer's
    // listener does NOT fire for the state that is already current at
    // subscription. Handle that already-current state once on the first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _handleAuthResultState(context.read<AuthBloc>().state);
    });
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _lockoutTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadRememberedLogin() async {
    final prefs = await SharedPreferences.getInstance();
    final rememberMe = prefs.getBool(_rememberMeKey) ?? false;
    final rememberedEmail = prefs.getString(_rememberedEmailKey) ?? '';
    final eulaAccepted = prefs.getBool(_eulaAcceptedKey) ?? false;

    if (!mounted) {
      return;
    }

    setState(() {
      _hasAcceptedEula = _hasAcceptedEula || eulaAccepted;
      _rememberMe = rememberMe;
      if (rememberMe && rememberedEmail.isNotEmpty) {
        _emailController.text = rememberedEmail;
      }
    });
  }

  Future<void> _persistRememberMe() async {
    final prefs = await SharedPreferences.getInstance();

    if (_rememberMe) {
      await prefs.setBool(_rememberMeKey, true);
      await prefs.setString(_rememberedEmailKey, _emailController.text.trim());
      return;
    }

    await prefs.remove(_rememberMeKey);
    await prefs.remove(_rememberedEmailKey);
  }

  void _togglePasswordVisibility() {
    setState(() {
      _isPasswordVisible = !_isPasswordVisible;
    });
  }

  String? _validateEmail(String? value) {
    if (value == null || value.isEmpty) {
      return 'The email address field is required.';
    }

    // Simple email validation
    final emailRegExp = RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$');
    if (!emailRegExp.hasMatch(value)) {
      return 'Please enter a valid email address.';
    }

    return null;
  }

  String? _validatePassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Password is required';
    }
    return null;
  }

  Future<void> _submitForm() async {
    if (_isLocked || !_hasAcceptedEula) {
      return;
    }

    setState(() {
      _emailTouched = true;
      _passwordTouched = true;
      _emailError = _validateEmail(_emailController.text);
      _passwordError = _validatePassword(_passwordController.text);
    });

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    context.read<AuthBloc>().add(
      AuthLoginEvent(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      ),
    );
  }

  Future<void> _openEulaForAcceptance() async {
    if (_eulaPromptOpen) {
      return;
    }

    var acceptedEula = false;
    _eulaPromptOpen = true;
    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder:
              (_) => EulaPage(
                onAgree: () {
                  acceptedEula = true;
                },
              ),
        ),
      );
    } finally {
      _eulaPromptOpen = false;
    }

    if (!mounted || !acceptedEula) {
      return;
    }

    setState(() {
      _hasAcceptedEula = true;
    });
    unawaited(_persistEulaAccepted(true));
  }

  void _toggleEulaAcceptance(bool? accepted) {
    if (accepted == null) return;
    setState(() {
      _hasAcceptedEula = accepted;
    });
    unawaited(_persistEulaAccepted(accepted));
  }

  Future<void> _persistEulaAccepted(bool accepted) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_eulaAcceptedKey, accepted);
    } catch (_) {
      // Remembering the choice is a convenience; the box stays ticked now.
    }
  }

  void _incrementLoginAttempt() {
    _loginAttempts++;
    if (_loginAttempts >= 3) {
      _lockAccount();
    }
  }

  void _lockAccount() {
    setState(() {
      _isLocked = true;
      _lockoutSeconds = 30;
    });

    _showLockoutDialog();

    _lockoutTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() {
        _lockoutSeconds--;
      });

      if (_lockoutSeconds <= 0) {
        _unlockAccount();
        timer.cancel();
      }
    });
  }

  void _unlockAccount() {
    setState(() {
      _isLocked = false;
      _loginAttempts = 0;
    });
  }

  // Show credentials error dialog
  void _showCredentialsErrorDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return const AuthErrorDialog(
          errorMessage: 'Email or password is incorrect.',
        );
      },
    );
  }

  void _showLoginErrorDialog(String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return AuthErrorDialog(
          errorMessage: message,
        );
      },
    );
  }

  /// Handles a terminal auth result — whether it arrives as a change (the
  /// BlocConsumer listener) or is already current when the root router re-mounts
  /// LoginPage directly onto it (the cold-start path, via [initState]'s
  /// first-frame callback). A re-mounted BlocConsumer does NOT fire its listener
  /// for the already-current state, so every result that a mid-login
  /// AuthLoadingState frame can swap LoginPage out and back onto — the credentials
  /// error, the deactivated prompt, and a reactivation failure — is routed here
  /// so it surfaces on both paths. AuthAuthenticatedState is intentionally not
  /// handled here: LoginPage is never mounted onto it (the router shows HomePage).
  void _handleAuthResultState(AuthState state) {
    if (state is AuthErrorState) {
      if (state.statusCode == 401) {
        _incrementLoginAttempt();
        // Only show credentials error dialog for 401
        _showCredentialsErrorDialog();
      } else {
        _showLoginErrorDialog(state.message);
      }
    } else if (state is AuthAccountDeactivatedState) {
      unawaited(_handleAccountDeactivated(state));
    } else if (state is AuthReactivationFailedState) {
      // Expired / already-used token, or a transient reactivation failure.
      // Surface the message; the user is already on login and can retry to
      // get a fresh token.
      _showLoginErrorDialog(state.message);
    }
  }

  /// Correct credentials on a deactivated account: offer the way back. The
  /// single-use token lives only for the length of this prompt — it is held on
  /// the [state], never written to storage. Declining (or dismissing) simply
  /// drops it and leaves the user on login, account still deactivated.
  Future<void> _handleAccountDeactivated(AuthAccountDeactivatedState state) async {
    if (_reactivationPromptOpen) {
      return;
    }
    _reactivationPromptOpen = true;
    final authBloc = context.read<AuthBloc>();
    try {
      final accepted = await ReactivationPromptDialog.show(context, message: state.message);
      if (!mounted || !accepted) {
        return;
      }
      authBloc.add(AuthReactivateRequested(reactivationToken: state.reactivationToken));
    } finally {
      _reactivationPromptOpen = false;
    }
  }

  void _showLockoutDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          backgroundColor: AppColors.getCardSurface(dialogContext),
          child: Container(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Builder(
                  builder:
                      (context) => Row(
                        children: [
                          Container(
                            decoration: BoxDecoration(
                              color: AppColors.errorColor(
                                context,
                              ).withAlpha(26),
                              shape: BoxShape.circle,
                            ),
                            padding: const EdgeInsets.all(6),
                            child: Icon(
                              Icons.error_outline,
                              color: AppColors.errorColor(context),
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            'Too many login attempts',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: AppColors.getTextPrimary(context),
                            ),
                          ),
                        ],
                      ),
                ),
                const SizedBox(height: 16),
                Builder(
                  builder:
                      (context) => Text(
                        'Please wait 30 seconds before trying again.',
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.getTextSecondary(context),
                        ),
                      ),
                ),
                const SizedBox(height: 20),
                Builder(
                  builder:
                      (context) => Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: Text(
                            'OK',
                            style: TextStyle(
                              color: AppColors.getPrimary(context),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: BlocConsumer<AuthBloc, AuthState>(
        listener: (context, state) {
          if (state is AuthAuthenticatedState) {
            // Reset login attempts on successful login
            _loginAttempts = 0;
            unawaited(_persistRememberMe());

            // Navigate to the home page
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(builder: (context) => const HomePage()),
            );
          } else {
            _handleAuthResultState(state);
          }
        },
        builder: (context, state) {
          return SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24.0),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Logo
                      Center(
                        child: Image.asset(
                          AppColors.logoPath,
                          width: 80,
                          height: 80,
                        ),
                      ),
                      const SizedBox(height: 32),

                      // Title
                      Builder(
                        builder:
                            (context) => Text(
                              'Sign in to your account',
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                                color: AppColors.getTextPrimary(context),
                              ),
                            ),
                      ),
                      const SizedBox(height: 8),

                      // Subtitle
                      Builder(
                        builder:
                            (context) => Text(
                              'Enter your details to get sign in to your account.',
                              style: TextStyle(
                                fontSize: 16,
                                color: AppColors.getTextSecondary(context),
                              ),
                            ),
                      ),
                      const SizedBox(height: 32),

                      // Email Field
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Builder(
                            builder:
                                (context) => Text(
                                  'Email Address',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.getTextPrimary(context),
                                  ),
                                ),
                          ),
                          const SizedBox(height: 8),
                          Builder(
                            builder:
                                (context) => TextFormField(
                                  controller: _emailController,
                                  decoration: InputDecoration(
                                    hintText: 'Enter your email address',
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide(
                                        color:
                                            _emailTouched && _emailError != null
                                                ? AppColors.errorColor(context)
                                                : AppColors.getDivider(context),
                                      ),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide(
                                        color:
                                            _emailTouched && _emailError != null
                                                ? AppColors.errorColor(context)
                                                : AppColors.getDivider(context),
                                        width: 1.0,
                                      ),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide(
                                        color:
                                            _emailTouched && _emailError != null
                                                ? AppColors.errorColor(context)
                                                : AppColors.getPrimary(context),
                                        width: 2.0,
                                      ),
                                    ),
                                    errorText:
                                        _emailTouched ? _emailError : null,
                                    errorStyle: TextStyle(
                                      color: AppColors.errorColor(context),
                                    ),
                                  ),
                                  keyboardType: TextInputType.emailAddress,
                                  textInputAction: TextInputAction.next,
                                  validator: _validateEmail,
                                  onChanged: (value) {
                                    if (_emailTouched) {
                                      setState(() {
                                        _emailError = _validateEmail(value);
                                      });
                                    }
                                  },
                                  onTap: () {
                                    if (!_emailTouched) {
                                      setState(() {
                                        _emailTouched = true;
                                      });
                                    }
                                  },
                                ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Password Field
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Builder(
                            builder:
                                (context) => Text(
                                  'Password',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.getTextPrimary(context),
                                  ),
                                ),
                          ),
                          const SizedBox(height: 8),
                          Builder(
                            builder:
                                (context) => TextFormField(
                                  controller: _passwordController,
                                  obscureText: !_isPasswordVisible,
                                  decoration: InputDecoration(
                                    hintText: 'Enter your password',
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide(
                                        color:
                                            _passwordTouched &&
                                                    _passwordError != null
                                                ? AppColors.errorColor(context)
                                                : AppColors.getDivider(context),
                                      ),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide(
                                        color:
                                            _passwordTouched &&
                                                    _passwordError != null
                                                ? AppColors.errorColor(context)
                                                : AppColors.getDivider(context),
                                        width: 1.0,
                                      ),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide(
                                        color:
                                            _passwordTouched &&
                                                    _passwordError != null
                                                ? AppColors.errorColor(context)
                                                : AppColors.getPrimary(context),
                                        width: 2.0,
                                      ),
                                    ),
                                    errorText:
                                        _passwordTouched
                                            ? _passwordError
                                            : null,
                                    errorStyle: TextStyle(
                                      color: AppColors.errorColor(context),
                                    ),
                                    suffixIcon: IconButton(
                                      icon: Icon(
                                        _isPasswordVisible
                                            ? Icons.visibility_off
                                            : Icons.visibility,
                                        color: AppColors.getTextHint(context),
                                      ),
                                      onPressed: _togglePasswordVisibility,
                                    ),
                                  ),
                                  validator: _validatePassword,
                                  onChanged: (value) {
                                    if (_passwordTouched) {
                                      setState(() {
                                        _passwordError = _validatePassword(
                                          value,
                                        );
                                      });
                                    }
                                  },
                                  onTap: () {
                                    if (!_passwordTouched) {
                                      setState(() {
                                        _passwordTouched = true;
                                      });
                                    }
                                  },
                                ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),

                      Builder(
                        builder:
                            (context) => Row(
                              children: [
                                Checkbox(
                                  value: _rememberMe,
                                  activeColor: AppColors.getPrimary(context),
                                  onChanged: (value) {
                                    setState(() {
                                      _rememberMe = value ?? false;
                                    });
                                  },
                                ),
                                Text(
                                  'Remember me',
                                  style: TextStyle(
                                    color: AppColors.getTextPrimary(context),
                                  ),
                                ),
                              ],
                            ),
                      ),

                      Builder(
                        builder:
                            (context) => InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: _openEulaForAcceptance,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Checkbox(
                                      value: _hasAcceptedEula,
                                      activeColor: AppColors.getPrimary(
                                        context,
                                      ),
                                      onChanged: _toggleEulaAcceptance,
                                    ),
                                    Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.only(top: 12),
                                        child: Text(
                                          'I agree to the End User License Agreement',
                                          style: TextStyle(
                                            color: AppColors.getPrimary(
                                              context,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                      ),
                      const SizedBox(height: 16),

                      // Sign In Button
                      Builder(
                        builder:
                            (context) => ElevatedButton(
                              onPressed:
                                  (state is AuthLoadingState ||
                                          _isLocked ||
                                          !_hasAcceptedEula)
                                      ? null
                                      : _submitForm,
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
                                  state is AuthLoadingState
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
                                      : _isLocked
                                      ? Text(
                                        'Try again in $_lockoutSeconds seconds',
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.bold,
                                        ),
                                        overflow: TextOverflow.visible,
                                        textAlign: TextAlign.center,
                                      )
                                      : const Text(
                                        'Connect',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                            ),
                      ),
                      const SizedBox(height: 8),

                      // Forgot Password
                      Builder(
                        builder:
                            (context) => Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  'Having trouble signing in?',
                                  style: TextStyle(
                                    color: AppColors.getTextPrimary(context),
                                  ),
                                ),
                                TextButton(
                                  onPressed: () {
                                    Navigator.of(
                                      context,
                                    ).pushNamed('/reset-password');
                                  },
                                  child: Text(
                                    'Reset Password',
                                    style: TextStyle(
                                      color: AppColors.getPrimary(context),
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                      ),

                      // Register Link
                      Builder(
                        builder:
                            (context) => Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  "Don't have an account?",
                                  style: TextStyle(
                                    color: AppColors.getTextPrimary(context),
                                  ),
                                ),
                                TextButton(
                                  onPressed: () {
                                    // Navigate to register page using named route
                                    Navigator.of(
                                      context,
                                    ).pushNamed('/register');
                                  },
                                  child: Text(
                                    'Sign Up',
                                    style: TextStyle(
                                      color: AppColors.getPrimary(context),
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                      ),
                      TextButton.icon(
                        onPressed: () => showContactSupportDialog(
                          context,
                          launchUrlOverride: widget.launchUrlOverride,
                        ),
                        icon: const Icon(Icons.support_agent_outlined),
                        label: const Text('Contact Support'),
                      ),
                      // Register Link
                      Builder(
                        builder:
                            (context) => Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'VERYFYD is an invite-only app.',
                              style: TextStyle(
                                color: AppColors.getTextSecondary(context),
                              ),
                            ),
                            Text(
                              'Ask a VERYFYD member to invite you',
                              style: TextStyle(
                                color: AppColors.getTextSecondary(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
