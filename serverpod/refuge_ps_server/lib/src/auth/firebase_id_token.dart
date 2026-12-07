import 'dart:convert';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';

/// A Firebase ID token that passed signature and claim checks.
class FirebaseUser {
  const FirebaseUser(this.uid);

  /// Firebase `sub`, used as the PowerSync subject.
  final String uid;
}

/// A Firebase ID token was missing, expired, or signed for someone else.
class FirebaseTokenException implements Exception {
  const FirebaseTokenException(this.message);

  final String message;

  @override
  String toString() => 'FirebaseTokenException: $message';
}

/// Checks a Firebase ID token with an injected certificate set.
class FirebaseIdTokenVerifier {
  FirebaseIdTokenVerifier({
    required this.projectId,
    required this.certificates,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final String projectId;
  final Map<String, String> certificates;
  final DateTime Function() _clock;

  FirebaseUser verify(String token) {
    final parts = token.split('.');
    if (parts.length != 3) {
      throw const FirebaseTokenException('malformed');
    }
    final header = _jsonPart(parts[0]);
    if (header['alg'] != 'RS256') {
      throw const FirebaseTokenException('badAlgorithm');
    }
    final kid = header['kid'];
    if (kid is! String || !certificates.containsKey(kid)) {
      throw const FirebaseTokenException('unknownKey');
    }
    final publicKey = _publicKey(certificates[kid]!);
    final signingInput = utf8.encode('${parts[0]}.${parts[1]}');
    final signature = Uint8List.fromList(_b64Decode(parts[2]));
    final trusted = CryptoUtils.rsaVerify(
      publicKey,
      Uint8List.fromList(signingInput),
      signature,
    );
    if (!trusted) {
      throw const FirebaseTokenException('badSignature');
    }
    final payload = _jsonPart(parts[1]);
    final aud = payload['aud'];
    if (aud != projectId) {
      throw const FirebaseTokenException('badAudience');
    }
    if (payload['iss'] != 'https://securetoken.google.com/$projectId') {
      throw const FirebaseTokenException('badIssuer');
    }
    final exp = payload['exp'];
    final now = _clock().toUtc().millisecondsSinceEpoch ~/ 1000;
    if (exp is! int || exp < now) {
      throw const FirebaseTokenException('expired');
    }
    final sub = payload['sub'];
    if (sub is! String || sub.isEmpty) {
      throw const FirebaseTokenException('missingSubject');
    }
    return FirebaseUser(sub);
  }
}

RSAPublicKey _publicKey(String certificatePem) {
  final data = X509Utils.x509CertificateFromPem(certificatePem);
  final hex = data.tbsCertificate?.subjectPublicKeyInfo.bytes;
  if (hex == null || hex.isEmpty) {
    throw const FirebaseTokenException('badCertificate');
  }
  return CryptoUtils.rsaPublicKeyFromDERBytes(_hexBytes(hex));
}

Uint8List _hexBytes(String hex) {
  final bytes = <int>[];
  for (var i = 0; i < hex.length; i += 2) {
    bytes.add(int.parse(hex.substring(i, i + 2), radix: 16));
  }
  return Uint8List.fromList(bytes);
}

Map<String, Object?> _jsonPart(String part) {
  final decoded = jsonDecode(utf8.decode(_b64Decode(part)));
  if (decoded is! Map) {
    throw const FirebaseTokenException('malformed');
  }
  return decoded.map((key, value) => MapEntry(key.toString(), value));
}

List<int> _b64Decode(String value) {
  final normalized = value.padRight(
    value.length + ((4 - value.length % 4) % 4),
    '=',
  );
  return base64Url.decode(normalized);
}
