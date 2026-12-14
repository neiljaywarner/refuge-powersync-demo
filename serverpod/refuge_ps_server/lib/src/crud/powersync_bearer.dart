import 'dart:convert';

import 'package:crypto/crypto.dart';

/// `PS_JWK_K` is unset, empty, or not base64url, so the server must not listen.
final class MissingPowerSyncKeyException implements Exception {
  /// Creates the startup failure.
  const MissingPowerSyncKeyException([
    this.reason = 'PS_JWK_K is required',
  ]);

  /// Text for the process log.
  final String reason;

  @override
  String toString() => 'MissingPowerSyncKeyException: $reason';
}

/// Returns [key] when it can verify PowerSync tokens.
///
/// An empty key is a known HMAC secret. A value that is not unpadded
/// base64url, or that decodes to fewer than 32 bytes, fails the same way.
/// `+`, `/`, and `=` are rejected before decoding. Call this before
/// registering CRUD.
String requirePowerSyncKey(String? key) {
  if (key == null || key.isEmpty) {
    throw const MissingPowerSyncKeyException();
  }
  if (!_unpaddedBase64Url(key)) {
    throw const MissingPowerSyncKeyException('PS_JWK_K must be base64url');
  }
  final List<int> bytes;
  try {
    bytes = _b64Decode(key);
  } on FormatException {
    throw const MissingPowerSyncKeyException('PS_JWK_K must be base64url');
  }
  if (bytes.length < 32) {
    throw const MissingPowerSyncKeyException(
      'PS_JWK_K must decode to at least 32 bytes',
    );
  }
  return key;
}

bool _unpaddedBase64Url(String key) =>
    RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(key);

/// A PowerSync JWT could not be trusted.
final class JwtException implements Exception {
  /// Creates a JWT error.
  const JwtException(this.message);

  /// Short reason, safe to return to the client.
  final String message;

  @override
  String toString() => 'JwtException: $message';
}

/// Claims from a verified PowerSync JWT.
final class PowerSyncClaims {
  /// Creates claims for [subject].
  const PowerSyncClaims(this.subject);

  /// User id (`sub`).
  final String subject;
}

/// Checks an HS256 PowerSync bearer token (`aud` is `powersync`).
///
/// CRUD depends on this interface, not on the token-mint route. The default
/// [Hs256PowerSyncBearer] verifies `PS_JWK_K` on its own. Token mint can pass
/// its own verifier into the CRUD route without sharing route files.
abstract interface class PowerSyncBearerVerifier {
  /// Returns the trusted claims, or throws [JwtException].
  PowerSyncClaims verify({
    required String token,
    required String keyB64Url,
    DateTime? now,
  });
}

/// Standalone HS256 verifier for PowerSync tokens signed with `PS_JWK_K`.
final class Hs256PowerSyncBearer implements PowerSyncBearerVerifier {
  /// Creates the default verifier.
  const Hs256PowerSyncBearer();

  @override
  PowerSyncClaims verify({
    required String token,
    required String keyB64Url,
    DateTime? now,
  }) => verifyPowerSyncBearer(token: token, keyB64Url: keyB64Url, now: now);
}

/// Signs an HS256 JWT for PowerSync (`kid` is `demo`, `aud` is `powersync`).
String signPowerSyncBearer({
  required String subject,
  required String keyB64Url,
  DateTime? now,
  Duration ttl = const Duration(hours: 1),
}) {
  final issued = now ?? DateTime.now().toUtc();
  final header = _b64Json({'alg': 'HS256', 'typ': 'JWT', 'kid': 'demo'});
  final payload = _b64Json({
    'sub': subject,
    'aud': 'powersync',
    'iat': issued.millisecondsSinceEpoch ~/ 1000,
    'exp': issued.add(ttl).millisecondsSinceEpoch ~/ 1000,
  });
  final signingInput = '$header.$payload';
  final mac = Hmac(
    sha256,
    _b64Decode(keyB64Url),
  ).convert(utf8.encode(signingInput));
  return '$signingInput.${_b64(mac.bytes)}';
}

/// Verifies [token] with the same key material PowerSync uses.
PowerSyncClaims verifyPowerSyncBearer({
  required String token,
  required String keyB64Url,
  DateTime? now,
}) {
  if (keyB64Url.isEmpty) throw const JwtException('missingKey');
  final List<int> key;
  try {
    key = _b64Decode(keyB64Url);
  } on FormatException {
    throw const JwtException('missingKey');
  }
  final parts = token.split('.');
  if (parts.length != 3) throw const JwtException('malformed');
  final Object? header;
  try {
    header = jsonDecode(utf8.decode(_decodePart(parts[0])));
  } on FormatException {
    throw const JwtException('malformed');
  }
  if (header is! Map || header['alg'] != 'HS256') {
    throw const JwtException('badAlgorithm');
  }
  final mac = Hmac(sha256, key).convert(
    utf8.encode('${parts[0]}.${parts[1]}'),
  );
  if (!_fixedEquals(mac.bytes, _decodePart(parts[2]))) {
    throw const JwtException('badSignature');
  }
  final Object? payload;
  try {
    payload = jsonDecode(utf8.decode(_decodePart(parts[1])));
  } on FormatException {
    throw const JwtException('malformed');
  }
  if (payload is! Map) throw const JwtException('malformed');
  final iat = payload['iat'];
  if (iat is! int) throw const JwtException('missingIat');
  final exp = payload['exp'];
  final current =
      (now ?? DateTime.now().toUtc()).millisecondsSinceEpoch ~/ 1000;
  if (exp is! int || exp <= current) throw const JwtException('expired');
  final nbf = payload['nbf'];
  if (nbf != null && (nbf is! int || current < nbf)) {
    throw const JwtException('notYetValid');
  }
  if (!_powersyncAudience(payload['aud'])) {
    throw const JwtException('badAudience');
  }
  final sub = payload['sub'];
  if (sub is! String || sub.isEmpty) throw const JwtException('missingSubject');
  return PowerSyncClaims(sub);
}

/// PowerSync accepts a string audience or a list that contains it.
bool _powersyncAudience(Object? aud) => switch (aud) {
  'powersync' => true,
  List values => values.contains('powersync'),
  _ => false,
};

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

List<int> _decodePart(String value) {
  try {
    return _b64Decode(value);
  } on FormatException {
    throw const JwtException('malformed');
  }
}

List<int> _b64Decode(String value) {
  final normalized = value.padRight(
    value.length + ((4 - value.length % 4) % 4),
    '=',
  );
  return base64Url.decode(normalized);
}

String _b64Json(Map<String, Object?> value) =>
    _b64(utf8.encode(jsonEncode(value)));

bool _fixedEquals(List<int> left, List<int> right) {
  if (left.length != right.length) return false;
  var diff = 0;
  for (var i = 0; i < left.length; i++) {
    diff |= left[i] ^ right[i];
  }
  return diff == 0;
}
