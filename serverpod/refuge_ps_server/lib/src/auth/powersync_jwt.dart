import 'dart:convert';

import 'package:crypto/crypto.dart';

/// A PowerSync JWT could not be trusted.
class JwtException implements Exception {
  const JwtException(this.message);

  final String message;

  @override
  String toString() => 'JwtException: $message';
}

/// Claims from a verified PowerSync JWT.
class PowerSyncClaims {
  const PowerSyncClaims(this.subject);

  final String subject;
}

/// Checks an HS256 PowerSync JWT signed by [signPowerSyncJwt].
PowerSyncClaims verifyPowerSyncJwt({
  required String token,
  required String keyB64Url,
  DateTime? now,
}) {
  final parts = token.split('.');
  if (parts.length != 3) throw const JwtException('malformed');
  final mac = Hmac(sha256, _b64Decode(keyB64Url)).convert(
    utf8.encode('${parts[0]}.${parts[1]}'),
  );
  if (!_fixedEquals(mac.bytes, _b64Decode(parts[2]))) {
    throw const JwtException('badSignature');
  }
  final payload = jsonDecode(utf8.decode(_b64Decode(parts[1])));
  if (payload is! Map) throw const JwtException('malformed');
  final exp = payload['exp'];
  final current =
      (now ?? DateTime.now().toUtc()).millisecondsSinceEpoch ~/ 1000;
  if (exp is! int || exp < current) throw const JwtException('expired');
  if (payload['aud'] != 'powersync') throw const JwtException('badAudience');
  final sub = payload['sub'];
  if (sub is! String || sub.isEmpty) throw const JwtException('missingSubject');
  return PowerSyncClaims(sub);
}

/// Signs an HS256 PowerSync JWT. [sub] is the Firebase uid.
String signPowerSyncJwt({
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
    'exp': issued.add(ttl).millisecondsSinceEpoch ~/ 1000,
  });
  final signingInput = '$header.$payload';
  final mac = Hmac(
    sha256,
    _b64Decode(keyB64Url),
  ).convert(utf8.encode(signingInput));
  return '$signingInput.${_b64(mac.bytes)}';
}

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

List<int> _b64Decode(String value) {
  final normalized = value.padRight(
    value.length + ((4 - value.length % 4) % 4),
    '=',
  );
  return base64Url.decode(normalized);
}

String _b64Json(Map<String, Object?> value) =>
    _b64(utf8.encode(jsonEncode(value)));

bool _fixedEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}
