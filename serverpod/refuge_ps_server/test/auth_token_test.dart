import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';
import 'package:crypto/crypto.dart';
import 'package:refuge_ps_server/server.dart';
import 'package:refuge_ps_server/src/auth/firebase_id_token.dart';
import 'package:refuge_ps_server/src/auth/powersync_token.dart';
import 'package:refuge_ps_server/src/generated/serverpod.dart' as app;
import 'package:refuge_ps_server/src/web/routes/token_route.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

/// Fixed clock for every token in this file.
///
/// `.utc` needs Dart 3.10. This package's SDK bound is 3.12.2.
final DateTime now = .utc(2026, 12, 6, 12);

/// 32 decoded bytes. HS256 rejects anything shorter. Not a production secret.
const _key = 'c2VjcmV0LWtleS1tYXRlcmlhbC0zMi1ieXRlcyEhISE';

/// 31 decoded bytes. Used to prove the minter rejects a short key.
const _shortKey = 'c2VjcmV0LWtleS1tYXRlcmlhbC0zMS1ieXRlcyEhIQ';

/// Sentinel so a claim helper can tell "use now" from an explicit null.
const _keep = Object();

void main() {
  final savedOverrides = HttpOverrides.current;
  HttpOverrides.global = _DirectHttp();
  tearDownAll(() => HttpOverrides.global = savedOverrides);

  late RSAPrivateKey privateKey;
  late String certificate;

  setUpAll(() {
    // Test-only key, generated in process. CI does not call Google.
    final pair = CryptoUtils.generateRSAKeyPair();
    privateKey = pair.privateKey as RSAPrivateKey;
    final publicKey = pair.publicKey as RSAPublicKey;
    final csr = X509Utils.generateRsaCsrPem(
      const {'CN': 'test-firebase'},
      privateKey,
      publicKey,
    );
    certificate = X509Utils.generateSelfSignedCertificate(
      privateKey,
      csr,
      365,
    );
  });

  FirebaseIdTokenVerifier verifier() => FirebaseIdTokenVerifier(
    projectId: 'demo-project',
    certificates: {'test-key': certificate},
    clock: () => now,
  );

  String firebaseToken({
    String aud = 'demo-project',
    String iss = 'https://securetoken.google.com/demo-project',
    int? exp,
    String sub = 'uid-123',
    String kid = 'test-key',
    RSAPrivateKey? key,
    Object? iat = _keep,
    Object? authTime = _keep,
    List<Object?>? crit,
  }) {
    final claims = <String, Object?>{
      'sub': sub,
      'aud': aud,
      'iss': iss,
      'exp': exp ?? _seconds(now.add(const .new(hours: 1))),
    };
    _putClaim(claims, 'iat', iat);
    _putClaim(claims, 'auth_time', authTime);
    return _sign(key ?? privateKey, kid: kid, claims: claims, crit: crit);
  }

  SecureTokenCertificates certificateSet({DateTime? expiresAt}) =>
      SecureTokenCertificates(
        byKid: {'test-key': certificate},
        expiresAt: expiresAt ?? now.add(const .new(hours: 1)),
      );

  test('a valid firebase token yields its sub as the uid', () {
    expect(verifier().verify(firebaseToken()).uid, 'uid-123');
    expect(verifier().verify(firebaseToken(crit: const [])).uid, 'uid-123');
  });

  test('an unsupported critical header is rejected', () {
    expect(
      () => verifier().verify(firebaseToken(crit: const ['b64'])),
      throwsA(
        isA<FirebaseTokenException>().having(
          (error) => error.message,
          'message',
          'badCritical',
        ),
      ),
    );
  });

  test('a bad signature is rejected', () {
    expect(
      () => verifier().verify(_tamper(firebaseToken())),
      throwsA(isA<FirebaseTokenException>()),
    );
  });

  test('the wrong audience is rejected', () {
    expect(
      () => verifier().verify(firebaseToken(aud: 'other-project')),
      throwsA(isA<FirebaseTokenException>()),
    );
  });

  test('the wrong issuer is rejected', () {
    expect(
      () => verifier().verify(
        firebaseToken(iss: 'https://securetoken.google.com/other-project'),
      ),
      throwsA(isA<FirebaseTokenException>()),
    );
  });

  test('an expired token is rejected', () {
    expect(
      () => verifier().verify(
        firebaseToken(exp: _seconds(now.subtract(const .new(seconds: 5)))),
      ),
      throwsA(isA<FirebaseTokenException>()),
    );
  });

  test('a token without iat is rejected', () {
    expect(
      () => verifier().verify(firebaseToken(iat: null)),
      throwsA(_code('badIssuedAt')),
    );
  });

  test('a token issued in the future is rejected', () {
    expect(
      () => verifier().verify(
        firebaseToken(iat: _seconds(now.add(const .new(minutes: 5)))),
      ),
      throwsA(_code('badIssuedAt')),
    );
  });

  test('a non-integer iat is rejected', () {
    expect(
      () => verifier().verify(firebaseToken(iat: 1.5)),
      throwsA(_code('badIssuedAt')),
    );
  });

  test('a token without auth_time is rejected', () {
    expect(
      () => verifier().verify(firebaseToken(authTime: null)),
      throwsA(_code('badAuthTime')),
    );
  });

  test('a token with a future auth_time is rejected', () {
    expect(
      () => verifier().verify(
        firebaseToken(authTime: _seconds(now.add(const .new(minutes: 5)))),
      ),
      throwsA(_code('badAuthTime')),
    );
  });

  test('the minter returns an hs256 powersync jwt for that uid', () {
    final token = signPowerSyncJwt(
      subject: 'uid-123',
      keyB64Url: _key,
      now: now,
    );
    final [headerPart, payloadPart, signaturePart] = token.split('.');
    final header = _jsonMap(_b64Decode(headerPart));
    final payload = _jsonMap(_b64Decode(payloadPart));
    expect(header['alg'], 'HS256');
    expect(header['kid'], 'demo');
    expect(payload['sub'], 'uid-123');
    expect(payload['aud'], 'powersync');
    expect(payload['iat'], _seconds(now));
    expect(payload['exp'], _seconds(now.add(const .new(hours: 1))));
    expect(_b64Decode(_key), hasLength(32));
    final mac = Hmac(sha256, _b64Decode(_key)).convert(
      utf8.encode('$headerPart.$payloadPart'),
    );
    expect(_b64(mac.bytes), signaturePart);
  });

  test('padded and unpadded signing keys mint the same token', () {
    // service.yaml passes PS_JWK_K through as JWK k. PowerSync 1.31.1
    // jose.importJWK verifies both forms against the same HMAC bytes.
    final unpadded = signPowerSyncJwt(
      subject: 'uid-123',
      keyB64Url: _key,
      now: now,
    );
    final padded = signPowerSyncJwt(
      subject: 'uid-123',
      keyB64Url: '$_key=',
      now: now,
    );
    expect(padded, unpadded);
    expect(powerSyncSigningKeyAccepts(_key), isTrue);
    expect(powerSyncSigningKeyAccepts('$_key='), isTrue);
    expect(powerSyncSigningKeyAccepts('$_key%3D'), isFalse);
    expect(powerSyncSigningKeyAccepts(' $_key'), isFalse);
  });

  test(
    'post /api/auth/token returns the powersync jwt and the same uid',
    () async {
      final firebase = firebaseToken();
      final pod = _tokenPod();
      registerPowerSyncTokenRoute(
        pod,
        projectId: 'demo-project',
        jwtKeyB64Url: _key,
        loadCertificates: () async => certificateSet(),
        clock: () => now,
      );
      await pod.start();
      addTearDown(() => pod.shutdown(exitProcess: false));
      final port = pod.webServer.port!;

      final client = HttpClient();
      addTearDown(client.close);
      final request = await client.postUrl(
        Uri.parse('http://127.0.0.1:$port/api/auth/token'),
      );
      request.headers.contentType = .json;
      request.write(jsonEncode({'firebaseIdToken': firebase}));
      final response = await request.close();
      final raw = await utf8.decoder.bind(response).join();
      expect(response.statusCode, 200);
      final body = jsonDecode(raw);
      expect(body, isA<Map>());
      final map = body as Map;
      expect(map['user'], {'id': 'uid-123'});
      expect(raw.contains(firebase), isFalse);
      final token = map['token'] as String;
      final payload = _jsonMap(_b64Decode(token.split('.')[1]));
      expect(payload['sub'], 'uid-123');
      expect(payload['aud'], 'powersync');
      expect(_jsonMap(_b64Decode(token.split('.')[0]))['kid'], 'demo');
    },
  );

  test('an oversized upload is rejected before the body finishes', () async {
    var loads = 0;
    final pod = _tokenPod();
    registerPowerSyncTokenRoute(
      pod,
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      loadCertificates: () async {
        loads++;
        return certificateSet();
      },
      clock: () => now,
    );
    await pod.start();
    addTearDown(() => pod.shutdown(exitProcess: false));
    final port = pod.webServer.port!;
    final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
    addTearDown(socket.destroy);
    // relic_native reads a known body of at most 1 MiB before the route.
    // A declared length above that is streamed, so 413 can leave before
    // the client sends it. The route's own cap is still 16 KiB.
    final length = (1 << 20) + 1;
    socket.write(
      'POST /api/auth/token HTTP/1.1\r\n'
      'Host: 127.0.0.1\r\n'
      'Content-Type: application/json\r\n'
      'Content-Length: $length\r\n'
      'Connection: close\r\n'
      '\r\n',
    );
    await socket.flush();
    expect(await _statusCode(socket), 413);
    expect(loads, 0);
  });

  test('a withheld 32 KiB upload waits on adapter buffering', () async {
    var loads = 0;
    final pod = _tokenPod();
    registerPowerSyncTokenRoute(
      pod,
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      loadCertificates: () async {
        loads++;
        return certificateSet();
      },
      clock: () => now,
    );
    await pod.start();
    addTearDown(() => pod.shutdown(exitProcess: false));
    final port = pod.webServer.port!;
    final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
    addTearDown(socket.destroy);
    // 32 KiB is under the native adapter's 1 MiB inline body, so the route
    // is not called until those bytes arrive. 413 is not an early status.
    const length = 32 * 1024;
    socket.write(
      'POST /api/auth/token HTTP/1.1\r\n'
      'Host: 127.0.0.1\r\n'
      'Content-Type: application/json\r\n'
      'Content-Length: $length\r\n'
      'Connection: close\r\n'
      '\r\n',
    );
    await socket.flush();
    final collected = StringBuffer();
    final status = Completer<int>();
    final subscription = socket.listen((chunk) {
      collected.write(utf8.decode(chunk));
      final header = collected.toString();
      final lineEnd = header.indexOf('\r\n');
      if (lineEnd < 0 || status.isCompleted) return;
      status.complete(int.parse(header.substring(0, lineEnd).split(' ')[1]));
    });
    addTearDown(subscription.cancel);
    await Future<void>.delayed(const .new(milliseconds: 400));
    expect(status.isCompleted, isFalse);
    expect(loads, 0);
    socket.add(Uint8List(length));
    await socket.flush();
    expect(await status.future.timeout(const .new(seconds: 2)), 413);
    expect(loads, 0);
  });

  test('a withheld sub-cap upload waits on adapter buffering', () async {
    var loads = 0;
    final pod = _tokenPod();
    registerPowerSyncTokenRoute(
      pod,
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      loadCertificates: () async {
        loads++;
        return certificateSet();
      },
      clock: () => now,
      bodyTimeout: const .new(milliseconds: 200),
    );
    await pod.start();
    addTearDown(() => pod.shutdown(exitProcess: false));
    final port = pod.webServer.port!;
    final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
    addTearDown(socket.destroy);
    // 64 bytes is under both the 16 KiB route cap and the adapter's 1 MiB
    // inline body. The route's 200 ms timeout does not start until the
    // adapter finishes that read. The adapter then allows 30 seconds.
    const length = 64;
    socket.write(
      'POST /api/auth/token HTTP/1.1\r\n'
      'Host: 127.0.0.1\r\n'
      'Content-Type: application/json\r\n'
      'Content-Length: $length\r\n'
      'Connection: close\r\n'
      '\r\n',
    );
    await socket.flush();
    final collected = StringBuffer();
    final status = Completer<int>();
    final subscription = socket.listen((chunk) {
      collected.write(utf8.decode(chunk));
      final header = collected.toString();
      final lineEnd = header.indexOf('\r\n');
      if (lineEnd < 0 || status.isCompleted) return;
      status.complete(int.parse(header.substring(0, lineEnd).split(' ')[1]));
    });
    addTearDown(subscription.cancel);
    await Future<void>.delayed(const .new(milliseconds: 400));
    expect(status.isCompleted, isFalse);
    expect(loads, 0);
    socket.add(Uint8List(length));
    await socket.flush();
    expect(await status.future.timeout(const .new(seconds: 2)), 400);
    expect(loads, 0);
  });

  test('a stalled upload is rejected before the body finishes', () async {
    var loads = 0;
    final pod = _tokenPod();
    registerPowerSyncTokenRoute(
      pod,
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      loadCertificates: () async {
        loads++;
        return certificateSet();
      },
      clock: () => now,
      bodyTimeout: const .new(milliseconds: 200),
    );
    await pod.start();
    addTearDown(() => pod.shutdown(exitProcess: false));
    final port = pod.webServer.port!;
    final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
    addTearDown(socket.destroy);
    socket.write(
      'POST /api/auth/token HTTP/1.1\r\n'
      'Host: 127.0.0.1\r\n'
      'Content-Type: application/json\r\n'
      'Transfer-Encoding: chunked\r\n'
      'Connection: close\r\n'
      '\r\n'
      '2\r\n'
      '{}\r\n',
    );
    await socket.flush();
    expect(await _statusCode(socket), 408);
    expect(loads, 0);
  });

  test('a rejected firebase token is unauthorized and is not echoed', () {
    final firebase = _tamper(firebaseToken());
    final result = issuePowerSyncToken(
      rawBody: jsonEncode({'firebaseIdToken': firebase}),
      verifier: verifier(),
      jwtKeyB64Url: _key,
      now: now,
    );
    expect(result.status, 401);
    expect(result.body.containsKey('token'), isFalse);
    expect(jsonEncode(result.body).contains(firebase), isFalse);
  });

  test('a body without firebaseIdToken is rejected', () {
    final result = issuePowerSyncToken(
      rawBody: '{}',
      verifier: verifier(),
      jwtKeyB64Url: _key,
      now: now,
    );
    expect(result.status, 400);
  });

  test('a signing key shorter than 32 bytes is rejected', () {
    final result = issuePowerSyncToken(
      rawBody: jsonEncode({'firebaseIdToken': firebaseToken()}),
      verifier: verifier(),
      jwtKeyB64Url: _shortKey,
      now: now,
    );
    expect(result.status, 500);
    expect(result.body, {'error': 'token mint unavailable'});
    expect(
      () =>
          signPowerSyncJwt(subject: 'uid-123', keyB64Url: _shortKey, now: now),
      throwsFormatException,
    );
  });

  test('the token route accepts only post', () {
    final route = TokenRoute(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      loadCertificates: () async => certificateSet(),
      clock: () => now,
    );
    expect(route.methods, {Method.post});
  });

  test(
    'certificate fetch reads an injected document and does not call google',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) {
        request.response
          ..statusCode = 200
          ..headers.contentType = .json
          ..headers.set(HttpHeaders.cacheControlHeader, 'public, max-age=120')
          ..write(jsonEncode({'test-key': certificate}));
        unawaited(request.response.close());
      });

      final certs = await fetchSecureTokenCertificates(
        url: Uri.parse('http://127.0.0.1:${server.port}/certs'),
        clock: () => now,
      );
      expect(certs.byKid['test-key'], certificate);
      expect(certs.expiresAt, now.add(const .new(seconds: 120)));
    },
  );

  test('certificate freshness subtracts a nonzero Age header', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      request.response
        ..statusCode = 200
        ..headers.contentType = .json
        ..headers.set(HttpHeaders.cacheControlHeader, 'max-age=120')
        ..headers.set(HttpHeaders.ageHeader, '110')
        ..write(jsonEncode({'test-key': 'pem'}));
      unawaited(request.response.close());
    });
    final certs = await fetchSecureTokenCertificates(
      url: Uri.parse('http://127.0.0.1:${server.port}/certs'),
      clock: () => now,
    );
    expect(certs.expiresAt, now.add(const .new(seconds: 10)));
  });

  test('a Date header older than Age shortens certificate freshness', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      request.response
        ..statusCode = 200
        ..headers.contentType = .json
        ..headers.set(HttpHeaders.cacheControlHeader, 'max-age=120')
        ..headers.set(HttpHeaders.ageHeader, '10')
        ..headers.set(
          HttpHeaders.dateHeader,
          HttpDate.format(now.subtract(const .new(seconds: 40))),
        )
        ..write(jsonEncode({'test-key': 'pem'}));
      unawaited(request.response.close());
    });
    final certs = await fetchSecureTokenCertificates(
      url: Uri.parse('http://127.0.0.1:${server.port}/certs'),
      clock: () => now,
    );
    expect(certs.expiresAt, now.add(const .new(seconds: 80)));
    expect(certs.singleUse, isFalse);
  });

  test('a Date header is not charged the response delay twice', () async {
    var calls = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      request.response
        ..statusCode = 200
        ..headers.contentType = .json
        ..headers.set(HttpHeaders.cacheControlHeader, 'max-age=200')
        ..headers.set(HttpHeaders.ageHeader, '10')
        ..headers.set(
          HttpHeaders.dateHeader,
          HttpDate.format(now.subtract(const .new(seconds: 100))),
        )
        ..write(jsonEncode({'test-key': 'pem'}));
      unawaited(request.response.close());
    });
    final certs = await fetchSecureTokenCertificates(
      url: Uri.parse('http://127.0.0.1:${server.port}/certs'),
      clock: () {
        calls++;
        return calls == 1 ? now : now.add(const .new(seconds: 5));
      },
    );
    expect(certs.expiresAt, now.add(const .new(seconds: 100)));
  });

  test('a certificate redirect is not followed', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var hits = 0;
    server.listen((request) {
      hits++;
      request.response
        ..statusCode = HttpStatus.found
        ..headers.set(HttpHeaders.locationHeader, '/certs')
        ..close();
    });
    await expectLater(
      fetchSecureTokenCertificates(
        url: Uri.parse('http://127.0.0.1:${server.port}/certs'),
        clock: () => now,
      ),
      throwsA(isA<CertificateFetchException>()),
    );
    expect(hits, 1);
  });

  test('a non-success certificate response is not buffered', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final release = Completer<void>();
    addTearDown(() async {
      if (!release.isCompleted) release.complete();
      await server.close(force: true);
    });
    server.listen((request) async {
      // Headers leave the server with the first body byte.
      request.response.bufferOutput = false;
      request.response.statusCode = HttpStatus.internalServerError;
      request.response.write('x');
      await request.response.flush();
      await release.future;
      try {
        request.response.write('late');
        await request.response.close();
      } on Object {
        // The client already dropped this body.
      }
    });
    await expectLater(
      fetchSecureTokenCertificates(
        url: Uri.parse('http://127.0.0.1:${server.port}/certs'),
        clock: () => now,
        timeout: const .new(seconds: 1),
      ),
      throwsA(
        isA<CertificateFetchException>().having(
          (error) => error.message,
          'message',
          'certificate status',
        ),
      ),
    );
    expect(release.isCompleted, isFalse);
  });

  test('an oversized certificate document is rejected', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final release = Completer<void>();
    addTearDown(() async {
      if (!release.isCompleted) release.complete();
      await server.close(force: true);
    });
    server.listen((request) async {
      // Headers, including Content-Length, leave with the first body byte.
      request.response.bufferOutput = false;
      request.response
        ..statusCode = 200
        ..headers.contentType = .json
        ..headers.contentLength = certificateResponseMaxBytes + 1
        ..headers.set(HttpHeaders.cacheControlHeader, 'max-age=120');
      request.response.add(const [1]);
      await request.response.flush();
      await release.future;
      try {
        request.response.add(List<int>.filled(1024, 1));
        await request.response.close();
      } on Object {
        // Rejected from Content-Length before the body was read.
      }
    });
    await expectLater(
      fetchSecureTokenCertificates(
        url: Uri.parse('http://127.0.0.1:${server.port}/certs'),
        clock: () => now,
        timeout: const .new(seconds: 1),
      ),
      throwsA(
        isA<CertificateFetchException>().having(
          (error) => error.message,
          'message',
          'certificate too large',
        ),
      ),
    );
    expect(release.isCompleted, isFalse);
  });

  test('a chunked certificate document over the cap is rejected', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final body = jsonEncode({
      'test-key': 'A' * (certificateResponseMaxBytes + 1),
    });
    server.listen((request) {
      request.response
        ..statusCode = 200
        ..headers.contentType = .json
        ..headers.chunkedTransferEncoding = true
        ..write(body);
      unawaited(request.response.close());
    });
    await expectLater(
      fetchSecureTokenCertificates(
        url: Uri.parse('http://127.0.0.1:${server.port}/certs'),
        clock: () => now,
      ),
      throwsA(
        isA<CertificateFetchException>().having(
          (error) => error.message,
          'message',
          'certificate too large',
        ),
      ),
    );
  });

  test('a future Date header does not extend max-age', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      request.response
        ..statusCode = 200
        ..headers.contentType = .json
        ..headers.set(HttpHeaders.cacheControlHeader, 'max-age=120')
        ..headers.set(
          HttpHeaders.dateHeader,
          HttpDate.format(now.add(const .new(minutes: 5))),
        )
        ..write(jsonEncode({'test-key': 'pem'}));
      unawaited(request.response.close());
    });
    final certs = await fetchSecureTokenCertificates(
      url: Uri.parse('http://127.0.0.1:${server.port}/certs'),
      clock: () => now,
    );
    expect(certs.expiresAt, now.add(const .new(seconds: 120)));
  });

  test('an Age header past max-age makes the document stale', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      request.response
        ..statusCode = 200
        ..headers.contentType = .json
        ..headers.set(HttpHeaders.cacheControlHeader, 'max-age=120')
        ..headers.set(HttpHeaders.ageHeader, '120')
        ..write(jsonEncode({'test-key': 'pem'}));
      unawaited(request.response.close());
    });
    final certs = await fetchSecureTokenCertificates(
      url: Uri.parse('http://127.0.0.1:${server.port}/certs'),
      clock: () => now,
    );
    expect(certs.expiresAt, now);
    expect(certs.singleUse, isFalse);
  });

  test('a slow certificate body does not extend freshness', () async {
    final release = Completer<void>();
    final stamped = Completer<void>();
    var calls = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      if (!release.isCompleted) release.complete();
      await server.close(force: true);
    });
    server.listen((request) async {
      try {
        request.response
          ..statusCode = 200
          ..headers.contentType = .json
          ..headers.set(HttpHeaders.cacheControlHeader, 'max-age=120')
          ..headers.set(HttpHeaders.ageHeader, '118');
        request.response.write('{"test-key":');
        await request.response.flush();
        await release.future;
        request.response.write('"pem"}');
        await request.response.close();
      } finally {
        if (!release.isCompleted) release.complete();
      }
    });
    final pending = fetchSecureTokenCertificates(
      url: Uri.parse('http://127.0.0.1:${server.port}/certs'),
      clock: () {
        calls++;
        if (calls >= 2 && !stamped.isCompleted) stamped.complete();
        return calls == 1 ? now : now.add(const .new(seconds: 1));
      },
    );
    try {
      await stamped.future.timeout(const .new(seconds: 2));
      release.complete();
      final certs = await pending;
      expect(certs.byKid['test-key'], 'pem');
      expect(certs.expiresAt, now.add(const .new(seconds: 2)));
    } finally {
      if (!release.isCompleted) release.complete();
    }
  });

  test(
    'a stalled body is cancelled without closing the shared client',
    () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      final closed = Completer<void>();
      var accepted = 0;
      server.listen((socket) {
        accepted++;
        if (accepted == 1) {
          socket.add(
            utf8.encode(
              'HTTP/1.1 200 OK\r\n'
              'Content-Type: application/json\r\n'
              'Cache-Control: max-age=120\r\n'
              'Content-Length: 100\r\n'
              '\r\n'
              '{"test-key":',
            ),
          );
          socket.listen(
            (_) {},
            onDone: () {
              if (!closed.isCompleted) closed.complete();
            },
            onError: (Object _, StackTrace _) {
              if (!closed.isCompleted) closed.complete();
            },
          );
          return;
        }
        socket
          ..add(
            utf8.encode(
              'HTTP/1.1 204 No Content\r\nContent-Length: 0\r\n\r\n',
            ),
          )
          ..close();
      });
      final client = HttpClient();
      addTearDown(client.close);
      await expectLater(
        fetchSecureTokenCertificates(
          url: Uri.parse('http://127.0.0.1:${server.port}/certs'),
          client: client,
          timeout: const .new(milliseconds: 200),
          clock: () => now,
        ),
        throwsA(isA<CertificateFetchException>()),
      );
      await closed.future.timeout(const .new(seconds: 2));
      final follow = await client.getUrl(
        Uri.parse('http://127.0.0.1:${server.port}/ok'),
      );
      final response = await follow.close();
      expect(response.statusCode, 204);
      await response.drain<void>();
    },
  );

  test('a certificate document without max-age expires in one hour', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      request.response
        ..statusCode = 200
        ..headers.contentType = .json
        ..write(jsonEncode({'test-key': 'pem'}));
      unawaited(request.response.close());
    });

    final certs = await fetchSecureTokenCertificates(
      url: Uri.parse('http://127.0.0.1:${server.port}/certs'),
      clock: () => now,
    );
    expect(certs.expiresAt, now.add(const .new(hours: 1)));
  });

  test(
    'max-age zero makes the certificate document immediately stale',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) {
        request.response
          ..statusCode = 200
          ..headers.contentType = .json
          ..headers.set(HttpHeaders.cacheControlHeader, 'public, max-age=0')
          ..write(jsonEncode({'test-key': 'pem'}));
        unawaited(request.response.close());
      });

      final certs = await fetchSecureTokenCertificates(
        url: Uri.parse('http://127.0.0.1:${server.port}/certs'),
        clock: () => now,
      );
      expect(certs.expiresAt, now);
      expect(certs.singleUse, isTrue);
    },
  );

  test('a quoted max-age is the same duration as an unquoted one', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      request.response
        ..statusCode = 200
        ..headers.contentType = .json
        ..headers.set(HttpHeaders.cacheControlHeader, 'max-age="5"')
        ..write(jsonEncode({'test-key': 'pem'}));
      unawaited(request.response.close());
    });

    final certs = await fetchSecureTokenCertificates(
      url: Uri.parse('http://127.0.0.1:${server.port}/certs'),
      clock: () => now,
    );
    expect(certs.expiresAt, now.add(const .new(seconds: 5)));
  });

  test('a repeated max-age does not extend freshness', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      request.response
        ..statusCode = 200
        ..headers.contentType = .json
        ..headers.set(HttpHeaders.cacheControlHeader, 'max-age=1, max-age=120')
        ..write(jsonEncode({'test-key': 'pem'}));
      unawaited(request.response.close());
    });
    final certs = await fetchSecureTokenCertificates(
      url: Uri.parse('http://127.0.0.1:${server.port}/certs'),
      clock: () => now,
    );
    expect(certs.expiresAt, now);
    expect(certs.singleUse, isFalse);
  });

  test('a stalled certificate fetch fails closed', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {});
    await expectLater(
      fetchSecureTokenCertificates(
        url: Uri.parse('http://127.0.0.1:${server.port}/certs'),
        timeout: const .new(milliseconds: 200),
      ),
      throwsA(isA<CertificateFetchException>()),
    );
  });

  test('a timed out tls handshake closes the tcp socket', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close());
    final accepted = Completer<Socket>();
    final closed = Completer<void>();
    server.listen((socket) {
      socket.listen(
        (_) {},
        onDone: () {
          if (!closed.isCompleted) closed.complete();
        },
        onError: (Object _, StackTrace _) {
          if (!closed.isCompleted) closed.complete();
        },
      );
      if (!accepted.isCompleted) accepted.complete(socket);
    });
    final fetch = fetchSecureTokenCertificates(
      url: Uri.parse('https://127.0.0.1:${server.port}/certs'),
      timeout: const .new(milliseconds: 200),
      clock: () => now,
    );
    await accepted.future.timeout(const .new(seconds: 2));
    await expectLater(fetch, throwsA(isA<CertificateFetchException>()));
    await closed.future.timeout(const .new(seconds: 2));
  });

  test('a tls certificate fetch reads the document', () async {
    final context = SecurityContext(withTrustedRoots: false)
      ..useCertificateChainBytes(utf8.encode(certificate))
      ..usePrivateKeyBytes(
        utf8.encode(CryptoUtils.encodeRSAPrivateKeyToPem(privateKey)),
      );
    final server = await SecureServerSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    addTearDown(() => server.close());
    final body = jsonEncode({'test-key': 'pem'});
    server.listen(
      (socket) {
        socket.write(
          'HTTP/1.1 200 OK\r\n'
          'Content-Type: application/json\r\n'
          'Content-Length: ${body.length}\r\n'
          'Cache-Control: public, max-age=120\r\n'
          '\r\n'
          '$body',
        );
        unawaited(socket.close());
      },
      onError: (Object _) {},
    );
    final url = Uri.parse('https://127.0.0.1:${server.port}/certs');
    await expectLater(
      fetchSecureTokenCertificates(url: url, clock: () => now),
      throwsA(isA<CertificateFetchException>()),
    );
    final certs = await fetchSecureTokenCertificates(
      url: url,
      clock: () => now,
      onBadCertificate: (_) => true,
    );
    expect(certs.byKid['test-key'], 'pem');
    expect(certs.expiresAt, now.add(const .new(seconds: 120)));
  });

  test('separate cache-control fields still honor max-age', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      request.response
        ..statusCode = 200
        ..headers.contentType = .json
        ..headers.add(HttpHeaders.cacheControlHeader, 'public')
        ..headers.add(HttpHeaders.cacheControlHeader, 'max-age=120')
        ..write(jsonEncode({'test-key': 'pem'}));
      unawaited(request.response.close());
    });
    final certs = await fetchSecureTokenCertificates(
      url: Uri.parse('http://127.0.0.1:${server.port}/certs'),
      clock: () => now,
    );
    expect(certs.expiresAt, now.add(const .new(seconds: 120)));
  });

  test('s-maxage does not override max-age', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      request.response
        ..statusCode = 200
        ..headers.contentType = .json
        ..headers.set(
          HttpHeaders.cacheControlHeader,
          's-maxage=600, max-age=60',
        )
        ..write(jsonEncode({'test-key': 'pem'}));
      unawaited(request.response.close());
    });
    final certs = await fetchSecureTokenCertificates(
      url: Uri.parse('http://127.0.0.1:${server.port}/certs'),
      clock: () => now,
    );
    expect(certs.expiresAt, now.add(const .new(seconds: 60)));
  });

  test('a refused ipv4 address is skipped for the next one', () async {
    final alternate = InternetAddress.fromRawAddress(
      Uint8List.fromList([127, 0, 0, 2]),
    );
    final server = await HttpServer.bind(alternate, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      request.response
        ..statusCode = 200
        ..headers.contentType = .json
        ..headers.set(HttpHeaders.cacheControlHeader, 'max-age=120')
        ..write(jsonEncode({'test-key': 'pem'}));
      unawaited(request.response.close());
    });
    final certs = await fetchSecureTokenCertificates(
      url: Uri.parse('http://certs.invalid:${server.port}/certs'),
      clock: () => now,
      lookupIpv4: (_) async => [InternetAddress.loopbackIPv4, alternate],
    );
    expect(certs.byKid['test-key'], 'pem');
  });

  test('a timed out lookup does not open a socket', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close());
    var accepted = 0;
    server.listen((socket) {
      accepted++;
      socket.destroy();
    });
    await expectLater(
      fetchSecureTokenCertificates(
        url: Uri.parse('https://127.0.0.1:${server.port}/certs'),
        timeout: const .new(milliseconds: 200),
        clock: () => now,
        lookupIpv4: (_) async {
          await Future<void>.delayed(const .new(milliseconds: 500));
          return [InternetAddress.loopbackIPv4];
        },
      ),
      throwsA(isA<CertificateFetchException>()),
    );
    await Future<void>.delayed(const .new(milliseconds: 400));
    expect(accepted, 0);
  });

  test('a tls socket error stays inside the fetch', () async {
    final context = SecurityContext(withTrustedRoots: false)
      ..useCertificateChainBytes(utf8.encode(certificate))
      ..usePrivateKeyBytes(
        utf8.encode(CryptoUtils.encodeRSAPrivateKeyToPem(privateKey)),
      );
    final server = await SecureServerSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    addTearDown(() => server.close());
    server.listen(
      (socket) {
        unawaited(
          Future<void>.delayed(const .new(milliseconds: 50), socket.destroy),
        );
      },
      onError: (Object _) {},
    );
    final zoneErrors = <Object>[];
    Object? failure;
    await runZonedGuarded(
      () async {
        try {
          await expectLater(
            fetchSecureTokenCertificates(
              url: Uri.parse('https://127.0.0.1:${server.port}/certs'),
              clock: () => now,
              onBadCertificate: (_) => true,
              timeout: const .new(seconds: 2),
            ),
            throwsA(isA<CertificateFetchException>()),
          );
          await Future<void>.delayed(const .new(milliseconds: 50));
        } on Object catch (error) {
          failure = error;
        }
      },
      (error, _) => zoneErrors.add(error),
    );
    expect(failure, isNull);
    expect(zoneErrors, isEmpty);
  });

  test('a missing firebase token does not load certificates', () async {
    var loads = 0;
    final result = await PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => now,
      loadCertificates: () async {
        loads++;
        return certificateSet();
      },
    ).exchange('{}');
    expect(result.status, 400);
    expect(loads, 0);
  });

  test('an unknown kid refreshes certificates once', () async {
    var loads = 0;
    final exchange = PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => now,
      loadCertificates: () async {
        loads++;
        return SecureTokenCertificates(
          byKid: loads == 1 ? {} : {'test-key': certificate},
          expiresAt: now.add(const .new(hours: 1)),
        );
      },
    );
    final body = jsonEncode({'firebaseIdToken': firebaseToken()});
    expect((await exchange.exchange(body)).status, 200);
    expect(loads, 2);
    expect((await exchange.exchange(body)).status, 200);
    expect(loads, 2);
  });

  test('a bad signature does not refresh certificates', () async {
    var loads = 0;
    final result = await PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => now,
      loadCertificates: () async {
        loads++;
        return certificateSet();
      },
    ).exchange(jsonEncode({'firebaseIdToken': _tamper(firebaseToken())}));
    expect(result.status, 401);
    expect(loads, 1);
  });

  test('an expired certificate cache is reloaded', () async {
    var current = now;
    var loads = 0;
    final exchange = PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => current,
      loadCertificates: () async {
        loads++;
        return certificateSet(expiresAt: current.add(const .new(minutes: 5)));
      },
    );
    final body = jsonEncode({'firebaseIdToken': firebaseToken()});
    expect((await exchange.exchange(body)).status, 200);
    current = now.add(const .new(minutes: 6));
    expect((await exchange.exchange(body)).status, 200);
    expect(loads, 2);
  });

  test('a certificate fetch failure is unavailable', () async {
    final result = await PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => now,
      loadCertificates: () async => throw const CertificateFetchException(
        'certificate fetch failed',
      ),
    ).exchange(jsonEncode({'firebaseIdToken': firebaseToken()}));
    expect(result.status, 503);
    expect(result.body, {'error': 'certificate fetch failed'});
  });

  test('a transport failure fetching certificates is unavailable', () async {
    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => probe.close());
    probe.listen((socket) => socket.destroy());
    final result = await PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => now,
      loadCertificates: () => fetchSecureTokenCertificates(
        url: Uri.parse('http://127.0.0.1:${probe.port}/certs'),
        timeout: const .new(seconds: 2),
      ),
    ).exchange(jsonEncode({'firebaseIdToken': firebaseToken()}));
    expect(result.status, 503);
    expect(result.body, {'error': 'certificate fetch failed'});
  });

  test('a blank project id is unavailable before certificates load', () async {
    var loads = 0;
    final result = await PowerSyncTokenExchange(
      projectId: ' ',
      jwtKeyB64Url: _key,
      clock: () => now,
      loadCertificates: () async {
        loads++;
        return certificateSet();
      },
    ).exchange(jsonEncode({'firebaseIdToken': 'present'}));
    expect(result.status, 500);
    expect(result.body, {'error': 'token mint unavailable'});
    expect(loads, 0);
  });

  test(
    'an empty signing key is unavailable before certificates load',
    () async {
      var loads = 0;
      final result = await PowerSyncTokenExchange(
        projectId: 'demo-project',
        jwtKeyB64Url: '',
        clock: () => now,
        loadCertificates: () async {
          loads++;
          return certificateSet();
        },
      ).exchange(jsonEncode({'firebaseIdToken': firebaseToken()}));
      expect(result.status, 500);
      expect(result.body, {'error': 'token mint unavailable'});
      expect(loads, 0);
    },
  );

  test('a short signing key is unavailable before certificates load', () async {
    var loads = 0;
    final result = await PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _shortKey,
      clock: () => now,
      loadCertificates: () async {
        loads++;
        return certificateSet();
      },
    ).exchange(jsonEncode({'firebaseIdToken': firebaseToken()}));
    expect(result.status, 500);
    expect(result.body, {'error': 'token mint unavailable'});
    expect(loads, 0);
  });

  test(
    'a percent-escaped signing key is unavailable before certificates load',
    () async {
      var loads = 0;
      final result = await PowerSyncTokenExchange(
        projectId: 'demo-project',
        jwtKeyB64Url: '$_key%3D',
        clock: () => now,
        loadCertificates: () async {
          loads++;
          return certificateSet();
        },
      ).exchange(jsonEncode({'firebaseIdToken': firebaseToken()}));
      expect(result.status, 500);
      expect(result.body, {'error': 'token mint unavailable'});
      expect(loads, 0);
    },
  );

  test('a stalled token body times out before certificates load', () async {
    var loads = 0;
    final cancelled = Completer<void>();
    final controller = StreamController<Uint8List>(
      onCancel: () {
        if (!cancelled.isCompleted) cancelled.complete();
      },
    );
    addTearDown(controller.close);
    final result = await PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => now,
      bodyTimeout: const .new(milliseconds: 200),
      loadCertificates: () async {
        loads++;
        return certificateSet();
      },
    ).exchangeBody(Body(stream: controller.stream));
    expect(result.status, 408);
    expect(result.body, {'error': 'request body timeout'});
    expect(loads, 0);
    await cancelled.future.timeout(const .new(seconds: 2));
  });

  test('a streamed body still mints', () async {
    final raw = utf8.encode(jsonEncode({'firebaseIdToken': firebaseToken()}));
    final result = await PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => now,
      loadCertificates: () async => certificateSet(),
    ).exchangeBody(Body(stream: Stream.value(Uint8List.fromList(raw))));
    expect(result.status, 200);
    expect(result.body['user'], {'id': 'uid-123'});
  });

  test('a token for another configured project is rejected', () async {
    final result = await PowerSyncTokenExchange(
      projectId: 'other-project',
      jwtKeyB64Url: _key,
      clock: () => now,
      loadCertificates: () async => certificateSet(),
    ).exchange(jsonEncode({'firebaseIdToken': firebaseToken()}));
    expect(result.status, 401);
    expect(result.body, {'error': 'badAudience'});
  });

  test('an oversized body is rejected before certificates load', () async {
    var loads = 0;
    final result = await PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => now,
      loadCertificates: () async {
        loads++;
        return certificateSet();
      },
    ).exchangeBody(Body.fromString('x' * (tokenRequestMaxBytes + 1)));
    expect(result.status, 413);
    expect(result.body, {'error': 'payload too large'});
    expect(loads, 0);
  });

  test('a chunked body over the limit is rejected', () async {
    var loads = 0;
    final result =
        await PowerSyncTokenExchange(
          projectId: 'demo-project',
          jwtKeyB64Url: _key,
          clock: () => now,
          loadCertificates: () async {
            loads++;
            return certificateSet();
          },
        ).exchangeBody(
          Body(
            stream: Stream.fromIterable([
              Uint8List.fromList(const [1]),
              Uint8List(tokenRequestMaxBytes),
            ]),
          ),
        );
    expect(result.status, 413);
    expect(result.body, {'error': 'payload too large'});
    expect(loads, 0);
  });

  test('a malformed utf-8 body is a bad request', () async {
    var loads = 0;
    final result =
        await PowerSyncTokenExchange(
          projectId: 'demo-project',
          jwtKeyB64Url: _key,
          clock: () => now,
          loadCertificates: () async {
            loads++;
            return certificateSet();
          },
        ).exchangeBody(
          Body(bytes: Uint8List.fromList(const [0xff])),
        );
    expect(result.status, 400);
    expect(result.body, {'error': 'request body is not utf-8'});
    expect(loads, 0);
  });

  test('a second new key waits for the in-flight refresh', () async {
    final started = Completer<void>();
    final gate = Completer<void>();
    var loads = 0;
    final exchange = PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => now,
      loadCertificates: () async {
        loads++;
        if (loads == 1) {
          return SecureTokenCertificates(
            byKid: {'old-key': certificate},
            expiresAt: now.add(const .new(hours: 1)),
          );
        }
        if (!started.isCompleted) started.complete();
        await gate.future;
        return SecureTokenCertificates(
          byKid: {'old-key': certificate, 'rotated-key': certificate},
          expiresAt: now.add(const .new(hours: 1)),
        );
      },
    );
    final oldToken = jsonEncode({
      'firebaseIdToken': firebaseToken(kid: 'old-key'),
    });
    expect((await exchange.exchange(oldToken)).status, 200);
    expect(loads, 1);
    final rotated = jsonEncode({
      'firebaseIdToken': firebaseToken(kid: 'rotated-key'),
    });
    final first = exchange.exchange(rotated);
    await started.future;
    final second = exchange.exchange(rotated);
    await Future<void>.delayed(Duration.zero);
    expect(loads, 2);
    gate.complete();
    expect((await first).status, 200);
    expect((await second).status, 200);
    expect(loads, 2);
  });

  test('a fresh key waits for an in-flight certificate refresh', () async {
    final started = Completer<void>();
    final gate = Completer<void>();
    var loads = 0;
    final exchange = PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => now,
      loadCertificates: () async {
        loads++;
        if (loads == 1) {
          return SecureTokenCertificates(
            byKid: {'old-key': certificate},
            expiresAt: now.add(const .new(hours: 1)),
          );
        }
        if (loads == 2) {
          if (!started.isCompleted) started.complete();
          await gate.future;
        }
        return SecureTokenCertificates(
          byKid: {'rotated-key': certificate},
          expiresAt: now.add(const .new(hours: 1)),
        );
      },
    );
    final oldToken = jsonEncode({
      'firebaseIdToken': firebaseToken(kid: 'old-key'),
    });
    expect((await exchange.exchange(oldToken)).status, 200);
    final refreshing = exchange.exchange(
      jsonEncode({'firebaseIdToken': firebaseToken(kid: 'rotated-key')}),
    );
    await started.future;
    final during = exchange.exchange(oldToken);
    gate.complete();
    expect((await refreshing).status, 200);
    expect((await during).status, 401);
    expect((await during).body, {'error': 'unknownKey'});
  });

  test('a failed optional refresh keeps a fresh cached key', () async {
    final started = Completer<void>();
    final gate = Completer<void>();
    var loads = 0;
    final exchange = PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => now,
      loadCertificates: () async {
        loads++;
        if (loads == 1) {
          return SecureTokenCertificates(
            byKid: {'old-key': certificate},
            expiresAt: now.add(const .new(hours: 1)),
          );
        }
        if (!started.isCompleted) started.complete();
        await gate.future;
        throw const CertificateFetchException('certificate fetch failed');
      },
    );
    final oldToken = jsonEncode({
      'firebaseIdToken': firebaseToken(kid: 'old-key'),
    });
    expect((await exchange.exchange(oldToken)).status, 200);
    final refreshing = exchange.exchange(
      jsonEncode({'firebaseIdToken': firebaseToken(kid: 'missing')}),
    );
    await started.future;
    final during = exchange.exchange(oldToken);
    gate.complete();
    expect((await refreshing).status, 503);
    expect((await refreshing).body, {'error': 'certificate fetch failed'});
    expect((await during).status, 200);
  });

  test('a max-age of zero is used once and is not cached', () async {
    var loads = 0;
    final exchange = PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => now,
      loadCertificates: () async {
        loads++;
        return SecureTokenCertificates(
          byKid: {'test-key': certificate},
          expiresAt: now,
          singleUse: true,
        );
      },
    );
    final body = jsonEncode({'firebaseIdToken': firebaseToken()});
    expect((await exchange.exchange(body)).status, 200);
    expect(loads, 1);
    expect((await exchange.exchange(body)).status, 200);
    expect(loads, 2);
  });

  test(
    'a max-age of zero refresh drops the previous certificate set',
    () async {
      var loads = 0;
      final exchange = PowerSyncTokenExchange(
        projectId: 'demo-project',
        jwtKeyB64Url: _key,
        clock: () => now,
        loadCertificates: () async {
          loads++;
          if (loads == 1) {
            return SecureTokenCertificates(
              byKid: {'old-key': certificate},
              expiresAt: now.add(const .new(hours: 1)),
            );
          }
          return SecureTokenCertificates(
            byKid: {'rotated-key': certificate},
            expiresAt: now,
            singleUse: true,
          );
        },
      );
      final oldToken = jsonEncode({
        'firebaseIdToken': firebaseToken(kid: 'old-key'),
      });
      final rotated = jsonEncode({
        'firebaseIdToken': firebaseToken(kid: 'rotated-key'),
      });
      expect((await exchange.exchange(oldToken)).status, 200);
      expect((await exchange.exchange(rotated)).status, 200);
      expect(loads, 2);
      expect((await exchange.exchange(oldToken)).status, 401);
      expect(loads, 3);
    },
  );

  test('an expired published certificate set is not reused', () async {
    var current = now;
    var loads = 0;
    final exchange = PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => current,
      loadCertificates: () async {
        loads++;
        if (loads == 1) {
          return SecureTokenCertificates(
            byKid: {'rotated-key': certificate},
            expiresAt: now.add(const .new(minutes: 1)),
          );
        }
        return SecureTokenCertificates(
          byKid: {'old-key': certificate},
          expiresAt: now,
        );
      },
    );
    final rotated = jsonEncode({
      'firebaseIdToken': firebaseToken(kid: 'rotated-key'),
    });
    expect((await exchange.exchange(rotated)).status, 200);
    current = now.add(const .new(minutes: 2));
    expect((await exchange.exchange(rotated)).status, 503);
    expect(loads, 3);
  });

  test('a positive lifetime that ends during download is reloaded', () async {
    var current = now;
    var loads = 0;
    final exchange = PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => current,
      loadCertificates: () async {
        loads++;
        if (loads == 1) {
          current = now.add(const .new(seconds: 6));
          return SecureTokenCertificates(
            byKid: {'stale-key': certificate},
            expiresAt: now.add(const .new(seconds: 5)),
          );
        }
        return SecureTokenCertificates(
          byKid: {'test-key': certificate},
          expiresAt: current.add(const .new(hours: 1)),
        );
      },
    );
    final result = await exchange.exchange(
      jsonEncode({'firebaseIdToken': firebaseToken()}),
    );
    expect(result.status, 200);
    expect(loads, 2);
  });

  test('a stale positive lifetime is not a one-use certificate', () async {
    var loads = 0;
    final exchange = PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => now,
      loadCertificates: () async {
        loads++;
        return SecureTokenCertificates(
          byKid: {'test-key': certificate},
          expiresAt: now,
        );
      },
    );
    final result = await exchange.exchange(
      jsonEncode({'firebaseIdToken': firebaseToken()}),
    );
    expect(result.status, 503);
    expect(result.body, {'error': 'certificate fetch failed'});
    expect(loads, 2);
  });

  test('an expired refresh keeps a fresh certificate set', () async {
    var loads = 0;
    final exchange = PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => now,
      loadCertificates: () async {
        loads++;
        if (loads == 1) return certificateSet();
        if (loads == 2) {
          return SecureTokenCertificates(
            byKid: {'rotated-key': certificate},
            expiresAt: now,
          );
        }
        throw const CertificateFetchException('certificate fetch failed');
      },
    );
    final known = jsonEncode({'firebaseIdToken': firebaseToken()});
    final unknown = jsonEncode({
      'firebaseIdToken': firebaseToken(kid: 'missing'),
    });
    expect((await exchange.exchange(known)).status, 200);
    expect((await exchange.exchange(unknown)).status, 503);
    expect(loads, 3);
    expect((await exchange.exchange(known)).status, 200);
    expect(loads, 3);
  });

  test(
    'a failed refresh does not reuse a certificate set that expired',
    () async {
      var current = now;
      var loads = 0;
      final exchange = PowerSyncTokenExchange(
        projectId: 'demo-project',
        jwtKeyB64Url: _key,
        clock: () => current,
        loadCertificates: () async {
          loads++;
          if (loads == 1) {
            return certificateSet(expiresAt: now.add(const .new(minutes: 1)));
          }
          if (loads == 2) {
            current = now.add(const .new(minutes: 2));
            return SecureTokenCertificates(
              byKid: {'rotated-key': certificate},
              expiresAt: now,
            );
          }
          throw const CertificateFetchException('certificate fetch failed');
        },
      );
      final known = jsonEncode({'firebaseIdToken': firebaseToken()});
      final unknown = jsonEncode({
        'firebaseIdToken': firebaseToken(kid: 'missing'),
      });
      expect((await exchange.exchange(known)).status, 200);
      final failed = await exchange.exchange(unknown);
      expect(failed.status, 503);
      expect(failed.body, {'error': 'certificate fetch failed'});
      expect((await exchange.exchange(known)).status, 503);
      expect(loads, 4);
    },
  );

  test('a certificate that expires before signing is not minted', () async {
    var reads = 0;
    final exchange = PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () {
        reads++;
        // The fetch and the accept stay fresh. The mint read does not.
        return reads < 3 ? now : now.add(const .new(hours: 2));
      },
      loadCertificates: () async => certificateSet(),
    );
    final result = await exchange.exchange(
      jsonEncode({'firebaseIdToken': firebaseToken()}),
    );
    expect(result.status, 503);
    expect(result.body, {'error': 'certificate fetch failed'});
    expect(reads, 3);
  });

  test(
    'the signing clock is the read taken immediately before minting',
    () async {
      var reads = 0;
      final issued = now.add(const .new(seconds: 1));
      final exchange = PowerSyncTokenExchange(
        projectId: 'demo-project',
        jwtKeyB64Url: _key,
        clock: () {
          reads++;
          return reads < 3 ? now : issued;
        },
        loadCertificates: () async => certificateSet(),
      );
      final result = await exchange.exchange(
        jsonEncode({'firebaseIdToken': firebaseToken()}),
      );
      expect(result.status, 200);
      final token = result.body['token']! as String;
      final payload = _jsonMap(_b64Decode(token.split('.')[1]));
      expect(payload['iat'], _seconds(issued));
      expect(reads, 3);
    },
  );

  test(
    'a waiter does not reuse a certificate document that already expired',
    () async {
      final started = Completer<void>();
      final gate = Completer<void>();
      var current = now;
      var loads = 0;
      final exchange = PowerSyncTokenExchange(
        projectId: 'demo-project',
        jwtKeyB64Url: _key,
        clock: () => current,
        loadCertificates: () async {
          loads++;
          if (loads == 1) {
            if (!started.isCompleted) started.complete();
            await gate.future;
            return SecureTokenCertificates(
              byKid: {'stale-key': certificate},
              expiresAt: now.add(const .new(seconds: 1)),
            );
          }
          return SecureTokenCertificates(
            byKid: {'test-key': certificate},
            expiresAt: current.add(const .new(hours: 1)),
          );
        },
      );
      final body = jsonEncode({'firebaseIdToken': firebaseToken()});
      final fetching = exchange.exchange(body);
      await started.future;
      current = now.add(const .new(seconds: 2));
      final waiting = exchange.exchange(body);
      gate.complete();
      expect((await fetching).status, 200);
      expect((await waiting).status, 200);
      expect(loads, 2);
      expect((await exchange.exchange(body)).status, 200);
      expect(loads, 2);
    },
  );

  test(
    'a second waiter of a stale load does not start another fetch',
    () async {
      final started = Completer<void>();
      final reloadStarted = Completer<void>();
      final gate = Completer<void>();
      final reloadGate = Completer<void>();
      var current = now;
      var loads = 0;
      final exchange = PowerSyncTokenExchange(
        projectId: 'demo-project',
        jwtKeyB64Url: _key,
        clock: () => current,
        loadCertificates: () async {
          loads++;
          if (loads == 1) {
            if (!started.isCompleted) started.complete();
            await gate.future;
            return SecureTokenCertificates(
              byKid: {'test-key': certificate},
              expiresAt: now,
              singleUse: true,
            );
          }
          if (!reloadStarted.isCompleted) reloadStarted.complete();
          await reloadGate.future;
          return SecureTokenCertificates(
            byKid: {'test-key': certificate},
            expiresAt: now,
            singleUse: true,
          );
        },
      );
      final body = jsonEncode({'firebaseIdToken': firebaseToken()});
      final fetching = exchange.exchange(body);
      await started.future;
      current = now.add(const .new(seconds: 2));
      final firstWaiter = exchange.exchange(body);
      final secondWaiter = exchange.exchange(body);
      gate.complete();
      await reloadStarted.future.timeout(const .new(seconds: 2));
      reloadGate.complete();
      expect((await fetching).status, 200);
      expect((await firstWaiter).status, 200);
      expect((await secondWaiter).status, 503);
      expect((await secondWaiter).body, {'error': 'certificate fetch failed'});
      expect(loads, 2);
    },
  );

  test('a failed refresh ignores a stale cache', () async {
    final started = Completer<void>();
    final gate = Completer<void>();
    var current = now;
    var loads = 0;
    final exchange = PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => current,
      loadCertificates: () async {
        loads++;
        if (loads == 1) {
          return SecureTokenCertificates(
            byKid: {'old-key': certificate},
            expiresAt: now.add(const .new(minutes: 1)),
          );
        }
        if (!started.isCompleted) started.complete();
        await gate.future;
        current = now.add(const .new(minutes: 2));
        throw const CertificateFetchException('certificate fetch failed');
      },
    );
    final oldToken = jsonEncode({
      'firebaseIdToken': firebaseToken(kid: 'old-key'),
    });
    expect((await exchange.exchange(oldToken)).status, 200);
    final refreshing = exchange.exchange(
      jsonEncode({'firebaseIdToken': firebaseToken(kid: 'missing')}),
    );
    await started.future;
    final during = exchange.exchange(oldToken);
    gate.complete();
    expect((await refreshing).status, 503);
    expect((await during).status, 503);
  });

  test('the refresh cooldown starts after the certificate load', () async {
    var current = now;
    var loads = 0;
    final exchange = PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => current,
      loadCertificates: () async {
        loads++;
        if (loads == 1) current = now.add(const .new(seconds: 20));
        if (loads == 2) current = now.add(const .new(seconds: 35));
        return SecureTokenCertificates(
          byKid: switch (loads) {
            1 => {'old-key': certificate},
            2 => {'old-key': certificate, 'rotated-key': certificate},
            _ => {
              'old-key': certificate,
              'rotated-key': certificate,
              'newer-key': certificate,
            },
          },
          expiresAt: now.add(const .new(hours: 2)),
        );
      },
    );
    final rotated = jsonEncode({
      'firebaseIdToken': firebaseToken(kid: 'rotated-key'),
    });
    expect((await exchange.exchange(rotated)).status, 200);
    expect(loads, 2);
    // 30s after the refresh started (now+20), still inside the cooldown that
    // began when the refresh finished (now+35).
    current = now.add(const .new(seconds: 50));
    final newer = jsonEncode({
      'firebaseIdToken': firebaseToken(kid: 'newer-key'),
    });
    expect((await exchange.exchange(newer)).status, 401);
    expect(loads, 2);
    // 30s after the refresh finished.
    current = now.add(const .new(seconds: 65));
    expect((await exchange.exchange(newer)).status, 200);
    expect(loads, 3);
  });

  test('concurrent exchanges share one certificate load', () async {
    final gate = Completer<void>();
    var loads = 0;
    final exchange = PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => now,
      loadCertificates: () async {
        loads++;
        await gate.future;
        return certificateSet();
      },
    );
    final body = jsonEncode({'firebaseIdToken': firebaseToken()});
    final first = exchange.exchange(body);
    final second = exchange.exchange(body);
    await Future<void>.delayed(Duration.zero);
    expect(loads, 1);
    gate.complete();
    expect((await first).status, 200);
    expect((await second).status, 200);
    expect(loads, 1);
  });

  test('a failed unknown-key refresh does not start the cooldown', () async {
    var loads = 0;
    final exchange = PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => now,
      loadCertificates: () async {
        loads++;
        if (loads == 1) {
          return SecureTokenCertificates(
            byKid: {'old-key': certificate},
            expiresAt: now.add(const .new(hours: 1)),
          );
        }
        if (loads == 2) {
          throw const CertificateFetchException('certificate fetch failed');
        }
        return SecureTokenCertificates(
          byKid: {'old-key': certificate, 'rotated-key': certificate},
          expiresAt: now.add(const .new(hours: 1)),
        );
      },
    );
    final rotated = jsonEncode({
      'firebaseIdToken': firebaseToken(kid: 'rotated-key'),
    });
    expect((await exchange.exchange(rotated)).status, 503);
    expect(loads, 2);
    expect((await exchange.exchange(rotated)).status, 200);
    expect(loads, 3);
  });

  test('an unusable refresh does not spend the retry budget', () async {
    final gate = Completer<void>();
    var loads = 0;
    final exchange = PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => now,
      loadCertificates: () async {
        loads++;
        if (loads == 1) return certificateSet();
        if (loads == 2) {
          await gate.future;
          return SecureTokenCertificates(
            byKid: {'test-key': certificate},
            expiresAt: now,
          );
        }
        return SecureTokenCertificates(
          byKid: {'test-key': certificate},
          expiresAt: now,
        );
      },
    );
    final missing = jsonEncode({
      'firebaseIdToken': firebaseToken(kid: 'missing'),
    });
    final first = exchange.exchange(missing);
    final second = exchange.exchange(missing);
    await Future<void>.delayed(.zero);
    expect(loads, 2);
    gate.complete();
    expect((await first).status, 503);
    expect((await second).status, 503);
    expect(loads, 3);
    expect((await exchange.exchange(missing)).status, 503);
    expect(loads, 5);
  });

  test('refresh waiters share the bounded reload', () async {
    final gate = Completer<void>();
    var loads = 0;
    final exchange = PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => now,
      loadCertificates: () async {
        loads++;
        if (loads == 1) return certificateSet();
        if (loads == 2) {
          await gate.future;
          return SecureTokenCertificates(
            byKid: {'test-key': certificate},
            expiresAt: now,
          );
        }
        return SecureTokenCertificates(
          byKid: {'test-key': certificate, 'rotated-key': certificate},
          expiresAt: now.add(const .new(hours: 1)),
        );
      },
    );
    final rotated = jsonEncode({
      'firebaseIdToken': firebaseToken(kid: 'rotated-key'),
    });
    final first = exchange.exchange(rotated);
    final second = exchange.exchange(rotated);
    await Future<void>.delayed(.zero);
    expect(loads, 2);
    gate.complete();
    expect((await first).status, 200);
    expect((await second).status, 200);
    expect(loads, 3);
  });

  test('a failed certificate load can be retried', () async {
    var loads = 0;
    final exchange = PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => now,
      loadCertificates: () async {
        loads++;
        if (loads == 1) {
          throw const CertificateFetchException('certificate fetch failed');
        }
        return certificateSet();
      },
    );
    final body = jsonEncode({'firebaseIdToken': firebaseToken()});
    expect((await exchange.exchange(body)).status, 503);
    expect((await exchange.exchange(body)).status, 200);
    expect(loads, 2);
  });

  test('a synchronous certificate loader failure can be retried', () async {
    var loads = 0;
    final exchange = PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => now,
      loadCertificates: () {
        loads++;
        if (loads == 1) {
          throw const CertificateFetchException('certificate fetch failed');
        }
        return Future.value(certificateSet());
      },
    );
    final body = jsonEncode({'firebaseIdToken': firebaseToken()});
    expect((await exchange.exchange(body)).status, 503);
    expect((await exchange.exchange(body)).status, 200);
    expect(loads, 2);
  });

  test(
    'a request retries the certificate set published while it waited',
    () async {
      Future<TokenHttpResult>? second;
      var loads = 0;
      late PowerSyncTokenExchange exchange;
      exchange = PowerSyncTokenExchange(
        projectId: 'demo-project',
        jwtKeyB64Url: _key,
        clock: () => now,
        loadCertificates: () async {
          loads++;
          if (loads == 1) {
            return SecureTokenCertificates(
              byKid: {'old-key': certificate},
              expiresAt: now.add(const .new(hours: 1)),
            );
          }
          scheduleMicrotask(() {
            second = exchange.exchange(
              jsonEncode({
                'firebaseIdToken': firebaseToken(kid: 'rotated-key'),
              }),
            );
          });
          return SecureTokenCertificates(
            byKid: {'old-key': certificate, 'rotated-key': certificate},
            expiresAt: now.add(const .new(hours: 1)),
          );
        },
      );
      final rotated = jsonEncode({
        'firebaseIdToken': firebaseToken(kid: 'rotated-key'),
      });
      expect((await exchange.exchange(rotated)).status, 200);
      expect(second, isNotNull);
      expect((await second!).status, 200);
      expect(loads, 2);
    },
  );

  test('token settings prefer the process environment over dotenv', () {
    final settings = tokenMintSettings(
      environment: {
        'FIREBASE_PROJECT_ID': 'from-env',
        'PS_JWK_K': _key,
      },
      dotenv: {
        'FIREBASE_PROJECT_ID': 'from-file',
        'PS_JWK_K': 'from-file',
      },
    );
    expect(settings.projectId, 'from-env');
    expect(settings.jwtKeyB64Url, _key);
  });

  test('token settings read the shared dotenv when the process is empty', () {
    final settings = tokenMintSettings(
      environment: const {},
      dotenvText:
          '''
# comment
export FIREBASE_PROJECT_ID=demo-project
PS_JWK_K="$_key"
DEMO_PASSWORD=demo-only
''',
    );
    expect(settings.projectId, 'demo-project');
    expect(settings.jwtKeyB64Url, _key);
  });

  test('process settings skip an unreadable dotenv', () {
    var reads = 0;
    final settings = tokenMintSettings(
      environment: {
        'FIREBASE_PROJECT_ID': 'demo-project',
        'PS_JWK_K': _key,
      },
      readDotenv: () {
        reads++;
        throw const FileSystemException('.env');
      },
    );
    expect(reads, 0);
    expect(settings.projectId, 'demo-project');
    expect(settings.jwtKeyB64Url, _key);
  });

  test('an inline dotenv comment is not part of the key', () {
    final plain = tokenMintSettings(
      environment: const {},
      dotenvText:
          'PS_JWK_K=$_key # local key\n'
          'FIREBASE_PROJECT_ID=demo-project',
    );
    final quoted = tokenMintSettings(
      environment: const {},
      dotenvText:
          'PS_JWK_K="$_key # keep"\n'
          'FIREBASE_PROJECT_ID=demo-project',
    );
    expect(plain.jwtKeyB64Url, _key);
    expect(plain.projectId, 'demo-project');
    expect(quoted.jwtKeyB64Url, '$_key # keep');
    final tabbed = tokenMintSettings(
      environment: const {},
      dotenvText: 'PS_JWK_K=$_key\t#note\nFIREBASE_PROJECT_ID=demo-project\n',
    );
    expect(tabbed.jwtKeyB64Url, '$_key\t#note');
    expect(tabbed.projectId, 'demo-project');
  });

  test('a missing setting survives an unreadable dotenv', () {
    var reads = 0;
    final settings = tokenMintSettings(
      environment: {'PS_JWK_K': _key},
      readDotenv: () {
        reads++;
        throw const FileSystemException('.env');
      },
    );
    expect(reads, 1);
    expect(settings.jwtKeyB64Url, _key);
    expect(settings.projectId, '');
  });

  test('a dotenv reader failure leaves the missing setting empty', () {
    final settings = tokenMintSettings(
      environment: {'PS_JWK_K': _key},
      readDotenv: () => throw Exception('unreadable'),
    );
    expect(settings.jwtKeyB64Url, _key);
    expect(settings.projectId, '');
  });

  test('the dotenv beside env example wins over a package file', () {
    final root = Directory.systemTemp.createTempSync('token-env');
    addTearDown(() => root.deleteSync(recursive: true));
    final pkg = Directory('${root.path}/serverpod/refuge_ps_server')
      ..createSync(recursive: true);
    File('${root.path}/.env.example').writeAsStringSync('PS_JWK_K=\n');
    File('${root.path}/.env').writeAsStringSync(
      'FIREBASE_PROJECT_ID=from-root\nPS_JWK_K=$_key\n',
    );
    File('${pkg.path}/.env').writeAsStringSync(
      'FIREBASE_PROJECT_ID=from-package\nPS_JWK_K=cGFja2FnZQ\n',
    );
    final settings = tokenMintSettings(
      environment: const {},
      dotenvDirectory: pkg,
    );
    expect(settings.projectId, 'from-root');
    expect(settings.jwtKeyB64Url, _key);
  });

  test('the closest marked dotenv wins over a higher one', () {
    final root = Directory.systemTemp.createTempSync('token-env-marked');
    addTearDown(() => root.deleteSync(recursive: true));
    final pkg = Directory('${root.path}/serverpod/refuge_ps_server')
      ..createSync(recursive: true);
    File('${root.path}/.env.example').writeAsStringSync('PS_JWK_K=\n');
    File('${root.path}/.env').writeAsStringSync(
      'FIREBASE_PROJECT_ID=from-root\nPS_JWK_K=from-root\n',
    );
    File('${pkg.path}/.env.example').writeAsStringSync('PS_JWK_K=\n');
    File('${pkg.path}/.env').writeAsStringSync(
      'FIREBASE_PROJECT_ID=from-package\nPS_JWK_K=$_key\n',
    );
    final settings = tokenMintSettings(
      environment: const {},
      dotenvDirectory: pkg,
    );
    expect(settings.projectId, 'from-package');
    expect(settings.jwtKeyB64Url, _key);
  });

  test('the compose project env supplies the signing key', () {
    final root = Directory.systemTemp.createTempSync('token-env-compose');
    addTearDown(() => root.deleteSync(recursive: true));
    File('${root.path}/.env.example').writeAsStringSync('PS_JWK_K=\n');
    File('${root.path}/.env').writeAsStringSync(
      'FIREBASE_PROJECT_ID=from-root\nPS_JWK_K=checkout-key\n',
    );
    Directory('${root.path}/infra').createSync();
    File('${root.path}/infra/compose.yaml').writeAsStringSync('services: {}\n');
    File('${root.path}/infra/.env').writeAsStringSync('PS_JWK_K=$_key\n');
    final settings = tokenMintSettings(
      environment: const {},
      dotenvDirectory: root,
    );
    expect(settings.projectId, 'from-root');
    expect(settings.jwtKeyB64Url, _key);
    final fromProcess = tokenMintSettings(
      environment: {
        'PS_JWK_K': _shortKey,
        'FIREBASE_PROJECT_ID': 'from-process',
      },
      dotenvDirectory: root,
    );
    expect(fromProcess.projectId, 'from-process');
    expect(fromProcess.jwtKeyB64Url, _shortKey);
  });

  test('COMPOSE_FILE lets the checkout key win over infra', () {
    final root = Directory.systemTemp.createTempSync('token-env-compose-file');
    addTearDown(() => root.deleteSync(recursive: true));
    File('${root.path}/.env.example').writeAsStringSync('PS_JWK_K=\n');
    File('${root.path}/.env').writeAsStringSync(
      'COMPOSE_FILE=infra/compose.yaml\n'
      'FIREBASE_PROJECT_ID=from-root\n'
      'PS_JWK_K=$_key\n',
    );
    Directory('${root.path}/infra').createSync();
    File('${root.path}/infra/compose.yaml').writeAsStringSync('services: {}\n');
    File('${root.path}/infra/.env').writeAsStringSync('PS_JWK_K=from-infra\n');
    final settings = tokenMintSettings(
      environment: const {},
      dotenvDirectory: root,
    );
    expect(settings.projectId, 'from-root');
    expect(settings.jwtKeyB64Url, _key);
    final omitted = File('${root.path}/.env')
      ..writeAsStringSync(
        'COMPOSE_FILE=infra/compose.yaml\nFIREBASE_PROJECT_ID=from-root\n',
      );
    expect(omitted.existsSync(), isTrue);
    final fromInfra = tokenMintSettings(
      environment: const {},
      dotenvDirectory: root,
    );
    expect(fromInfra.jwtKeyB64Url, 'from-infra');
  });

  test('a rejected compose env does not fall back to the checkout key', () {
    final root = Directory.systemTemp.createTempSync('token-env-rejected');
    addTearDown(() => root.deleteSync(recursive: true));
    File('${root.path}/.env.example').writeAsStringSync('PS_JWK_K=\n');
    File('${root.path}/.env').writeAsStringSync(
      'COMPOSE_FILE=infra/compose.yaml\n'
      'FIREBASE_PROJECT_ID=from-root\n'
      'PS_JWK_K=$_key\n',
    );
    Directory('${root.path}/infra').createSync();
    File('${root.path}/infra/compose.yaml').writeAsStringSync('services: {}\n');
    File('${root.path}/infra/.env').writeAsStringSync(
      'PS_JWK_K=\${ROTATED_KEY:?required}\n',
    );
    final settings = tokenMintSettings(
      environment: const {},
      dotenvDirectory: root,
    );
    expect(settings.projectId, 'from-root');
    expect(settings.jwtKeyB64Url, '');
    File('${root.path}/.env').writeAsStringSync(
      'FIREBASE_PROJECT_ID=from-root\nPS_JWK_K=$_key\n',
    );
    final withoutFile = tokenMintSettings(
      environment: const {},
      dotenvDirectory: root,
    );
    expect(withoutFile.jwtKeyB64Url, '');
  });

  test('the preprod env file is the signing key', () {
    final root = Directory.systemTemp.createTempSync('token-env-preprod');
    addTearDown(() => root.deleteSync(recursive: true));
    File('${root.path}/.env.example').writeAsStringSync('PS_JWK_K=\n');
    File('${root.path}/.env').writeAsStringSync(
      'FIREBASE_PROJECT_ID=from-root\nPS_JWK_K=checkout-key\n',
    );
    Directory('${root.path}/infra').createSync();
    File('${root.path}/infra/compose.yaml').writeAsStringSync('services: {}\n');
    File('${root.path}/infra/.env').writeAsStringSync('PS_JWK_K=from-infra\n');
    Directory('${root.path}/deploy/preprod').createSync(recursive: true);
    File('${root.path}/deploy/preprod/compose.yaml').writeAsStringSync(
      'services: {}\n',
    );
    File('${root.path}/deploy/preprod/.env').writeAsStringSync(
      'PS_JWK_K=$_key\n',
    );
    final settings = tokenMintSettings(
      environment: const {},
      dotenvDirectory: root,
    );
    expect(settings.projectId, 'from-root');
    expect(settings.jwtKeyB64Url, _key);
    File('${root.path}/deploy/preprod/.env').writeAsStringSync(
      'FIREBASE_PROJECT_ID=from-preprod\n',
    );
    final omitted = tokenMintSettings(
      environment: const {},
      dotenvDirectory: root,
    );
    expect(omitted.projectId, 'from-root');
    expect(omitted.jwtKeyB64Url, '');
    final fromProcess = tokenMintSettings(
      environment: {'PS_JWK_K': _shortKey},
      dotenvDirectory: root,
    );
    expect(fromProcess.jwtKeyB64Url, _shortKey);
  });

  test('dotenv interpolation uses the same value compose expands', () {
    final expanded = tokenMintSettings(
      environment: {'LOCAL_PS_KEY': _key},
      dotenvText:
          'PS_JWK_K=\${LOCAL_PS_KEY}\n'
          'FIREBASE_PROJECT_ID=demo-project\n',
    );
    final quoted = tokenMintSettings(
      environment: {'LOCAL_PS_KEY': _key},
      dotenvText:
          'PS_JWK_K="\${LOCAL_PS_KEY}"\n'
          'FIREBASE_PROJECT_ID=demo-project\n',
    );
    final literal = tokenMintSettings(
      environment: const {},
      dotenvText:
          "PS_JWK_K='\${LOCAL_PS_KEY}'\n"
          'FIREBASE_PROJECT_ID=demo-project\n',
    );
    final fallback = tokenMintSettings(
      environment: const {},
      dotenvText:
          'PS_JWK_K=\${LOCAL_PS_KEY:-$_key}\n'
          'FIREBASE_PROJECT_ID=demo-project\n',
    );
    expect(expanded.jwtKeyB64Url, _key);
    expect(quoted.jwtKeyB64Url, _key);
    expect(literal.jwtKeyB64Url, '\${LOCAL_PS_KEY}');
    expect(fallback.jwtKeyB64Url, _key);
  });

  test('nested compose defaults use the set value', () {
    const file =
        'PS_JWK_K=\${LOCAL_KEY:-\${BACKUP_KEY}}\n'
        'FIREBASE_PROJECT_ID=demo-project\n';
    final set = tokenMintSettings(
      environment: {'LOCAL_KEY': _key, 'BACKUP_KEY': 'backup-value'},
      dotenvText: file,
    );
    final unset = tokenMintSettings(
      environment: {'BACKUP_KEY': _key},
      dotenvText: file,
    );
    expect(set.jwtKeyB64Url, _key);
    expect(unset.jwtKeyB64Url, _key);
  });

  test('compose alternative values follow the set variable', () {
    const file =
        'PS_JWK_K=\${USE_LOCAL:+\$LOCAL_KEY}\n'
        'FIREBASE_PROJECT_ID=demo-project\n';
    final set = tokenMintSettings(
      environment: {'USE_LOCAL': '1', 'LOCAL_KEY': _key},
      dotenvText: file,
    );
    final empty = tokenMintSettings(
      environment: {'USE_LOCAL': '', 'LOCAL_KEY': _key},
      dotenvText: file,
    );
    expect(set.jwtKeyB64Url, _key);
    expect(empty.jwtKeyB64Url, '');
  });

  test('compose accepts the first assignment delimiter', () {
    final colon = tokenMintSettings(
      environment: const {},
      dotenvText:
          'PS_JWK_K: $_key\n'
          'FIREBASE_PROJECT_ID: demo-project\n',
    );
    final later = tokenMintSettings(
      environment: const {},
      dotenvText: 'PS_JWK_K: abc:def=ghi\nFIREBASE_PROJECT_ID=demo-project\n',
    );
    final equals = tokenMintSettings(
      environment: const {},
      dotenvText: 'PS_JWK_K=abc=def:ghi\nFIREBASE_PROJECT_ID=demo-project\n',
    );
    expect(colon.jwtKeyB64Url, _key);
    expect(colon.projectId, 'demo-project');
    expect(later.jwtKeyB64Url, 'abc:def=ghi');
    expect(equals.jwtKeyB64Url, 'abc=def:ghi');
  });

  test('compose required expressions keep empty and unset apart', () {
    final set = tokenMintSettings(
      environment: {'LOCAL_PS_KEY': _key},
      dotenvText:
          'PS_JWK_K=\${LOCAL_PS_KEY:?required}\n'
          'FIREBASE_PROJECT_ID=demo-project\n',
    );
    final emptyRequired = tokenMintSettings(
      environment: {'LOCAL_PS_KEY': ''},
      dotenvText:
          'PS_JWK_K=prefix-\${LOCAL_PS_KEY:?required}\n'
          'FIREBASE_PROJECT_ID=demo-project\n',
    );
    final emptyOptional = tokenMintSettings(
      environment: {'LOCAL_PS_KEY': ''},
      dotenvText:
          'PS_JWK_K=prefix-\${LOCAL_PS_KEY?required}\n'
          'FIREBASE_PROJECT_ID=demo-project\n',
    );
    final unset = tokenMintSettings(
      environment: const {},
      dotenvText:
          'PS_JWK_K=\${LOCAL_PS_KEY?required}\n'
          'FIREBASE_PROJECT_ID=demo\$\$project\n',
    );
    expect(set.jwtKeyB64Url, _key);
    expect(emptyRequired.jwtKeyB64Url, '');
    expect(emptyRequired.projectId, 'demo-project');
    expect(emptyOptional.jwtKeyB64Url, 'prefix-');
    expect(unset.jwtKeyB64Url, '');
    expect(unset.projectId, r'demo$project');
  });

  test('compose expands only the selected default', () {
    const file =
        'PS_JWK_K=\${PRIMARY:-\${BACKUP:?required}}\n'
        'FIREBASE_PROJECT_ID=demo-project\n';
    final kept = tokenMintSettings(
      environment: {'PRIMARY': _key},
      dotenvText: file,
    );
    final fallback = tokenMintSettings(
      environment: {'BACKUP': _key},
      dotenvText: file,
    );
    final missing = tokenMintSettings(environment: const {}, dotenvText: file);
    expect(kept.jwtKeyB64Url, _key);
    expect(fallback.jwtKeyB64Url, _key);
    expect(missing.jwtKeyB64Url, '');
    expect(missing.projectId, 'demo-project');
  });

  test('a failed required assignment clears the earlier value', () {
    final settings = tokenMintSettings(
      environment: const {},
      dotenvText:
          'PS_JWK_K=$_key\n'
          'PS_JWK_K=\${ROTATED_KEY:?required}\n'
          'FIREBASE_PROJECT_ID=\${PS_JWK_K:-demo-project}\n',
    );
    expect(settings.jwtKeyB64Url, '');
    expect(settings.projectId, 'demo-project');
  });

  test('a quoted dotenv value keeps following lines in one assignment', () {
    final settings = tokenMintSettings(
      environment: const {},
      dotenvText:
          'PS_JWK_K="line-one\n'
          'line-two"\n'
          'FIREBASE_PROJECT_ID=demo-project\n'
          "export\tPS_JWK_KID=demo\n",
    );
    expect(settings.jwtKeyB64Url, 'line-one\nline-two');
    expect(settings.projectId, 'demo-project');
    final tabbed = tokenMintSettings(
      environment: const {},
      dotenvText:
          'export\tFIREBASE_PROJECT_ID=demo-project\nexport\tPS_JWK_K=$_key\n',
    );
    expect(tabbed.projectId, 'demo-project');
    expect(tabbed.jwtKeyB64Url, _key);
    final em = tokenMintSettings(
      environment: const {},
      dotenvText:
          '\u2003export PS_JWK_K=$_key\nFIREBASE_PROJECT_ID=demo-project\n',
    );
    expect(em.jwtKeyB64Url, _key);
    expect(em.projectId, 'demo-project');
    final kept = tokenMintSettings(
      environment: const {},
      dotenvText: 'PS_JWK_K=\u2003$_key\nFIREBASE_PROJECT_ID=demo-project\n',
    );
    expect(kept.jwtKeyB64Url, '\u2003$_key');
    final open = tokenMintSettings(
      environment: const {},
      dotenvText:
          'PS_JWK_K="unterminated\n'
          'FIREBASE_PROJECT_ID=should-not-split\n',
    );
    expect(open.jwtKeyB64Url, '');
    expect(open.projectId, '');
    final literal = tokenMintSettings(
      environment: {'LOCAL_PS_KEY': _key},
      dotenvText:
          "PS_JWK_K='keep \${LOCAL_PS_KEY}\n"
          "still'\n"
          'FIREBASE_PROJECT_ID=demo-project\n',
    );
    expect(literal.jwtKeyB64Url, 'keep \${LOCAL_PS_KEY}\nstill');
    expect(literal.projectId, 'demo-project');
  });

  test('compose skips a non-breaking space before a value', () {
    const nbsp = '\u00A0';
    const nel = '\u0085';
    final settings = tokenMintSettings(
      environment: const {},
      dotenvText:
          'PS_JWK_K=$nbsp"$_key"\nFIREBASE_PROJECT_ID=$nel$nbsp'
          'demo-project\n',
    );
    expect(settings.jwtKeyB64Url, _key);
    expect(settings.projectId, 'demo-project');
    final interior = tokenMintSettings(
      environment: const {},
      dotenvText:
          'PS_JWK_K=$_key\nFIREBASE_PROJECT_ID="demo$nbsp'
          'project"\n',
    );
    expect(interior.projectId, 'demo${nbsp}project');
    final exported = tokenMintSettings(
      environment: const {},
      dotenvText:
          'export${nbsp}PS_JWK_K=$_key$nbsp\n'
          'export$nel FIREBASE_PROJECT_ID=demo-project\n',
    );
    expect(exported.jwtKeyB64Url, _key);
    expect(exported.projectId, 'demo-project');
  });

  test('double quoted dotenv values decode compose escapes', () {
    final expanded = tokenMintSettings(
      environment: {'LOCAL_PS_KEY': _key},
      dotenvText:
          'PS_JWK_K="\${LOCAL_PS_KEY}"\n'
          'FIREBASE_PROJECT_ID="demo\\nproject"\n',
    );
    final literalDollar = tokenMintSettings(
      environment: const {},
      dotenvText:
          'PS_JWK_K="\\\$kept"\n'
          'FIREBASE_PROJECT_ID=demo-project\n',
    );
    final quoted = tokenMintSettings(
      environment: const {},
      dotenvText:
          'PS_JWK_K="say \\"hi\\""\n'
          'FIREBASE_PROJECT_ID=demo-project\n',
    );
    final single = tokenMintSettings(
      environment: {'LOCAL_PS_KEY': _key},
      dotenvText:
          "PS_JWK_K='\${LOCAL_PS_KEY}'\n"
          "FIREBASE_PROJECT_ID='demo\\nproject'\n",
    );
    expect(expanded.jwtKeyB64Url, _key);
    expect(expanded.projectId, 'demo\nproject');
    expect(literalDollar.jwtKeyB64Url, r'$kept');
    expect(quoted.jwtKeyB64Url, 'say "hi"');
    expect(single.jwtKeyB64Url, r'${LOCAL_PS_KEY}');
    expect(single.projectId, r'demo\nproject');
  });

  test('compose default operators keep unset and empty apart', () {
    final unset = tokenMintSettings(
      environment: const {},
      dotenvText:
          'PS_JWK_K=\${LOCAL_KEY-unset-default}\n'
          'FIREBASE_PROJECT_ID=demo-project\n',
    );
    final emptyDash = tokenMintSettings(
      environment: {'LOCAL_KEY': ''},
      dotenvText:
          'PS_JWK_K=\${LOCAL_KEY-unset-default}\n'
          'FIREBASE_PROJECT_ID=demo-project\n',
    );
    final emptyColon = tokenMintSettings(
      environment: {'LOCAL_KEY': ''},
      dotenvText:
          'PS_JWK_K=\${LOCAL_KEY:-empty-default}\n'
          'FIREBASE_PROJECT_ID=demo-project\n',
    );
    final plus = tokenMintSettings(
      environment: {'USE_LOCAL': ''},
      dotenvText:
          'PS_JWK_K=\${USE_LOCAL+empty-is-set}\n'
          'FIREBASE_PROJECT_ID=demo-project\n',
    );
    expect(unset.jwtKeyB64Url, 'unset-default');
    expect(emptyDash.jwtKeyB64Url, '');
    expect(emptyColon.jwtKeyB64Url, 'empty-default');
    expect(plus.jwtKeyB64Url, 'empty-is-set');
  });

  test('local certificate clients bypass HTTP_PROXY', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      request.response.statusCode = 204;
      unawaited(request.response.close());
    });
    final client = HttpClient();
    addTearDown(client.close);
    final request = await client.getUrl(
      Uri.parse('http://127.0.0.1:${server.port}/'),
    );
    final response = await request.close();
    expect(response.statusCode, 204);
    await response.drain<void>();
  });

  test('a bogus kid does not block a later key rotation', () async {
    var current = now;
    var loads = 0;
    final exchange = PowerSyncTokenExchange(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      clock: () => current,
      loadCertificates: () async {
        loads++;
        return SecureTokenCertificates(
          byKid: loads < 3
              ? {'old-key': certificate}
              : {'old-key': certificate, 'rotated-key': certificate},
          expiresAt: now.add(const .new(hours: 1)),
        );
      },
    );
    final bogus = jsonEncode({'firebaseIdToken': firebaseToken(kid: 'bogus')});
    expect((await exchange.exchange(bogus)).status, 401);
    expect(loads, 2);
    final rotated = jsonEncode({
      'firebaseIdToken': firebaseToken(kid: 'rotated-key'),
    });
    expect((await exchange.exchange(rotated)).status, 401);
    expect(loads, 2);
    current = now.add(unknownKidRefreshCooldown);
    expect((await exchange.exchange(rotated)).status, 200);
    expect(loads, 3);
  });
}

class _DirectHttp extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..findProxy = (_) => 'DIRECT';

  @override
  String findProxyFromEnvironment(Uri url, Map<String, String>? environment) =>
      'PROXY 127.0.0.1:9';
}

void _putClaim(Map<String, Object?> claims, String name, Object? value) {
  if (identical(value, _keep)) {
    claims[name] = _seconds(now);
  } else if (value != null) {
    claims[name] = value;
  }
}

Matcher _code(String message) => isA<FirebaseTokenException>().having(
  (error) => error.message,
  'message',
  message,
);

int _seconds(DateTime time) => time.millisecondsSinceEpoch ~/ 1000;

String _sign(
  RSAPrivateKey key, {
  required String kid,
  required Map<String, Object?> claims,
  List<Object?>? crit,
}) {
  final header = _b64Json({
    'alg': 'RS256',
    'kid': kid,
    'typ': 'JWT',
    'crit': ?crit,
  });
  final payload = _b64Json(claims);
  final input = '$header.$payload';
  final signature = CryptoUtils.rsaSign(
    key,
    Uint8List.fromList(utf8.encode(input)),
  );
  return '$input.${_b64(signature)}';
}

String _tamper(String token) {
  final parts = token.split('.');
  final bytes = Uint8List.fromList(_b64Decode(parts[2]));
  bytes[0] ^= 0xff;
  return '${parts[0]}.${parts[1]}.${_b64(bytes)}';
}

Future<int> _statusCode(Socket socket) async {
  final collected = StringBuffer();
  await for (final chunk in socket.timeout(const .new(seconds: 2))) {
    collected.write(utf8.decode(chunk));
    final header = collected.toString();
    final lineEnd = header.indexOf('\r\n');
    if (lineEnd < 0) continue;
    return int.parse(header.substring(0, lineEnd).split(' ')[1]);
  }
  throw StateError('no status line');
}

app.Serverpod _tokenPod() {
  final endpoint = ServerConfig(
    port: 0,
    publicScheme: 'http',
    publicHost: 'localhost',
    publicPort: 0,
  );
  return app.Serverpod(
    [],
    config: ServerpodConfig(apiServer: endpoint, webServer: endpoint),
  );
}

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

List<int> _b64Decode(String value) =>
    base64Url.decode(base64Url.normalize(value));

String _b64Json(Map<String, Object?> value) =>
    _b64(utf8.encode(jsonEncode(value)));

Map<String, Object?> _jsonMap(List<int> bytes) =>
    (jsonDecode(utf8.decode(bytes)) as Map).cast<String, Object?>();
