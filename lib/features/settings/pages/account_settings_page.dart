import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/colors.dart';
import '../../../core/services/theme_service.dart';
import '../../../data/repositories/auth_repository.dart';
import '../../../shared/widgets/contact_support_dialog.dart';
import '../../../shared/widgets/top_bar.dart';
import '../../auth/bloc/auth_bloc.dart';
import '../../auth/bloc/auth_event.dart';
import 'change_password_page.dart';

class AccountSettingsPage extends StatefulWidget {
  const AccountSettingsPage({super.key, this.launchUrlOverride});

  final SupportUrlLauncher? launchUrlOverride;

  @override
  State<AccountSettingsPage> createState() => _AccountSettingsPageState();
}

class _AccountSettingsPageState extends State<AccountSettingsPage> {
  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeService>(
      builder:
          (context, themeService, child) => Scaffold(
            backgroundColor: AppColors.getBackground(context),
            appBar: const PreferredSize(
              preferredSize: Size.fromHeight(kToolbarHeight),
              child: TopBar(title: 'Account Settings', showBackButton: true, showMenuIcon: false),
            ),
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                children: [
                  // _buildSettingsItem(
                  //   context,
                  //   icon: Icons.security,
                  //   title: 'Security and account access',
                  //   subtitle: 'Manage your account\'s security.',
                  //   color: AppColors.getPrimary(context),
                  //   onTap: () {},
                  // ),
                  // const SizedBox(height: 16),
                  _buildSettingsItem(
                    context,
                    icon: Icons.lock_outline,
                    title: 'Change your password',
                    subtitle: 'Change your password at any time.',
                    color: AppColors.getTextPrimary(context),
                    onTap: () {
                      Navigator.push(context, MaterialPageRoute(builder: (context) => const ChangePasswordPage()));
                    },
                  ),
                  const SizedBox(height: 16),
                  _buildSettingsItem(
                    context,
                    icon: Icons.brightness_6_outlined,
                    title: 'Change Theme',
                    subtitle: 'Switch between light and dark mode.',
                    color: AppColors.getTextPrimary(context),
                    onTap: () {
                      _showThemeModeDialog(context);
                    },
                  ),
                  const SizedBox(height: 16),
                  _buildSettingsItem(
                    context,
                    icon: Icons.help_outline,
                    title: 'Help & Support',
                    subtitle: 'Contact the Veryfyd support team.',
                    color: AppColors.getTextPrimary(context),
                    onTap: () => showContactSupportDialog(
                      context,
                      launchUrlOverride: widget.launchUrlOverride,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildSettingsItem(
                    context,
                    icon: Icons.pause_circle_outline,
                    title: 'Deactivate account',
                    subtitle:
                        'Take a break. Your account is hidden and nothing is deleted — log back in anytime to reactivate.',
                    color: AppColors.error,
                    onTap: () {
                      _showDeactivateAccountDialog(context);
                    },
                  ),
                  const SizedBox(height: 16),
                  _buildSettingsItem(
                    context,
                    icon: Icons.delete_forever_outlined,
                    title: 'Delete account',
                    subtitle: "Permanently delete your account and data. This can't be undone.",
                    color: AppColors.error,
                    onTap: () {
                      _showDeleteAccountDialog(context);
                    },
                  ),
                ],
              ),
            ),
          ),
    );
  }

  Widget _buildSettingsItem(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    required VoidCallback onTap,
  }) {
    final isError = color == AppColors.error;
    final isPrimary = color == AppColors.getPrimary(context);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.getCardSurface(context),
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: AppColors.getTextPrimary(context).withValues(alpha: 0.05),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color:
                    isPrimary
                        ? AppColors.getPrimary(context)
                        : isError
                        ? AppColors.error.withValues(alpha: 0.1)
                        : AppColors.getSurface(context),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                icon,
                color:
                    isPrimary
                        ? AppColors.getBackground(context)
                        : isError
                        ? AppColors.error
                        : AppColors.getTextSecondary(context),
                size: 24,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: isError ? AppColors.error : AppColors.getTextPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(subtitle, style: TextStyle(fontSize: 14, color: AppColors.getTextSecondary(context))),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: AppColors.getTextHint(context)),
          ],
        ),
      ),
    );
  }

  void _showDeactivateAccountDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: AppColors.getCardSurface(context),
          title: Text('Deactivate account', style: TextStyle(color: AppColors.getTextPrimary(context))),
          content: Text(
            'Deactivating hides your account and logs you out. Nothing is deleted — log back in anytime to reactivate.',
            style: TextStyle(color: AppColors.getTextSecondary(context)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Cancel', style: TextStyle(color: AppColors.getTextSecondary(context))),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                _confirmDeactivateAccount(context);
              },
              child: Text('Deactivate', style: TextStyle(color: AppColors.errorColor(context))),
            ),
          ],
        );
      },
    );
  }

  void _confirmDeactivateAccount(BuildContext context) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: AppColors.getCardSurface(context),
          title: Text('Deactivate account?', style: TextStyle(color: AppColors.getTextPrimary(context))),
          content: Text(
            "You'll be signed out now. Log back in with the same email and password to reactivate — nothing is deleted.",
            style: TextStyle(color: AppColors.getTextSecondary(context)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Cancel', style: TextStyle(color: AppColors.getTextSecondary(context))),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                _deactivateAccount(context);
              },
              child: Text('Deactivate', style: TextStyle(color: AppColors.errorColor(context))),
            ),
          ],
        );
      },
    );
  }

  Future<void> _deactivateAccount(BuildContext context) async {
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final authBloc = context.read<AuthBloc>();
    final errorColor = AppColors.errorColor(context);

    try {
      await AuthRepository().deactivateAccount();
      if (!mounted) return;

      // Reuse the existing logout path so local tokens AND cached capabilities
      // are cleared — not just the in-memory session — then return to login.
      // Logging back in surfaces the reactivation prompt (#1959).
      authBloc.add(AuthLogoutEvent());
      navigator.pushReplacementNamed('/login');
    } on AuthException catch (e) {
      if (!mounted) return;

      // Any failure leaves the account untouched and the user signed in. The
      // repository crafts the right message per case — a 404 (pilot flag off)
      // reads as 'not available yet', a transient failure as a try-again — so
      // surface it directly rather than re-deriving copy here.
      scaffoldMessenger.showSnackBar(SnackBar(content: Text(e.message), backgroundColor: errorColor));
    } catch (_) {
      if (!mounted) return;

      scaffoldMessenger.showSnackBar(
        SnackBar(
          content: const Text("Couldn't deactivate your account. Please try again — your account is unchanged."),
          backgroundColor: errorColor,
        ),
      );
    }
  }

  void _showDeleteAccountDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: AppColors.getCardSurface(context),
          title: Text('Delete account', style: TextStyle(color: AppColors.getTextPrimary(context))),
          content: Text(
            "This permanently deletes your account and hides it from search. You won't be able to log in again, and this can't be undone or reactivated.",
            style: TextStyle(color: AppColors.getTextSecondary(context)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Cancel', style: TextStyle(color: AppColors.getTextSecondary(context))),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                _confirmAccountDeletion(context);
              },
              child: Text('Delete Account', style: TextStyle(color: AppColors.errorColor(context))),
            ),
          ],
        );
      },
    );
  }

  void _confirmAccountDeletion(BuildContext context) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: AppColors.getCardSurface(context),
          title: Text('Delete account permanently?', style: TextStyle(color: AppColors.getTextPrimary(context))),
          content: Text(
            "This permanently deletes your account, hides it from search, prevents future login, and logs you out. It can't be undone or reactivated.",
            style: TextStyle(color: AppColors.getTextSecondary(context)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Cancel', style: TextStyle(color: AppColors.getTextSecondary(context))),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                _deleteAccount(context);
              },
              child: Text('Delete permanently', style: TextStyle(color: AppColors.errorColor(context))),
            ),
          ],
        );
      },
    );
  }

  Future<void> _deleteAccount(BuildContext context) async {
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final authBloc = context.read<AuthBloc>();
    final errorColor = AppColors.errorColor(context);

    try {
      await AuthRepository().deleteAccount();
      if (!mounted) return;

      authBloc.add(AuthLogoutEvent());
      navigator.pushReplacementNamed('/login');
    } catch (_) {
      if (!mounted) return;

      scaffoldMessenger.showSnackBar(
        SnackBar(content: const Text('Failed to delete account. Please try again.'), backgroundColor: errorColor),
      );
    }
  }

  void _showThemeModeDialog(BuildContext context) {
    final themeService = context.read<ThemeService>();

    showDialog(
      context: context,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              backgroundColor: AppColors.getCardSurface(context),
              title: Text(
                'Change Theme',
                style: TextStyle(color: AppColors.getTextPrimary(context), fontSize: 20, fontWeight: FontWeight.w600),
              ),
              contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
              content: SizedBox(
                width: MediaQuery.of(context).size.width * 0.85,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildBrightnessModeOption(
                        context,
                        icon: Icons.light_mode,
                        title: 'Light Mode',
                        subtitle: 'Bright theme for daytime use',
                        mode: ThemeMode.light,
                        currentMode: themeService.themeMode,
                        onTap: () async {
                          await themeService.setThemeMode(ThemeMode.light);
                          setState(() {});
                        },
                      ),
                      const SizedBox(height: 8),
                      _buildBrightnessModeOption(
                        context,
                        icon: Icons.dark_mode,
                        title: 'Dark Mode',
                        subtitle: 'Easy on the eyes in low light',
                        mode: ThemeMode.dark,
                        currentMode: themeService.themeMode,
                        onTap: () async {
                          await themeService.setThemeMode(ThemeMode.dark);
                          setState(() {});
                        },
                      ),
                      const SizedBox(height: 8),
                      _buildBrightnessModeOption(
                        context,
                        icon: Icons.brightness_auto,
                        title: 'System Default',
                        subtitle: 'Follows your device settings',
                        mode: ThemeMode.system,
                        currentMode: themeService.themeMode,
                        onTap: () async {
                          await themeService.setThemeMode(ThemeMode.system);
                          setState(() {});
                        },
                      ),
                      const SizedBox(height: 16),

                      // Visual Preview
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppColors.getBackground(context),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.getDivider(context), width: 1),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.preview, size: 20, color: AppColors.getTextSecondary(context)),
                                const SizedBox(width: 8),
                                Text(
                                  'Preview',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.getTextSecondary(context),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppColors.getSurface(context),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: AppColors.getPrimary(context),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Icon(Icons.check, color: AppColors.getBackground(context), size: 24),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Sample Text',
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.getTextPrimary(context),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'This is how your theme looks',
                                          style: TextStyle(fontSize: 12, color: AppColors.getTextSecondary(context)),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    'Done',
                    style: TextStyle(color: AppColors.getPrimary(context), fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildBrightnessModeOption(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required ThemeMode mode,
    required ThemeMode currentMode,
    required VoidCallback onTap,
  }) {
    final isSelected = mode == currentMode;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.getPrimary(context).withValues(alpha: 0.1) : AppColors.getSurface(context),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppColors.getPrimary(context) : AppColors.getDivider(context),
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: isSelected ? AppColors.getPrimary(context) : AppColors.getCardSurface(context),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                icon,
                color: isSelected ? AppColors.getBackground(context) : AppColors.getTextSecondary(context),
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: isSelected ? AppColors.getPrimary(context) : AppColors.getTextPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(subtitle, style: TextStyle(fontSize: 12, color: AppColors.getTextSecondary(context))),
                ],
              ),
            ),
            if (isSelected) Icon(Icons.check_circle, color: AppColors.getPrimary(context), size: 24),
          ],
        ),
      ),
    );
  }
}
