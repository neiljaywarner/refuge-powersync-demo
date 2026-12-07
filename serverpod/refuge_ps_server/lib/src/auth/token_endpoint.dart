import 'dart:convert';

import 'package:refuge_ps_server/src/auth/firebase_id_token.dart';
import 'package:refuge_ps_server/src/auth/powersync_jwt.dart';

/// JSON body and status for `POST /api/auth/token`.
class TokenHttpResult {
  const TokenHttpResult(this.status, this.body);

  final int status;
  final Map<String, Object?> body;
}

/// Turns a Firebase ID token into a PowerSync JWT for the same uid.
TokenHttpResult issuePowerSyncToken({
  required String rawBody,
  required FirebaseIdTokenVerifier verifier,
  required String jwtKeyB64Url,
  DateTime? now,
}) {
  Object? decoded;
  try {
    decoded = rawBody.isEmpty ? null : jsonDecode(rawBody);
  } on FormatException {
    return const TokenHttpResult(400, {'error': 'json object required'});
  }
  if (decoded is! Map || decoded['firebaseIdToken'] is! String) {
    return const TokenHttpResult(400, {'error': 'firebaseIdToken is required'});
  }
  try {
    final user = verifier.verify(decoded['firebaseIdToken'] as String);
    final token = signPowerSyncJwt(
      subject: user.uid,
      keyB64Url: jwtKeyB64Url,
      now: now,
    );
    return TokenHttpResult(200, {
      'token': token,
      'user': {'id': user.uid},
    });
  } on FirebaseTokenException catch (error) {
    return TokenHttpResult(401, {'error': error.message});
  }
}
