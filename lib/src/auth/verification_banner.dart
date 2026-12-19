// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:refuge_powersync_demo/src/auth/auth_session.dart';

/// Soft-gate banner shown to signed-in members who have not verified email.
class VerificationBanner extends StatelessWidget {
  const VerificationBanner({
    super.key,
    required this.session,
    required this.onResend,
  });

  final AuthSession session;
  final VoidCallback onResend;

  @override
  Widget build(BuildContext context) {
    if (!session.needsVerification) return const SizedBox.shrink();

    final colors = Theme.of(context).colorScheme;
    return Container(
      key: const Key('verification_banner'),
      width: double.infinity,
      padding: const .symmetric(horizontal: 16, vertical: 12),
      color: colors.secondaryContainer,
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Please verify your email (${session.email ?? 'your account'}). '
              'You can still browse and post.',
              style: TextStyle(color: colors.onSecondaryContainer),
            ),
          ),
          TextButton(
            key: const Key('resend_verification_button'),
            onPressed: onResend,
            child: const Text('Resend'),
          ),
        ],
      ),
    );
  }
}
