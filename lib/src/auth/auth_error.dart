/// Normalized authentication error codes mapped to tenant-friendly copy.
enum AuthErrorCode {
  wrongPassword,
  userNotFound,
  emailAlreadyInUse,
  weakPassword,
  invalidEmail,
  tooManyRequests,
  networkError,
  userDisabled,
  requiresRecentLogin,
  unknown,
}

/// Auth failure carrying a normalized [code] without exposing raw provider text.
class AuthException implements Exception {
  const AuthException(this.code, {this.rawMessage});

  final AuthErrorCode code;
  final String? rawMessage;

  @override
  String toString() => 'AuthException($code)';
}

/// Maps every [AuthErrorCode] to tenant-friendly copy.
class AuthErrorCopy {
  const AuthErrorCopy({Map<AuthErrorCode, String>? overrides})
    : _overrides = overrides ?? const {};

  const AuthErrorCopy.tenantDefault() : _overrides = const {};

  final Map<AuthErrorCode, String> _overrides;

  String messageFor(AuthErrorCode code) =>
      _overrides[code] ?? _defaultMessage(code);

  String messageForException(AuthException error) => messageFor(error.code);

  static String _defaultMessage(AuthErrorCode code) => switch (code) {
    .wrongPassword =>
      'That password did not match. Please try again or reset it.',
    .userNotFound => 'We could not find an account with that email address.',
    .emailAlreadyInUse =>
      'An account with that email already exists. Try signing in instead.',
    .weakPassword =>
      'Please choose a stronger password with at least 8 characters.',
    .invalidEmail => 'Please enter a valid email address.',
    .tooManyRequests =>
      'Too many attempts right now. Please wait a moment and try again.',
    .networkError =>
      'We could not reach the sign-in service. Check your connection and try again.',
    .userDisabled =>
      'This account is currently paused. Please contact your community host.',
    .requiresRecentLogin => 'Please sign in again to complete this action.',
    .unknown => 'Something went wrong while signing in. Please try again.',
  };
}
