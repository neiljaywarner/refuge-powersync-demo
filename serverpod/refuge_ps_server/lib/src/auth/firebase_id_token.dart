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
  ///
  /// [singleUse] is set only for an explicit `max-age=0` document. A
  /// positive lifetime that runs out while the body is read is not
  /// single-use.
  const SecureTokenCertificates({
    required this.byKid,
    required this.expiresAt,
    this.singleUse = false,
  });

  /// `kid` to certificate PEM.
  final Map<String, String> byKid;

  /// Exclusive end of the cache window, from the response `max-age`.
  final DateTime expiresAt;

  /// The fetching request may use this document once and must not cache it.
  final bool singleUse;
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
    final crit = header['crit'];
    if (crit != null && (crit is! List || crit.isNotEmpty)) {
      throw const FirebaseTokenException('badCritical');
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
    // Policy: do not check account disablement. `disabled` is a user-record
    // flag, not an ID token claim. A token issued before the account was
    // disabled stays verifiable until exp and can mint until then.
    // Immediate revocation needs the Admin SDK (tokensValidAfterTime).
    // This route verifies locally and does not call that API.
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

/// Certificate documents larger than this are rejected.
const certificateResponseMaxBytes = 64 * 1024;

/// Loads `kid` to certificate PEM over IPv4.
///
/// Tests pass a local [url] so CI does not call Google. [client] replaces the
/// IPv4 client. The default target is [secureTokenCertificateUrl]. [timeout]
/// bounds the headers and the body. A missing `max-age` is cached for one
/// hour. `max-age=0` is immediately stale. [clock] sets
/// [SecureTokenCertificates.expiresAt] from the response time. Freshness is
/// `max(apparent age, Age + response delay)`, so a `Date` older than `Age`
/// is not charged the delay again. Redirects are not followed. A non-200 or
/// a body over [certificateResponseMaxBytes] is dropped unread. The body is
/// read after that stamp. [onBadCertificate] stays null in production, so TLS hostname
/// verification stays on. [lookupIpv4] replaces DNS in tests. A timed-out
/// fetch aborts the request or the body read. An injected [client] stays
/// open. The supported VPS is IPv4-only, so this fetch does not wait for an
/// IPv6 address.
Future<SecureTokenCertificates> fetchSecureTokenCertificates({
  Uri? url,
  HttpClient? client,
  DateTime Function()? clock,
  // `.new` needs Dart 3.10. This package's SDK bound is 3.12.2.
  Duration timeout = const .new(seconds: 10),
  bool Function(X509Certificate certificate)? onBadCertificate,
  Future<List<InternetAddress>> Function(String host)? lookupIpv4,
}) async {
  final target = url ?? Uri.parse(secureTokenCertificateUrl);
  final ownsClient = client == null;
  final http =
      client ??
      _ipv4Client(onBadCertificate: onBadCertificate, lookup: lookupIpv4);
  final attempt = _CertificateRead(http, target, clock ?? DateTime.now);
  final reading = attempt.run();
  reading.ignore();
  try {
    return await reading.timeout(
      timeout,
      onTimeout: () {
        attempt.cancel();
        throw const CertificateFetchException('certificate fetch failed');
      },
    );
  } on CertificateFetchException {
    rethrow;
  } on Exception {
    // SocketException, HttpException, TlsException, and ClientException.
    // The owned client closes below so a later request can retry.
    attempt.cancel();
    throw const CertificateFetchException('certificate fetch failed');
  } finally {
    if (ownsClient) http.close(force: true);
  }
}

/// One certificate GET. [cancel] stops it without closing the [HttpClient].
class _CertificateRead {
  _CertificateRead(this._http, this._target, this._clock);

  final HttpClient _http;
  final Uri _target;
  final DateTime Function() _clock;
  HttpClientRequest? _request;
  StreamSubscription<List<int>>? _body;
  var _cancelled = false;

  Future<SecureTokenCertificates> run() async {
    final requestedAt = _clock().toUtc();
    final request = await _http.getUrl(_target);
    if (_cancelled) {
      request.abort(_cancelledFetch);
      throw _cancelledFetch;
    }
    request.followRedirects = false;
    request.persistentConnection = false;
    _request = request;
    final response = await request.close();
    if (_cancelled) {
      _drop(response);
      throw _cancelledFetch;
    }
    if (response.statusCode != 200) {
      _drop(response);
      throw _statusFetch;
    }
    if (response.contentLength > certificateResponseMaxBytes) {
      _drop(response);
      throw _sizeFetch;
    }
    final receivedAt = _clock().toUtc();
    final delay = receivedAt.difference(requestedAt);
    final fields = response.headers[HttpHeaders.cacheControlHeader] ?? const [];
    final repeated = _repeatedMaxAge(fields);
    final expiresAt = repeated
        ? receivedAt
        : receivedAt.add(
            _certificateTtl(
              response,
              receivedAt,
              delay.isNegative ? .zero : delay,
            ),
          );
    final bytes = BytesBuilder(copy: false);
    final done = Completer<void>();
    late final StreamSubscription<List<int>> subscription;
    subscription = response.listen(
      (chunk) {
        if (bytes.length + chunk.length > certificateResponseMaxBytes) {
          unawaited(subscription.cancel());
          if (!done.isCompleted) done.completeError(_sizeFetch);
          return;
        }
        bytes.add(chunk);
      },
      onError: done.completeError,
      onDone: done.complete,
      cancelOnError: true,
    );
    _body = subscription;
    try {
      await done.future;
    } finally {
      _body = null;
    }
    if (_cancelled) throw _cancelledFetch;
    return SecureTokenCertificates(
      byKid: _certificateMap(
        _decodeCertificates(utf8.decode(bytes.takeBytes())),
      ),
      expiresAt: expiresAt,
      singleUse: !repeated && _explicitZeroMaxAge(fields),
    );
  }

  void _drop(HttpClientResponse response) {
    final body = response.listen(null);
    unawaited(body.cancel());
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    // abort is a no-op once the response headers have arrived. The body
    // subscription cancel closes the incomplete response on this request.
    // The shared client's idle timeout stays unchanged.
    _request?.abort(_cancelledFetch);
    final body = _body;
    if (body != null) unawaited(body.cancel());
  }
}

const CertificateFetchException _cancelledFetch = .new(
  'certificate fetch failed',
);

const CertificateFetchException _statusFetch = .new('certificate status');

const CertificateFetchException _sizeFetch = .new('certificate too large');

Duration _certificateTtl(
  HttpClientResponse response,
  DateTime receivedAt,
  Duration responseDelay,
) {
  final seconds = _maxAgeSeconds(
    response.headers[HttpHeaders.cacheControlHeader] ?? const [],
  );
  if (seconds == null) return const .new(hours: 1);
  final elapsed = _initialAge(response, receivedAt, responseDelay);
  final lifetime = Duration(seconds: seconds);
  if (elapsed >= lifetime) return .zero;
  return lifetime - elapsed;
}

/// RFC 9111: `max(apparent_age, age_value + response_delay)`.
Duration _initialAge(
  HttpClientResponse response,
  DateTime receivedAt,
  Duration responseDelay,
) {
  final aged = Duration(seconds: _responseAge(response)) + responseDelay;
  final dated = _responseDate(response);
  if (dated == null) return aged;
  final apparent = receivedAt.difference(dated);
  if (apparent.isNegative || apparent <= aged) return aged;
  return apparent;
}

DateTime? _responseDate(HttpClientResponse response) {
  final header = response.headers.value(HttpHeaders.dateHeader);
  if (header == null) return null;
  try {
    return HttpDate.parse(header).toUtc();
  } on HttpException {
    return null;
  }
}

int _responseAge(HttpClientResponse response) {
  final header = response.headers.value(HttpHeaders.ageHeader);
  if (header == null) return 0;
  return int.tryParse(header.trim()) ?? 0;
}

/// Reads `max-age` by directive name from every Cache-Control field.
///
/// `s-maxage` does not match. One directive uses that value, and the last
/// one wins when the caller asks for seconds. A repeated directive is
/// stale instead, so a later value cannot extend the first. A missing
/// directive returns null so the caller keeps the one-hour fallback.
int? _maxAgeSeconds(List<String> fields) {
  int? seconds;
  for (final field in fields) {
    for (final part in field.split(',')) {
      final directive = part.trim().toLowerCase();
      const name = 'max-age=';
      if (!directive.startsWith(name)) continue;
      seconds = _maxAgeArgument(directive.substring(name.length).trim());
    }
  }
  return seconds;
}

/// Explicit `max-age=0`, including a quoted zero. An absent directive is not.
bool _explicitZeroMaxAge(List<String> fields) => _maxAgeSeconds(fields) == 0;

/// More than one `max-age` is stale and is not a one-use document.
bool _repeatedMaxAge(List<String> fields) {
  var count = 0;
  for (final field in fields) {
    for (final part in field.split(',')) {
      if (part.trim().toLowerCase().startsWith('max-age=')) count++;
    }
  }
  return count > 1;
}

/// `max-age=5` and `max-age="5"` are the same decimal.
int? _maxAgeArgument(String raw) {
  final quoted =
      raw.length >= 2 &&
      ((raw.startsWith('"') && raw.endsWith('"')) ||
          (raw.startsWith("'") && raw.endsWith("'")));
  final text = quoted ? raw.substring(1, raw.length - 1).trim() : raw;
  return int.tryParse(text);
}

HttpClient _ipv4Client({
  bool Function(X509Certificate certificate)? onBadCertificate,
  Future<List<InternetAddress>> Function(String host)? lookup,
}) {
  final http = HttpClient()..connectionTimeout = const .new(seconds: 10);
  final resolve = lookup ?? _lookupIpv4;
  http.connectionFactory = (uri, proxyHost, proxyPort) => _ipv4Connect(
    uri,
    proxyHost,
    proxyPort,
    onBadCertificate: onBadCertificate,
    lookup: resolve,
  );
  return http;
}

/// ADR 0006: the supported VPS is IPv4-only. Certificate egress is IPv4.
/// An IPv6-only path is not a supported deployment.
Future<List<InternetAddress>> _lookupIpv4(String host) =>
    InternetAddress.lookup(host, type: .IPv4);

/// Returns a task before DNS or TCP so a timeout can cancel the attempt.
///
/// Each IPv4 address is tried when the previous one refuses. Direct HTTPS
/// keeps [Uri.host] as the TLS name.
Future<ConnectionTask<Socket>> _ipv4Connect(
  Uri uri,
  String? proxyHost,
  int? proxyPort, {
  bool Function(X509Certificate certificate)? onBadCertificate,
  required Future<List<InternetAddress>> Function(String host) lookup,
}) {
  final session = _Ipv4Session(
    uri: uri,
    proxyHost: proxyHost,
    proxyPort: proxyPort,
    onBadCertificate: onBadCertificate,
    lookup: lookup,
  );
  return Future.value(session.task);
}

class _Ipv4Session {
  _Ipv4Session({
    required this.uri,
    required this.proxyHost,
    required this.proxyPort,
    required this.onBadCertificate,
    required this.lookup,
  }) {
    task = ConnectionTask.fromSocket(_open(), _cancel);
  }

  final Uri uri;
  final String? proxyHost;
  final int? proxyPort;
  final bool Function(X509Certificate certificate)? onBadCertificate;
  final Future<List<InternetAddress>> Function(String host) lookup;
  late final ConnectionTask<Socket> task;
  var _cancelled = false;
  ConnectionTask<RawSocket>? _rawConnect;
  ConnectionTask<Socket>? _plainConnect;
  RawSocket? _raw;
  Socket? _socket;

  void _cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _rawConnect?.cancel();
    _plainConnect?.cancel();
    final raw = _raw;
    if (raw != null) {
      unawaited(raw.close().then<void>((_) {}, onError: (_, _) {}));
    }
    _socket?.destroy();
  }

  Future<Socket> _open() async {
    final host = proxyHost ?? uri.host;
    final port = proxyPort ?? uri.port;
    final addresses = await lookup(host);
    if (_cancelled) throw const SocketException('connection cancelled');
    if (addresses.isEmpty) throw const SocketException('no ipv4 address');
    final secure = uri.scheme == 'https' && proxyHost == null;
    SocketException? refused;
    for (final address in addresses) {
      if (_cancelled) throw const SocketException('connection cancelled');
      try {
        if (secure) return await _tls(address, port, uri.host);
        return await _plain(address, port);
      } on SocketException catch (error) {
        if (_cancelled) rethrow;
        refused = error;
      }
    }
    throw refused ?? const SocketException('no ipv4 address');
  }

  Future<Socket> _plain(InternetAddress address, int port) async {
    final connecting = await Socket.startConnect(address, port);
    if (_cancelled) {
      connecting.cancel();
      throw const SocketException('connection cancelled');
    }
    _plainConnect = connecting;
    final socket = await connecting.socket;
    _plainConnect = null;
    if (_cancelled) {
      socket.destroy();
      throw const SocketException('connection cancelled');
    }
    _socket = socket;
    return socket;
  }

  Future<Socket> _tls(InternetAddress address, int port, String host) async {
    final connecting = await RawSocket.startConnect(address, port);
    if (_cancelled) {
      connecting.cancel();
      throw const SocketException('connection cancelled');
    }
    _rawConnect = connecting;
    final raw = await connecting.socket;
    _rawConnect = null;
    if (_cancelled) {
      unawaited(raw.close().then<void>((_) {}, onError: (_, _) {}));
      throw const SocketException('connection cancelled');
    }
    _raw = raw;
    try {
      final secure = await RawSecureSocket.secure(
        raw,
        host: host,
        onBadCertificate: onBadCertificate,
      );
      _raw = null;
      if (_cancelled) {
        unawaited(secure.close().then<void>((_) {}, onError: (_, _) {}));
        throw const SocketException('connection cancelled');
      }
      final socket = _TlsSocket(secure);
      _socket = socket;
      return socket;
    } on Object {
      _raw = null;
      if (!_cancelled) {
        unawaited(raw.close().then<void>((_) {}, onError: (_, _) {}));
      }
      rethrow;
    }
  }
}

/// Byte stream over a finished TLS socket. HttpClient writes the request here.
class _TlsSocket extends Stream<Uint8List> implements Socket {
  _TlsSocket(this._raw) {
    _raw.listen(
      _onEvent,
      onError: _fail,
      onDone: _finish,
    );
    // HttpClient reads the byte stream and does not listen to [done].
    unawaited(done.then<void>((_) {}, onError: (_, _) {}));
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
    // One error path. The byte stream keeps it visible to HttpClient.
    if (!_done.isCompleted) _done.complete();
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
