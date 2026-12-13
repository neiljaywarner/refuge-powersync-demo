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
/// bounds the headers and the body. A missing `max-age` is cached for one
/// hour. `max-age=0` is immediately stale. [clock] sets
/// [SecureTokenCertificates.expiresAt]. [onBadCertificate] stays null in
/// production, so TLS hostname verification stays on.
Future<SecureTokenCertificates> fetchSecureTokenCertificates({
  Uri? url,
  HttpClient? client,
  DateTime Function()? clock,
  Duration timeout = const .new(seconds: 10),
  bool Function(X509Certificate certificate)? onBadCertificate,
}) async {
  final target = url ?? Uri.parse(secureTokenCertificateUrl);
  final http = client ?? _ipv4Client(onBadCertificate: onBadCertificate);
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
  if (seconds == null) return const .new(hours: 1);
  return .new(seconds: seconds);
}

HttpClient _ipv4Client({
  bool Function(X509Certificate certificate)? onBadCertificate,
}) {
  final http = HttpClient()..connectionTimeout = const .new(seconds: 10);
  http.connectionFactory = (uri, proxyHost, proxyPort) => _ipv4Connect(
    uri,
    proxyHost,
    proxyPort,
    onBadCertificate: onBadCertificate,
  );
  return http;
}

/// Connects over IPv4. Direct HTTPS is wrapped with the request host as SNI,
/// because [HttpClient] does not upgrade a factory socket itself.
Future<ConnectionTask<Socket>> _ipv4Connect(
  Uri uri,
  String? proxyHost,
  int? proxyPort, {
  bool Function(X509Certificate certificate)? onBadCertificate,
}) async {
  final host = proxyHost ?? uri.host;
  final port = proxyPort ?? uri.port;
  final addresses = await InternetAddress.lookup(host, type: .IPv4);
  if (addresses.isEmpty) {
    throw const SocketException('no ipv4 address');
  }
  final address = addresses.first;
  if (uri.scheme == 'https' && proxyHost == null) {
    return _tlsConnection(
      address,
      port,
      uri.host,
      onBadCertificate: onBadCertificate,
    );
  }
  return ConnectionTask.fromSocket(
    Socket.connect(address, port, timeout: const .new(seconds: 10)),
    () {},
  );
}

/// Upgrades [address]. [host] is the TLS name. Cancel closes the raw socket
/// while the handshake is still running.
///
/// [SecureSocket.secure] detaches that socket, and [Socket.destroy] then
/// returns without closing it. The raw socket is kept so cancel can close it.
Future<ConnectionTask<Socket>> _tlsConnection(
  InternetAddress address,
  int port,
  String host, {
  bool Function(X509Certificate certificate)? onBadCertificate,
}) async {
  final raw = await RawSocket.connect(
    address,
    port,
    timeout: const .new(seconds: 10),
  );
  var upgraded = false;
  final handshake =
      RawSecureSocket.secure(
        raw,
        host: host,
        onBadCertificate: onBadCertificate,
      ).then<Socket>((secure) {
        upgraded = true;
        return _TlsSocket(secure);
      });
  return ConnectionTask.fromSocket(handshake, () {
    if (upgraded) return;
    unawaited(raw.close().then<void>((_) {}, onError: (_, _) {}));
  });
}

/// Byte stream over a finished TLS socket. HttpClient writes the request here.
class _TlsSocket extends Stream<Uint8List> implements Socket {
  _TlsSocket(this._raw) {
    _raw.listen(
      _onEvent,
      onError: _fail,
      onDone: _finish,
    );
  }

  final RawSecureSocket _raw;
  final _incoming = StreamController<Uint8List>();
  final _done = Completer<void>();
  final _pending = <int>[];
  Encoding _encoding = utf8;
  var _finished = false;

  @override
  Encoding get encoding => _encoding;

  @override
  set encoding(Encoding value) => _encoding = value;

  @override
  StreamSubscription<Uint8List> listen(
    void Function(Uint8List event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _incoming.stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  void add(List<int> data) {
    _pending.addAll(data);
    _flush();
  }

  @override
  void write(Object? object) => add(_encoding.encode('$object'));

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      write(objects.join(separator));

  @override
  void writeln([Object? object = '']) => write('$object\n');

  @override
  void writeCharCode(int charCode) =>
      add(_encoding.encode(String.fromCharCode(charCode)));

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _fail(error, stackTrace);

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await for (final chunk in stream) {
      add(chunk);
    }
  }

  @override
  Future<void> flush() async => _flush();

  @override
  Future<void> close() async {
    _flush();
    await _raw.close();
    _finish();
  }

  @override
  void destroy() {
    unawaited(_raw.close().then<void>((_) {}, onError: (_, _) {}));
    _finish();
  }

  @override
  Future<void> get done => _done.future;

  @override
  int get port => _raw.port;

  @override
  int get remotePort => _raw.remotePort;

  @override
  InternetAddress get address => _raw.address;

  @override
  InternetAddress get remoteAddress => _raw.remoteAddress;

  @override
  bool setOption(SocketOption option, bool enabled) =>
      _raw.setOption(option, enabled);

  @override
  Uint8List getRawOption(RawSocketOption option) => _raw.getRawOption(option);

  @override
  void setRawOption(RawSocketOption option) => _raw.setRawOption(option);

  void _onEvent(RawSocketEvent event) {
    switch (event) {
      case RawSocketEvent.read:
        _read();
      case RawSocketEvent.write:
        _flush();
      case RawSocketEvent.readClosed:
      case RawSocketEvent.closed:
        _finish();
    }
  }

  void _read() {
    if (_finished) return;
    var chunk = _raw.read();
    while (chunk != null) {
      _incoming.add(chunk);
      chunk = _raw.read();
    }
  }

  void _flush() {
    while (_pending.isNotEmpty) {
      final wrote = _raw.write(_pending);
      if (wrote == 0) {
        _raw.writeEventsEnabled = true;
        return;
      }
      _pending.removeRange(0, wrote);
    }
  }

  void _fail(Object error, [StackTrace? stackTrace]) {
    if (_finished) return;
    _finished = true;
    if (!_incoming.isClosed) {
      _incoming.addError(error, stackTrace ?? StackTrace.current);
      unawaited(_incoming.close());
    }
    if (!_done.isCompleted) _done.completeError(error, stackTrace);
  }

  void _finish() {
    if (_finished) return;
    _finished = true;
    if (!_incoming.isClosed) unawaited(_incoming.close());
    if (!_done.isCompleted) _done.complete();
  }
}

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
