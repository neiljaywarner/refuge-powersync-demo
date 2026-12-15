import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';
import 'package:crypto/crypto.dart';
import 'package:refuge_ps_server/server.dart' as server_app;
import 'package:refuge_ps_server/src/auth/firebase_id_token.dart';
import 'package:refuge_ps_server/src/crud/crud_gateway.dart';
import 'package:refuge_ps_server/src/crud/powersync_bearer.dart';
import 'package:refuge_ps_server/src/generated/serverpod.dart' as app;
import 'package:refuge_ps_server/src/web/routes/token_route.dart';
import 'package:serverpod/serverpod.dart' show ServerConfig, ServerpodConfig;

/// How a backend receives CRUD writes during dual-run parity testing (#28).
enum BackendWriteMode {
  /// Serverpod transactional batch route (`POST /batch`).
  batch,

  /// Legacy Dart gateway per-row routes (`PUT`/`PATCH`/`DELETE /api/crud/...`).
  legacyCrud,
}

/// Thrown when a backend violates the shared gateway/Serverpod contract.
final class ContractFailure implements Exception {
  /// Creates a contract failure describing the violated assertion.
  const ContractFailure(this.message);

  /// Human-readable assertion failure details.
  final String message;

  @override
  String toString() => 'ContractFailure: $message';
}

/// Ephemeral RSA keypair + self-signed X.509 certificate for Firebase tests.
///
/// Generated fresh per test process so no private key or expired JWT fixture
/// is checked into the repository.
final class TestFirebaseKeypair {
  TestFirebaseKeypair._(this.privateKey, this.certificatePem);

  /// Generates a fresh RSA-2048 keypair and self-signed certificate.
  factory TestFirebaseKeypair.generate({String commonName = 'test-firebase'}) {
    final pair = CryptoUtils.generateRSAKeyPair();
    final privateKey = pair.privateKey as RSAPrivateKey;
    final publicKey = pair.publicKey as RSAPublicKey;
    final csr = X509Utils.generateRsaCsrPem(
      {'CN': commonName},
      privateKey,
      publicKey,
    );
    final certificate = X509Utils.generateSelfSignedCertificate(
      privateKey,
      csr,
      365,
    );
    return TestFirebaseKeypair._(privateKey, certificate);
  }

  /// Private RSA key used to sign test Firebase ID tokens.
  final RSAPrivateKey privateKey;

  /// Self-signed X.509 certificate PEM matching [privateKey].
  final String certificatePem;

  /// Certificate map formatted for [PowerSyncTokenExchange].
  SecureTokenCertificates certificates({
    String kid = 'test-key',
    required DateTime expiresAt,
  }) => SecureTokenCertificates(
    byKid: {kid: certificatePem},
    expiresAt: expiresAt,
  );

  /// Signs a Firebase RS256 ID token for [subject].
  String signIdToken({
    required String subject,
    String projectId = 'demo-project',
    String kid = 'test-key',
    DateTime? now,
    Duration ttl = const .new(hours: 1),
  }) {
    final issued = (now ?? .now()).toUtc();
    final issuedSeconds = issued.millisecondsSinceEpoch ~/ 1000;
    final header = _b64Json({'alg': 'RS256', 'kid': kid, 'typ': 'JWT'});
    final payload = _b64Json({
      'sub': subject,
      'aud': projectId,
      'iss': 'https://securetoken.google.com/$projectId',
      'iat': issuedSeconds,
      'auth_time': issuedSeconds,
      'exp': issued.add(ttl).millisecondsSinceEpoch ~/ 1000,
    });
    final signingInput = '$header.$payload';
    final signature = CryptoUtils.rsaSign(
      privateKey,
      Uint8List.fromList(utf8.encode(signingInput)),
    );
    return '$signingInput.${_b64(signature)}';
  }
}

/// Running real Serverpod web server wired with production routes for testing.
final class ServerpodContractHarness {
  ServerpodContractHarness._(this._pod, this.base);

  final app.Serverpod _pod;

  /// Base HTTP URI exposed by the Serverpod web server.
  final Uri base;

  /// Stops the underlying Serverpod instance cleanly.
  Future<void> close() => _pod.shutdown(exitProcess: false);
}

/// Starts a real loopback [app.Serverpod] wired via [server_app.registerRefugeRoutes].
Future<ServerpodContractHarness> startServerpodContractHarness({
  required CrudSql crudSql,
  required String jwtKeyB64Url,
  required TestFirebaseKeypair keypair,
  String projectId = 'demo-project',
  String kid = 'test-key',
  DateTime Function()? clock,
}) async {
  final currentClock = clock ?? () => DateTime.now().toUtc();
  final endpoint = ServerConfig(
    port: 0,
    publicScheme: 'http',
    publicHost: 'localhost',
    publicPort: 0,
  );
  final pod = app.Serverpod(
    [],
    config: ServerpodConfig(apiServer: endpoint, webServer: endpoint),
    authenticationHandler: server_app.routeHandledAuthentication,
  );
  server_app.registerRefugeRoutes(
    pod,
    projectId: projectId,
    jwtKeyB64Url: jwtKeyB64Url,
    database: crudSql,
    loadCertificates: () async => keypair.certificates(
      kid: kid,
      expiresAt: currentClock().add(const .new(hours: 1)),
    ),
    clock: currentClock,
  );
  await pod.start();
  return ServerpodContractHarness._(
    pod,
    Uri.parse('http://127.0.0.1:${pod.webServer.port!}/'),
  );
}

/// Exchanges a Firebase ID token at `POST /api/auth/token` for a PowerSync JWT.
Future<String> mintServerpodToken(Uri base, String firebaseIdToken) async {
  final client = HttpClient();
  try {
    final result = await _requestJson(
      client,
      'POST',
      base.resolve('api/auth/token'),
      body: {'firebaseIdToken': firebaseIdToken},
    );
    if (result.status != 200 || result.body['token'] is! String) {
      throw ContractFailure(
        'POST /api/auth/token returned ${result.status} ${result.body}',
      );
    }
    return result.body['token']! as String;
  } finally {
    client.close(force: true);
  }
}

/// Shared contract assertions run identically against both backends.
Future<void> expectBackendContract(
  Uri base, {
  required Future<String> Function(String subject) tokenFor,
  required String jwtKeyB64Url,
  required BackendWriteMode writeMode,
  String owner = 'maya',
  String other = 'alex',
  String spaceId = 'space-notes',
  String idPrefix = 'contract',
  DateTime Function()? clock,
}) async {
  final current = (clock ?? DateTime.now)().toUtc();
  final client = HttpClient();
  try {
    final health = await _requestJson(client, 'GET', base.resolve('healthz'));
    if (health.status != 200 || health.body['status'] != 'ok') {
      throw ContractFailure('healthz was ${health.status} ${health.body}');
    }

    final ownerToken = await tokenFor(owner);
    final otherToken = await tokenFor(other);
    _assertPowerSyncTokenClaims(
      ownerToken,
      expectedSubject: owner,
      jwtKeyB64Url: jwtKeyB64Url,
      now: current,
    );
    _assertPowerSyncTokenClaims(
      otherToken,
      expectedSubject: other,
      jwtKeyB64Url: jwtKeyB64Url,
      now: current,
    );

    final reflectionId = '$idPrefix-reflection-1';
    final reflectionData = {
      'space_id': spaceId,
      'author_id': owner,
      'author_name': 'Owner',
      'body': 'A quiet note',
    };

    await _assertUnauthorizedAuthCases(
      client,
      base: base,
      writeMode: writeMode,
      validToken: ownerToken,
      jwtKeyB64Url: jwtKeyB64Url,
      subject: owner,
      now: current,
      rowId: '$idPrefix-unauth',
      data: reflectionData,
    );

    final firstPut = await _sendWrite(
      client,
      base: base,
      mode: writeMode,
      op: 'PUT',
      table: 'sanctuary_reflections',
      id: reflectionId,
      token: ownerToken,
      data: reflectionData,
    );
    final replayPut = await _sendWrite(
      client,
      base: base,
      mode: writeMode,
      op: 'PUT',
      table: 'sanctuary_reflections',
      id: reflectionId,
      token: ownerToken,
      data: reflectionData,
    );
    if (firstPut.status != 200 ||
        firstPut.body['applied'] != 1 ||
        replayPut.status != 200 ||
        replayPut.body['applied'] != 1) {
      throw ContractFailure(
        'idempotent PUT failed: ${firstPut.status} ${firstPut.body} / '
        '${replayPut.status} ${replayPut.body}',
      );
    }

    final spoofedAuthor = await _sendWrite(
      client,
      base: base,
      mode: writeMode,
      op: 'PUT',
      table: 'sanctuary_reflections',
      id: '$idPrefix-spoofed',
      token: ownerToken,
      data: {...reflectionData, 'author_id': other},
    );
    if (spoofedAuthor.status != 403) {
      throw ContractFailure(
        'spoofed author_id expected 403, got ${spoofedAuthor.status} ${spoofedAuthor.body}',
      );
    }

    final crossOwnerOverwrite = await _sendWrite(
      client,
      base: base,
      mode: writeMode,
      op: 'PUT',
      table: 'sanctuary_reflections',
      id: reflectionId,
      token: otherToken,
      data: {...reflectionData, 'author_id': other, 'body': 'Taken'},
    );
    if (crossOwnerOverwrite.status != 403) {
      throw ContractFailure(
        'cross-owner PUT expected 403, got ${crossOwnerOverwrite.status}',
      );
    }

    final ownPatch = await _sendWrite(
      client,
      base: base,
      mode: writeMode,
      op: 'PATCH',
      table: 'sanctuary_reflections',
      id: reflectionId,
      token: ownerToken,
      data: const {'body': 'Edited note'},
    );
    if (ownPatch.status != 200 || ownPatch.body['applied'] != 1) {
      throw ContractFailure(
        'own PATCH expected 200 applied=1, got ${ownPatch.status} ${ownPatch.body}',
      );
    }

    final crossOwnerPatch = await _sendWrite(
      client,
      base: base,
      mode: writeMode,
      op: 'PATCH',
      table: 'sanctuary_reflections',
      id: reflectionId,
      token: otherToken,
      data: const {'body': 'Hijack'},
    );
    if (crossOwnerPatch.status != 403) {
      throw ContractFailure(
        'cross-owner PATCH expected 403, got ${crossOwnerPatch.status}',
      );
    }

    final unknownTable = await _sendWrite(
      client,
      base: base,
      mode: writeMode,
      op: 'PUT',
      table: 'not_a_table',
      id: '$idPrefix-bad-table',
      token: ownerToken,
      data: const {'body': 'nope'},
    );
    if (unknownTable.status != 400) {
      throw ContractFailure(
        'unknown table expected 400, got ${unknownTable.status} ${unknownTable.body}',
      );
    }

    final extraId = '$idPrefix-extra-1';
    final putWithExtra = await _sendWrite(
      client,
      base: base,
      mode: writeMode,
      op: 'PUT',
      table: 'sanctuary_reflections',
      id: extraId,
      token: ownerToken,
      data: {...reflectionData, 'extra_unknown_col': 'ignored'},
    );
    if (putWithExtra.status != 200 || putWithExtra.body['applied'] != 1) {
      throw ContractFailure(
        'PUT with extra unknown col expected 200 applied=1, got '
        '${putWithExtra.status} ${putWithExtra.body}',
      );
    }
    final patchOnlyUnknown = await _sendWrite(
      client,
      base: base,
      mode: writeMode,
      op: 'PATCH',
      table: 'sanctuary_reflections',
      id: extraId,
      token: ownerToken,
      data: const {'extra_unknown_col': 'ignored'},
    );
    if (patchOnlyUnknown.status != 400) {
      throw ContractFailure(
        'PATCH with only unknown col expected 400, got ${patchOnlyUnknown.status}',
      );
    }
    final cleanExtra = await _sendWrite(
      client,
      base: base,
      mode: writeMode,
      op: 'DELETE',
      table: 'sanctuary_reflections',
      id: extraId,
      token: ownerToken,
    );
    if (cleanExtra.status != 200 || cleanExtra.body['applied'] != 1) {
      throw ContractFailure(
        'cleanup DELETE expected 200 applied=1, got ${cleanExtra.status}',
      );
    }

    final crossOwnerDelete = await _sendWrite(
      client,
      base: base,
      mode: writeMode,
      op: 'DELETE',
      table: 'sanctuary_reflections',
      id: reflectionId,
      token: otherToken,
    );
    if (crossOwnerDelete.status != 403) {
      throw ContractFailure(
        'cross-owner DELETE expected 403, got ${crossOwnerDelete.status}',
      );
    }

    final ownDelete = await _sendWrite(
      client,
      base: base,
      mode: writeMode,
      op: 'DELETE',
      table: 'sanctuary_reflections',
      id: reflectionId,
      token: ownerToken,
    );
    if (ownDelete.status != 200 || ownDelete.body['applied'] != 1) {
      throw ContractFailure(
        'own DELETE expected 200 applied=1, got ${ownDelete.status} ${ownDelete.body}',
      );
    }

    final missingDelete = await _sendWrite(
      client,
      base: base,
      mode: writeMode,
      op: 'DELETE',
      table: 'sanctuary_reflections',
      id: '$idPrefix-missing',
      token: ownerToken,
    );
    if (missingDelete.status != 200 || missingDelete.body['applied'] != 0) {
      throw ContractFailure(
        'missing DELETE expected 200 applied=0, got '
        '${missingDelete.status} ${missingDelete.body}',
      );
    }

    final oversizedPayload = switch (writeMode) {
      .batch => jsonEncode({
        'crud': [
          {
            'op': 'PUT',
            'table': 'sanctuary_spaces',
            'id': '$idPrefix-oversized',
            'opData': {
              'slug': '$idPrefix-oversized',
              'title': 'Over',
              'description': 'a' * (crudMaxBodyBytes + 256),
              'sort_order': 1,
            },
          },
        ],
      }),
      .legacyCrud => jsonEncode({
        'slug': '$idPrefix-oversized',
        'title': 'Over',
        'description': 'a' * (crudMaxBodyBytes + 256),
        'sort_order': 1,
      }),
    };
    final oversizedUri = switch (writeMode) {
      .batch => base.resolve('batch'),
      .legacyCrud => base.resolve(
        'api/crud/sanctuary_spaces/${Uri.encodeComponent('$idPrefix-oversized')}',
      ),
    };
    final oversizedMethod = writeMode == .batch ? 'POST' : 'PUT';
    final oversizedStatus = await _sendOversizedStatus(
      oversizedUri,
      method: oversizedMethod,
      token: ownerToken,
      rawBody: oversizedPayload,
    );
    if (oversizedStatus != 413) {
      throw ContractFailure(
        'oversized body expected 413, got $oversizedStatus',
      );
    }
  } finally {
    client.close(force: true);
  }
}

/// Serverpod-only assertions for transactional FK rollback and prod Firebase isolation.
Future<void> expectServerpodContractExtras(
  Uri base, {
  required Future<String> Function(String subject) tokenFor,
  required String jwtKeyB64Url,
  required TestFirebaseKeypair demoKeypair,
  String owner = 'maya',
  String idPrefix = 'contract-sp',
  DateTime Function()? clock,
}) async {
  final current = (clock ?? DateTime.now)().toUtc();
  final client = HttpClient();
  try {
    final ownerToken = await tokenFor(owner);
    final rollbackSpaceId = '$idPrefix-rollback-space';
    final missingFk = await _requestJson(
      client,
      'POST',
      base.resolve('batch'),
      token: ownerToken,
      body: {
        'crud': [
          {
            'op': 'PUT',
            'table': 'sanctuary_spaces',
            'id': rollbackSpaceId,
            'opData': {
              'slug': rollbackSpaceId,
              'title': 'Should roll back',
              'description': 'Rollback test',
              'sort_order': 99,
            },
          },
          {
            'op': 'PUT',
            'table': 'sanctuary_reflections',
            'id': '$idPrefix-orphan',
            'opData': {
              'space_id': '$idPrefix-no-such-space',
              'author_id': owner,
              'author_name': 'Owner',
              'body': 'Orphan note',
            },
          },
        ],
      },
    );
    if (missingFk.status != 409) {
      throw ContractFailure(
        'missing parent FK batch expected 409, got ${missingFk.status} ${missingFk.body}',
      );
    }

    final verifyRollback = await _sendWrite(
      client,
      base: base,
      mode: .batch,
      op: 'DELETE',
      table: 'sanctuary_spaces',
      id: rollbackSpaceId,
      token: ownerToken,
    );
    if (verifyRollback.status != 200 || verifyRollback.body['applied'] != 0) {
      throw ContractFailure(
        '409 batch leaked partial space row: ${verifyRollback.status} ${verifyRollback.body}',
      );
    }

    final prodKeypair = TestFirebaseKeypair.generate(
      commonName: 'prod-firebase',
    );
    final prodExchange = PowerSyncTokenExchange(
      projectId: 'prod-project',
      jwtKeyB64Url: jwtKeyB64Url,
      loadCertificates: () async => prodKeypair.certificates(
        kid: 'prod-key',
        expiresAt: current.add(const .new(hours: 1)),
      ),
      clock: () => current,
    );
    final validProdToken = prodKeypair.signIdToken(
      subject: owner,
      projectId: 'prod-project',
      kid: 'prod-key',
      now: current,
    );
    final validProdResult = await prodExchange.exchange(
      jsonEncode({'firebaseIdToken': validProdToken}),
    );
    if (validProdResult.status != 200 ||
        validProdResult.body['token'] is! String) {
      throw ContractFailure(
        'prod issuer positive control expected 200, got '
        '${validProdResult.status} ${validProdResult.body}',
      );
    }

    final wrongProjectToken = prodKeypair.signIdToken(
      subject: owner,
      projectId: 'demo-project',
      kid: 'prod-key',
      now: current,
    );
    final wrongProjectResult = await prodExchange.exchange(
      jsonEncode({'firebaseIdToken': wrongProjectToken}),
    );
    if (wrongProjectResult.status != 401 ||
        wrongProjectResult.body['error'] != 'badAudience') {
      throw ContractFailure(
        'prod issuer expected 401 badAudience for demo aud/iss, got '
        '${wrongProjectResult.status} ${wrongProjectResult.body}',
      );
    }

    final forgedProdToken = demoKeypair.signIdToken(
      subject: owner,
      projectId: 'prod-project',
      kid: 'prod-key',
      now: current,
    );
    final untrustedKeyResult = await prodExchange.exchange(
      jsonEncode({'firebaseIdToken': forgedProdToken}),
    );
    if (untrustedKeyResult.status != 401 ||
        untrustedKeyResult.body['error'] != 'badSignature') {
      throw ContractFailure(
        'prod cert expected 401 badSignature for untrusted RSA key, got '
        '${untrustedKeyResult.status} ${untrustedKeyResult.body}',
      );
    }
  } finally {
    client.close(force: true);
  }
}

void _assertPowerSyncTokenClaims(
  String token, {
  required String expectedSubject,
  required String jwtKeyB64Url,
  required DateTime now,
}) {
  final PowerSyncClaims verified;
  try {
    verified = verifyPowerSyncBearer(
      token: token,
      keyB64Url: jwtKeyB64Url,
      now: now,
    );
  } on JwtException catch (error) {
    throw ContractFailure(
      'token failed PowerSync verification: ${error.message}',
    );
  }
  if (verified.subject != expectedSubject) {
    throw ContractFailure(
      'expected sub=$expectedSubject, got ${verified.subject}',
    );
  }
  final parts = token.split('.');
  if (parts.length != 3) {
    throw const ContractFailure('token must have 3 JWT segments');
  }
  final header = _decodeJsonMap(parts[0]);
  if (header['alg'] != 'HS256' || header['kid'] != 'demo') {
    throw ContractFailure('expected HS256 kid=demo header, got $header');
  }
  final payload = _decodeJsonMap(parts[1]);
  final aud = payload['aud'];
  final validAud =
      aud == 'powersync' || (aud is List && aud.contains('powersync'));
  if (!validAud) {
    throw ContractFailure('expected aud=powersync, got $aud');
  }
  final iat = payload['iat'];
  final exp = payload['exp'];
  if (iat is! int || exp is! int || exp <= iat || exp - iat > 3600) {
    throw ContractFailure('unexpected iat/exp bounds: iat=$iat exp=$exp');
  }
}

Future<void> _assertUnauthorizedAuthCases(
  HttpClient client, {
  required Uri base,
  required BackendWriteMode writeMode,
  required String validToken,
  required String jwtKeyB64Url,
  required String subject,
  required DateTime now,
  required String rowId,
  required Map<String, Object?> data,
}) async {
  final expired = signPowerSyncBearer(
    subject: subject,
    keyB64Url: jwtKeyB64Url,
    now: now.subtract(const .new(hours: 2)),
  );
  final wrongAud = _signCustomAudienceJwt(
    subject: subject,
    audience: 'other',
    keyB64Url: jwtKeyB64Url,
    now: now,
  );
  final tampered = _tamperSignature(validToken);

  final cases = <String, String?>{
    'missing': null,
    'expired': expired,
    'wrong-aud': wrongAud,
    'tampered': tampered,
  };
  for (final entry in cases.entries) {
    final result = await _sendWrite(
      client,
      base: base,
      mode: writeMode,
      op: 'PUT',
      table: 'sanctuary_reflections',
      id: rowId,
      token: entry.value,
      data: data,
    );
    if (result.status != 401) {
      throw ContractFailure(
        'auth case "${entry.key}" expected 401, got ${result.status} ${result.body}',
      );
    }
  }
}

Future<({int status, Map<String, Object?> body})> _sendWrite(
  HttpClient client, {
  required Uri base,
  required BackendWriteMode mode,
  required String op,
  required String table,
  required String id,
  required String? token,
  Map<String, Object?>? data,
}) {
  if (mode == .batch) {
    return _requestJson(
      client,
      'POST',
      base.resolve('batch'),
      token: token,
      body: {
        'crud': [
          {
            'op': op,
            'table': table,
            'id': id,
            if (op != 'DELETE') 'opData': ?data,
          },
        ],
      },
    );
  }
  return _requestJson(
    client,
    op,
    base.resolve('api/crud/$table/${Uri.encodeComponent(id)}'),
    token: token,
    body: op == 'DELETE' ? null : data,
  );
}

Future<({int status, Map<String, Object?> body})> _requestJson(
  HttpClient client,
  String method,
  Uri url, {
  String? token,
  Map<String, Object?>? body,
}) => _requestRaw(
  client,
  method,
  url,
  token: token,
  rawBody: body == null ? null : jsonEncode(body),
);

Future<({int status, Map<String, Object?> body})> _requestRaw(
  HttpClient client,
  String method,
  Uri url, {
  String? token,
  String? rawBody,
}) async {
  final request = await client.openUrl(method, url);
  if (token != null) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  }
  if (rawBody != null) {
    final bytes = utf8.encode(rawBody);
    request.headers.contentType = ContentType.json;
    request.contentLength = bytes.length;
    request.add(bytes);
  }
  final response = await request.close();
  final raw = await utf8.decoder.bind(response).join();
  if (raw.isEmpty)
    return (status: response.statusCode, body: const <String, Object?>{});
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    throw ContractFailure(
      '$method $url returned non-JSON ${response.statusCode}: $raw',
    );
  }
  if (decoded is! Map) {
    throw ContractFailure(
      '$method $url returned non-object ${response.statusCode}: $raw',
    );
  }
  return (
    status: response.statusCode,
    body: decoded.map((key, value) => MapEntry('$key', value)),
  );
}

Future<int> _sendOversizedStatus(
  Uri url, {
  required String method,
  required String token,
  required String rawBody,
}) async {
  final socket = await Socket.connect(url.host, url.port);
  socket.done.ignore();
  final status = Completer<int>();
  final buffer = StringBuffer();
  final subscription = socket.listen(
    (chunk) {
      buffer.write(utf8.decode(chunk, allowMalformed: true));
      final text = buffer.toString();
      final lineEnd = text.indexOf('\r\n');
      if (lineEnd < 0 || status.isCompleted) return;
      final parts = text.substring(0, lineEnd).split(' ');
      final code = parts.length >= 2 ? int.tryParse(parts[1]) : null;
      if (code == null) {
        status.completeError(
          ContractFailure('$method $url invalid status line: $text'),
        );
      } else {
        status.complete(code);
      }
    },
    onError: (Object error, StackTrace stack) {
      if (!status.isCompleted) status.completeError(error, stack);
    },
    onDone: () {
      if (!status.isCompleted) {
        status.completeError(
          ContractFailure('$method $url closed without HTTP response'),
        );
      }
    },
    cancelOnError: true,
  );
  try {
    final bytes = utf8.encode(rawBody);
    final header =
        '$method ${url.path} HTTP/1.1\r\n'
        'Host: ${url.host}:${url.port}\r\n'
        'Authorization: Bearer $token\r\n'
        'Content-Type: application/json\r\n'
        'Content-Length: ${bytes.length}\r\n'
        'Connection: close\r\n'
        '\r\n';
    try {
      socket.add(utf8.encode(header));
      socket.add(bytes);
      await socket.flush();
    } on SocketException {
      // Early 413 servers may close the socket before unread body bytes flush.
    }
    return await status.future.timeout(const .new(seconds: 5));
  } finally {
    await subscription.cancel();
    socket.destroy();
  }
}

String _signCustomAudienceJwt({
  required String subject,
  required String audience,
  required String keyB64Url,
  required DateTime now,
}) {
  final issued = now.toUtc().millisecondsSinceEpoch ~/ 1000;
  final header = _b64Json({'alg': 'HS256', 'typ': 'JWT', 'kid': 'demo'});
  final payload = _b64Json({
    'sub': subject,
    'aud': audience,
    'iat': issued,
    'exp': issued + 3600,
  });
  final input = '$header.$payload';
  final keyBytes = base64Url.decode(base64Url.normalize(keyB64Url));
  final mac = Hmac(sha256, keyBytes).convert(utf8.encode(input));
  return '$input.${_b64(mac.bytes)}';
}

String _tamperSignature(String token) {
  final parts = token.split('.');
  if (parts.length != 3) {
    throw const ContractFailure('token must have 3 JWT segments');
  }
  final sig = Uint8List.fromList(
    base64Url.decode(base64Url.normalize(parts[2])),
  );
  if (sig.isEmpty) {
    throw const ContractFailure('token signature is empty');
  }
  sig[0] ^= 0xff;
  return '${parts[0]}.${parts[1]}.${_b64(sig)}';
}

Map<String, Object?> _decodeJsonMap(String b64Part) {
  final bytes = base64Url.decode(base64Url.normalize(b64Part));
  final decoded = jsonDecode(utf8.decode(bytes));
  if (decoded is! Map) throw const ContractFailure('JWT part is not an object');
  return decoded.map((key, value) => MapEntry('$key', value));
}

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

String _b64Json(Map<String, Object?> value) =>
    _b64(utf8.encode(jsonEncode(value)));
