import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';

/// Google's published x509 certificates for Firebase ID tokens.
const secureTokenCertificateUrl =
    'https://www.googleapis.com/robot/v1/metadata/x509/securetoken@system.gserviceaccount.com';

/// A Firebase ID token that passed signature and claim checks.
class FirebaseUser {
  /// Creates a user from the token [uid].
  const FirebaseUser(this.uid);

  /// Firebase `sub`, copied into the PowerSync subject.
  final String uid;
}

/// A Firebase ID token was missing, expired, or signed for someone else.
class FirebaseTokenException implements Exception {
  /// Creates a rejection. [message] is a short code, never the token.
  const FirebaseTokenException(this.message);

  /// Short reason, safe to return to the client.
  final String message;

  @override
  String toString() => 'FirebaseTokenException: $message';
}

/// The certificate document could not be loaded.
class CertificateFetchException implements Exception {
  /// Creates a fetch failure. [message] does not include response bodies.
  const CertificateFetchException(this.message);

  /// Short reason, safe to return to the client.
  final String message;

  @override
  String toString() => 'CertificateFetchException: $message';
}

/// Google's x509 certificates and the time they should be reloaded.
class SecureTokenCertificates {
  /// Creates a certificate set. [expiresAt] is when the cache is stale.
  const SecureTokenCertificates({required this.byKid, required this.expiresAt});

  /// `kid` to certificate PEM.
  final Map<String, String> byKid;

  /// Exclusive end of the cache window, from the response `max-age`.
  final DateTime expiresAt;
}

/// Checks a Firebase ID token with an injected certificate set and clock.
class FirebaseIdTokenVerifier {
  /// Creates a verifier for [projectId].
  ///
  /// [certificates] maps a token `kid` to an x509 PEM. [clock] defaults to
  /// the current time. `iss` must be `https://securetoken.google.com/<projectId>`.
  FirebaseIdTokenVerifier({
    required this.projectId,
    required this.certificates,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// Firebase project id (`aud`, and the last segment of `iss`).
  final String projectId;

  /// `kid` to certificate PEM. Tests pass this in so CI does not call Google.
  final Map<String, String> certificates;

  final DateTime Function() _clock;

  /// Returns the uid, or throws [FirebaseTokenException].
  FirebaseUser verify(String token) {
    if (token.split('.') case [
      final headerPart,
      final payloadPart,
      final signaturePart,
    ]) {
      return _verified(headerPart, payloadPart, signaturePart);
    }
    throw const FirebaseTokenException('malformed');
  }

  FirebaseUser _verified(
    String headerPart,
    String payloadPart,
    String signaturePart,
  ) {
    final header = _jsonObject(headerPart);
    if (header['alg'] != 'RS256') {
      throw const FirebaseTokenException('badAlgorithm');
    }
    final kid = header['kid'];
    final pem = kid is String ? certificates[kid] : null;
    if (pem == null) throw const FirebaseTokenException('unknownKey');
    final input = Uint8List.fromList(
      utf8.encode('$headerPart.$payloadPart'),
    );
    if (!_matches(pem, input, _b64Decode(signaturePart))) {
      throw const FirebaseTokenException('badSignature');
    }
    return _user(_jsonObject(payloadPart));
  }

  FirebaseUser _user(Map<String, Object?> payload) {
    if (payload['aud'] != projectId) {
      throw const FirebaseTokenException('badAudience');
    }
    if (payload['iss'] != 'https://securetoken.google.com/$projectId') {
      throw const FirebaseTokenException('badIssuer');
    }
    final now = _clock().toUtc().millisecondsSinceEpoch ~/ 1000;
    final exp = payload['exp'];
    if (exp is! int || exp <= now) {
      throw const FirebaseTokenException('expired');
    }
    // Zero skew, same clock second as exp. A claim equal to now is accepted.
    _requireNotAfter(payload['iat'], now, 'badIssuedAt');
    _requireNotAfter(payload['auth_time'], now, 'badAuthTime');
    final sub = payload['sub'];
    if (sub is! String || sub.isEmpty) {
      throw const FirebaseTokenException('missingSubject');
    }
    return FirebaseUser(sub);
  }
}

/// Rejects a missing, non-integer, or future claim.
///
/// [now] is unix seconds. A value equal to [now] is accepted.
void _requireNotAfter(Object? claim, int now, String code) {
  if (claim is! int || claim > now) throw FirebaseTokenException(code);
}

/// Loads `kid` to certificate PEM over IPv4.
///
/// Tests pass a local [url] so CI does not call Google. [client] replaces the
/// IPv4 client. The default target is [secureTokenCertificateUrl]. [timeout]
/// bounds the headers and the body. A missing or non-positive `max-age` is
/// cached for one hour. [clock] sets [SecureTokenCertificates.expiresAt].
Future<SecureTokenCertificates> fetchSecureTokenCertificates({
  Uri? url,
  HttpClient? client,
  DateTime Function()? clock,
  Duration timeout = const .new(seconds: 10),
}) async {
  final target = url ?? Uri.parse(secureTokenCertificateUrl);
  final http = client ?? _ipv4Client();
  final reading = _readCertificates(http, target, clock ?? DateTime.now);
  reading.ignore();
  try {
    return await reading.timeout(timeout);
  } on CertificateFetchException {
    rethrow;
  } on Exception {
    // TimeoutException, SocketException, HttpException, TlsException, and
    // ClientException. The owned client closes below so a later request
    // can retry.
    throw const CertificateFetchException('certificate fetch failed');
  } finally {
    if (client == null) http.close(force: true);
  }
}

Future<SecureTokenCertificates> _readCertificates(
  HttpClient http,
  Uri target,
  DateTime Function() clock,
) async {
  final request = await http.getUrl(target);
  final response = await request.close();
  final raw = await utf8.decoder.bind(response).join();
  if (response.statusCode != 200) {
    throw const CertificateFetchException('certificate fetch failed');
  }
  return SecureTokenCertificates(
    byKid: _certificateMap(_decodeCertificates(raw)),
    expiresAt: clock().toUtc().add(_certificateTtl(response)),
  );
}

Duration _certificateTtl(HttpClientResponse response) {
  final header = response.headers.value(HttpHeaders.cacheControlHeader);
  final match = header == null
      ? null
      : RegExp(r'max-age=(\d+)').firstMatch(header);
  final seconds = match == null ? null : int.tryParse(match[1]!);
  if (seconds == null || seconds <= 0) return const .new(hours: 1);
  return .new(seconds: seconds);
}

HttpClient _ipv4Client() {
  final http = HttpClient()..connectionTimeout = const .new(seconds: 10);
  http.connectionFactory = _ipv4Connect;
  return http;
}

/// Connects over IPv4. Direct HTTPS is wrapped with the request host as SNI,
/// because [HttpClient] does not upgrade a factory socket itself.
Future<ConnectionTask<Socket>> _ipv4Connect(
  Uri uri,
  String? proxyHost,
  int? proxyPort,
) async {
  final host = proxyHost ?? uri.host;
  final port = proxyPort ?? uri.port;
  final addresses = await InternetAddress.lookup(host, type: .IPv4);
  if (addresses.isEmpty) {
    throw const SocketException('no ipv4 address');
  }
  final address = addresses.first;
  if (uri.scheme == 'https' && proxyHost == null) {
    final tcp = await Socket.connect(
      address,
      port,
      timeout: const .new(seconds: 10),
    );
    return ConnectionTask.fromSocket(
      _secure(tcp, uri.host),
      tcp.destroy,
    );
  }
  return ConnectionTask.fromSocket(
    Socket.connect(address, port, timeout: const .new(seconds: 10)),
    () {},
  );
}

Future<Socket> _secure(Socket tcp, String host) async =>
    SecureSocket.secure(tcp, host: host);

Object? _decodeCertificates(String raw) {
  try {
    return jsonDecode(raw);
  } on FormatException {
    throw const CertificateFetchException('certificate document is not json');
  }
}

Map<String, String> _certificateMap(Object? decoded) {
  if (decoded is! Map) {
    throw const CertificateFetchException('certificate document is not a map');
  }
  final certs = <String, String>{};
  for (final MapEntry(:key, :value) in decoded.entries) {
    if (key is! String || value is! String) {
      throw const CertificateFetchException(
        'certificate document is not a map',
      );
    }
    certs[key] = value;
  }
  return certs;
}

bool _matches(String pem, Uint8List input, Uint8List signature) {
  try {
    return CryptoUtils.rsaVerify(_publicKey(pem), input, signature);
  } on FirebaseTokenException {
    rethrow;
  } on Object {
    return false;
  }
}

RSAPublicKey _publicKey(String certificatePem) {
  try {
    final hex = X509Utils.x509CertificateFromPem(
      certificatePem,
    ).tbsCertificate?.subjectPublicKeyInfo.bytes;
    if (hex == null || hex.isEmpty) {
      throw const FirebaseTokenException('badCertificate');
    }
    return CryptoUtils.rsaPublicKeyFromDERBytes(_hexToBytes(hex));
  } on FirebaseTokenException {
    rethrow;
  } on Object {
    throw const FirebaseTokenException('badCertificate');
  }
}

Uint8List _hexToBytes(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);

Map<String, Object?> _jsonObject(String part) {
  final decoded = _json(part);
  if (decoded is! Map) throw const FirebaseTokenException('malformed');
  return decoded.map((key, value) => MapEntry(key.toString(), value));
}

Object? _json(String part) {
  try {
    return jsonDecode(utf8.decode(_b64Decode(part)));
  } on FirebaseTokenException {
    rethrow;
  } on FormatException {
    throw const FirebaseTokenException('malformed');
  }
}

Uint8List _b64Decode(String value) {
  try {
    return base64Url.decode(base64Url.normalize(value));
  } on FormatException {
    throw const FirebaseTokenException('malformed');
  }
}
