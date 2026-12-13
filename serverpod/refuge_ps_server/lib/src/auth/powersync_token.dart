import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:refuge_ps_server/src/auth/firebase_id_token.dart';

/// JSON body and status for `POST /api/auth/token`.
class TokenHttpResult {
  /// Creates a response. [body] never contains the Firebase ID token.
  const TokenHttpResult(this.status, this.body);

  /// HTTP status code.
  final int status;

  /// JSON object returned to the client.
  final Map<String, Object?> body;
}

/// Signs an HS256 PowerSync JWT. [subject] is the Firebase uid.
///
/// The header `kid` is `demo` and `aud` is `powersync`. [keyB64Url] is the
/// raw key material in `PS_JWK_K`, not a JSON web key document. HS256
/// requires at least 32 decoded bytes. `infra/powersync/service.yaml`
/// checks that same audience, `kid`, and key. The subject is the Firebase
/// uid copied below.
///
/// This route accepts a Firebase ID token only. The gateway password login
/// stays on the gateway until a later removal (ADR 0006) and signs
/// `app_users.id`. Those rows are seeded as `maya`, `alex`, and `jordan`
/// (`infra/postgres/01-init.sql`). Serverpod does not grow a password
/// store, and this repository does not provision a Firebase uid equal to
/// those handles. This mint copies the Firebase `sub`. It does not map a
/// handle onto a uid. Sync compares stored sender and recipient ids with
/// `auth.user_id()`, which is this subject.
///
/// Gateway CRUD (`server/bin/server.dart`) verifies this same HS256 shape
/// and does not look up `app_users`. ADR 0006 keeps that shape until the
/// gateway is removed, so a Firebase uid can authorize `/api/crud/...`
/// there during the overlap. The gateway still requires `author_id` or
/// `sender_id` to equal `sub`. This route does not add CRUD.
String signPowerSyncJwt({
  required String subject,
  required String keyB64Url,
  DateTime? now,
  Duration ttl = const .new(hours: 1),
}) {
  final issued = (now ?? .now()).toUtc();
  final header = _b64Json({'alg': 'HS256', 'typ': 'JWT', 'kid': 'demo'});
  final payload = _b64Json({
    'sub': subject,
    'aud': 'powersync',
    'iat': issued.millisecondsSinceEpoch ~/ 1000,
    'exp': issued.add(ttl).millisecondsSinceEpoch ~/ 1000,
  });
  final signingInput = '$header.$payload';
  final mac = Hmac(sha256, _hmacKey(keyB64Url)).convert(
    utf8.encode(signingInput),
  );
  return '$signingInput.${_b64(mac.bytes)}';
}

/// Turns `{ "firebaseIdToken": "..." }` into `{ "token", "user": { "id" } }`.
///
/// Rejected tokens come back as 401. The Firebase token is not copied into
/// the body and is not logged.
TokenHttpResult issuePowerSyncToken({
  required String rawBody,
  required FirebaseIdTokenVerifier verifier,
  required String jwtKeyB64Url,
  DateTime? now,
}) {
  final firebaseIdToken = firebaseIdTokenField(rawBody);
  if (firebaseIdToken == null) {
    return const TokenHttpResult(400, {'error': 'firebaseIdToken is required'});
  }
  return _mint(firebaseIdToken, verifier, jwtKeyB64Url, now);
}

/// The `firebaseIdToken` string, or null when the body cannot be minted.
String? firebaseIdTokenField(String rawBody) {
  final decoded = _decode(rawBody);
  if (decoded case {'firebaseIdToken': final String firebaseIdToken}) {
    return firebaseIdToken;
  }
  return null;
}

TokenHttpResult _mint(
  String firebaseIdToken,
  FirebaseIdTokenVerifier verifier,
  String jwtKeyB64Url,
  DateTime? now,
) {
  if (!_validHmacKey(jwtKeyB64Url)) {
    return const TokenHttpResult(500, {'error': 'token mint unavailable'});
  }
  try {
    final user = verifier.verify(firebaseIdToken);
    // sub is the Firebase uid. Seeded gateway ids are maya, alex, and jordan.
    // Only Admin SDK createUser can choose a uid, and this repo has no such
    // call. member_private reads direct_messages where sender_id or
    // recipient_id equals auth.user_id(). That table has no seeded rows.
    // This route does not denylist those handles.
    return TokenHttpResult(200, {
      'token': signPowerSyncJwt(
        subject: user.uid,
        keyB64Url: jwtKeyB64Url,
        now: now,
      ),
      'user': {'id': user.uid},
    });
  } on FirebaseTokenException catch (error) {
    return TokenHttpResult(401, {'error': error.message});
  } on FormatException {
    return const TokenHttpResult(500, {'error': 'token mint unavailable'});
  }
}

Object? _decode(String rawBody) {
  if (rawBody.isEmpty) return null;
  try {
    return jsonDecode(rawBody);
  } on FormatException {
    return null;
  }
}

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

/// True when [keyB64Url] decodes to at least 32 bytes.
bool powerSyncSigningKeyAccepts(String keyB64Url) => _validHmacKey(keyB64Url);

/// HS256 key material. Fewer than 32 bytes, or undecodable text, is invalid.
bool _validHmacKey(String keyB64Url) {
  try {
    return _hmacKey(keyB64Url).length >= 32;
  } on FormatException {
    return false;
  }
}

/// [keyB64Url] is the JWK `k` value. `infra/powersync/service.yaml` passes
/// `PS_JWK_K` through as that field. PowerSync service 1.31.1 imports it
/// with `jose.importJWK`, which verifies a token for both the unpadded form
/// and the same value with `=` padding. Both decode to one key here.
/// Characters outside the base64url alphabet, including `%` escapes, are
/// rejected before [base64Url.normalize].
List<int> _hmacKey(String keyB64Url) {
  if (!_base64UrlKey(keyB64Url)) throw const FormatException('PS_JWK_K');
  final key = base64Url.decode(base64Url.normalize(keyB64Url));
  if (key.length < 32) throw const FormatException('PS_JWK_K');
  return key;
}

bool _base64UrlKey(String key) {
  if (key.isEmpty) return false;
  for (final unit in key.codeUnits) {
    final digit = unit >= 0x30 && unit <= 0x39;
    final upper = unit >= 0x41 && unit <= 0x5a;
    final lower = unit >= 0x61 && unit <= 0x7a;
    final url = unit == 0x2d || unit == 0x5f || unit == 0x3d;
    if (!digit && !upper && !lower && !url) return false;
  }
  return true;
}

String _b64Json(Map<String, Object?> value) =>
    _b64(utf8.encode(jsonEncode(value)));
