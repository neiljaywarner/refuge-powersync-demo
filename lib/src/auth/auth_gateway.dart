import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Maps a Firebase or gateway UID to a local demo persona ID.
String personaIdForFirebaseUid(String uid) {
  final normalized = uid.trim().toLowerCase();
  if (normalized.contains('sarah')) return 'sarah';
  if (normalized.contains('guest')) return 'guest';
  return 'david';
}

/// Minimal email/password auth gateway for the sign-in wall.
class AuthGateway {
  /// Creates an [AuthGateway].
  const AuthGateway();

  /// Signs in with [email] and [password] and returns the user UID.
  Future<String> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty || !trimmedEmail.contains('@')) {
      throw const FormatException('Enter a valid email address.');
    }
    if (password.isEmpty) {
      throw const FormatException('Enter your password.');
    }
    return trimmedEmail;
  }
}

/// Provides the active [AuthGateway].
final authGatewayProvider = Provider<AuthGateway>((ref) => const AuthGateway());
