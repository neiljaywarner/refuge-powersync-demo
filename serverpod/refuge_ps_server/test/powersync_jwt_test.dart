import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:refuge_ps_server/src/auth/powersync_jwt.dart';
import 'package:test/test.dart';

void main() {
  const key = 'c2VjcmV0LWtleS1tYXRlcmlhbC0zMi1ieXRlcyE';

  test('mints an hs256 powersync jwt for the same uid', () {
    final token = signPowerSyncJwt(
      subject: 'uid-123',
      keyB64Url: key,
      now: DateTime.utc(2026, 12, 6, 12),
    );
    final parts = token.split('.');
    expect(parts, hasLength(3));
    final header = jsonDecode(utf8.decode(_b64(parts[0]))) as Map;
    final payload = jsonDecode(utf8.decode(_b64(parts[1]))) as Map;
    expect(header['alg'], 'HS256');
    expect(header['kid'], 'demo');
    expect(payload['sub'], 'uid-123');
    expect(payload['aud'], 'powersync');
    final mac = Hmac(
      sha256,
      _b64(key),
    ).convert(utf8.encode('${parts[0]}.${parts[1]}'));
    expect(_b64e(mac.bytes), parts[2]);
  });
}

List<int> _b64(String value) {
  final normalized = value.padRight(
    value.length + ((4 - value.length % 4) % 4),
    '=',
  );
  return base64Url.decode(normalized);
}

String _b64e(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
