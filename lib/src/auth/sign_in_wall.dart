// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/src/auth/auth_error.dart';
import 'package:refuge_powersync_demo/src/auth/auth_session.dart';

/// Tenant-branded sign-in wall with email/password sign-in and guest skip.
class SignInWall extends HookConsumerWidget {
  const SignInWall({
    super.key,
    required this.tenantName,
    required this.onSessionChanged,
    this.errorCopy = const AuthErrorCopy.tenantDefault(),
  });

  final String tenantName;
  final ValueChanged<AuthSession> onSessionChanged;
  final AuthErrorCopy errorCopy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final emailController = useTextEditingController();
    final passwordController = useTextEditingController();
    final obscurePassword = useState(true);
    final isSubmitting = useState(false);
    final errorMessage = useState<String?>(null);
    final gateway = ref.watch(authGatewayProvider);

    Future<void> submitSignIn() async {
      if (isSubmitting.value) return;
      isSubmitting.value = true;
      errorMessage.value = null;
      try {
        final session = await gateway.signInWithEmail(
          emailController.text.trim(),
          passwordController.text,
        );
        if (!context.mounted) return;
        onSessionChanged(session);
      } on AuthException catch (e) {
        if (!context.mounted) return;
        errorMessage.value = errorCopy.messageForException(e);
      } catch (_) {
        if (!context.mounted) return;
        errorMessage.value = errorCopy.messageFor(.unknown);
      } finally {
        if (context.mounted) {
          isSubmitting.value = false;
        }
      }
    }

    Future<void> continueAsGuest() async {
      if (isSubmitting.value) return;
      isSubmitting.value = true;
      errorMessage.value = null;
      try {
        final session = await gateway.continueAsGuest();
        if (!context.mounted) return;
        onSessionChanged(session);
      } on AuthException catch (e) {
        if (!context.mounted) return;
        errorMessage.value = errorCopy.messageForException(e);
      } catch (_) {
        if (!context.mounted) return;
        errorMessage.value = errorCopy.messageFor(.unknown);
      } finally {
        if (context.mounted) {
          isSubmitting.value = false;
        }
      }
    }

    return Center(
      child: SingleChildScrollView(
        padding: const .all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: .circular(16),
              side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
            ),
            child: Padding(
              padding: const .all(24),
              child: Semantics(
                identifier: 'sign_in_wall',
                container: true,
                label: 'Welcome to $tenantName',
                explicitChildNodes: true,
                child: Column(
                  mainAxisSize: .min,
                  crossAxisAlignment: .stretch,
                  children: [
                    Text(
                      'Welcome to $tenantName',
                      style: Theme.of(context).textTheme.headlineSmall,
                      textAlign: .center,
                    ),
                    const SizedBox(height: 16),
                    Semantics(
                      identifier: 'sign_in_email_field',
                      textField: true,
                      label: 'Email',
                      hint: 'Enter the email address for this community account',
                      child: TextField(
                        key: const Key('sign_in_email_field'),
                        controller: emailController,
                        keyboardType: .emailAddress,
                        textInputAction: .next,
                        autofillHints: const [AutofillHints.email],
                        decoration: const InputDecoration(
                          labelText: 'Email',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Semantics(
                      identifier: 'sign_in_password_field',
                      textField: true,
                      label: 'Password',
                      hint: 'Enter the password for this community account',
                      child: TextField(
                        key: const Key('sign_in_password_field'),
                        controller: passwordController,
                        obscureText: obscurePassword.value,
                        textInputAction: .done,
                        onSubmitted: (_) => submitSignIn(),
                        autofillHints: const [AutofillHints.password],
                        decoration: InputDecoration(
                          labelText: 'Password',
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            key: const Key('sign_in_password_visibility_toggle'),
                            tooltip: obscurePassword.value ? 'Show password' : 'Hide password',
                            onPressed: () => obscurePassword.value = !obscurePassword.value,
                            icon: Icon(
                              obscurePassword.value
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (errorMessage.value != null) ...[
                      const SizedBox(height: 12),
                      Semantics(
                        identifier: 'sign_in_error_message',
                        liveRegion: true,
                        child: Text(
                          errorMessage.value!,
                          style: TextStyle(color: Theme.of(context).colorScheme.error),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Semantics(
                      identifier: 'sign_in_submit_button',
                      button: true,
                      enabled: !isSubmitting.value,
                      label: isSubmitting.value ? 'Signing in' : 'Sign in',
                      hint: 'Signs in with the email and password above',
                      child: FilledButton(
                        key: const Key('sign_in_submit_button'),
                        onPressed: isSubmitting.value ? null : submitSignIn,
                        child: isSubmitting.value
                            ? const SizedBox(
                                height: 18,
                                width: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Text('Sign in'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Semantics(
                      identifier: 'guest_skip_button',
                      button: true,
                      enabled: !isSubmitting.value,
                      label: 'Continue as guest',
                      hint: 'Continues without an email account',
                      child: TextButton(
                        key: const Key('guest_skip_button'),
                        onPressed: isSubmitting.value ? null : continueAsGuest,
                        child: const Text('Continue as guest'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
