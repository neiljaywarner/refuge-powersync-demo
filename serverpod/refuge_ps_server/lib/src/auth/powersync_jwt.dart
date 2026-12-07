import 'dart:convert';

import 'package:crypto/crypto.dart';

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
