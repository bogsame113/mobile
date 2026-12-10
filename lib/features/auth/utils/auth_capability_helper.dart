import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:veryfyd/data/models/auth_models.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';

class AuthCapabilityHelper {
  const AuthCapabilityHelper._();

  static AuthCapabilities capabilitiesOf(BuildContext context) {
    final state = context.read<AuthBloc>().state;
    if (state is AuthAuthenticatedState) {
      return state.capabilities;
    }
    return const AuthCapabilities();
  }

  /// Level of the signed-in user, or null when not authenticated.
  static int? userLevelOf(BuildContext context) {
    final state = context.read<AuthBloc>().state;
    return state is AuthAuthenticatedState ? state.userLevel : null;
  }

  static bool hasAccess(
    BuildContext context,
    bool Function(AuthCapabilities capabilities) selector,
  ) {
    final capabilities = capabilitiesOf(context);
    return capabilities.hasFullUnlimitedSystemAccess || selector(capabilities);
  }

  static Future<void> showLevelRestrictionDialog(
    BuildContext context, {
    String? message,
  }) {
    return showDialog<void>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('Action unavailable'),
            content: Text(
              message == null
                  ? 'You cannot do this because of your current account level.'
                  : 'You cannot do this because of your current account level.\n\n$message',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('OK'),
              ),
            ],
          ),
    );
  }
}
