import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/src/auth/auth_error.dart';

/// Current authentication state of the visitor or member.
enum AuthStatus { signedOut, guest, signedInUnverified, signedInVerified }

/// Immutable session snapshot for the active visitor or member.
class AuthSession {
  const AuthSession({
    required this.status,
    this.userId,
    this.email,
    this.displayName,
    this.isFirstVisit = false,
  });

  const AuthSession.signedOut()
    : status = .signedOut,
      userId = null,
      email = null,
      displayName = null,
      isFirstVisit = false;

  final AuthStatus status;
  final String? userId;
  final String? email;
  final String? displayName;
  final bool isFirstVisit;

  bool get isSignedIn =>
      status == .signedInUnverified || status == .signedInVerified;

  bool get needsVerification => status == .signedInUnverified;
}

/// Identity-to-session contract; the app injects a tenant-neutral adapter.
abstract interface class AuthGateway {
  Future<AuthSession> signInWithEmail(String email, String password);
  Future<AuthSession> registerWithEmail(String email, String password);
  Future<void> sendPasswordReset(String email);
  Future<void> resendVerification();
  Future<AuthSession> continueAsGuest();
  Future<void> signOut();
}

/// Deterministic in-memory [AuthGateway] for tests and offline demo flows.
class FakeAuthGateway implements AuthGateway {
  @override
  Future<AuthSession> signInWithEmail(String email, String password) async {
    if (password == 'wrong-password') {
      throw const AuthException(
        .wrongPassword,
        rawMessage: '[firebase_auth/wrong-password] Invalid password.',
      );
    }
    return AuthSession(
      status: .signedInVerified,
      userId: 'demo-member',
      email: email,
      displayName: email.split('@').first,
    );
  }

  @override
  Future<AuthSession> registerWithEmail(String email, String password) async {
    if (password.length < 6) {
      throw const AuthException(.weakPassword);
    }
    return AuthSession(
      status: .signedInUnverified,
      userId: 'demo-new-member',
      email: email,
      displayName: email.split('@').first,
      isFirstVisit: true,
    );
  }

  @override
  Future<void> sendPasswordReset(String email) async {}

  @override
  Future<void> resendVerification() async {}

  @override
  Future<AuthSession> continueAsGuest() async =>
      const AuthSession(status: .guest);

  @override
  Future<void> signOut() async {}
}

final authGatewayProvider = Provider<AuthGateway>((ref) => FakeAuthGateway());
