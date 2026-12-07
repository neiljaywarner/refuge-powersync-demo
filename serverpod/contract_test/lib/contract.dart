import 'dart:convert';
import 'dart:io';

/// Shared assertions for one base URL.
///
/// [tokenFor] returns a bearer token whose PowerSync `sub` is [subject].
/// The gateway and Serverpod obtain that token differently.
Future<void> expectBackendContract(
  Uri base, {
  required Future<String> Function(String subject) tokenFor,
  String owner = 'uid-123',
  String other = 'uid-456',
}) async {
  final client = HttpClient();
  try {
    final health = await _json(client, 'GET', base.resolve('healthz'));
    if (health.status != 200 || health.body['status'] != 'ok') {
      throw ContractFailure('healthz was ${health.status} ${health.body}');
    }

    final ownerToken = await tokenFor(owner);
    final header = _jsonPart(ownerToken.split('.')[0]);
    final payload = _jsonPart(ownerToken.split('.')[1]);
    if (header['kid'] != 'demo' ||
        payload['aud'] != 'powersync' ||
        payload['sub'] != owner) {
      throw ContractFailure('token claims were $header $payload');
    }

    final body = {
      'space_id': 'space-1',
      'author_id': owner,
      'author_name': 'Owner',
      'body': 'A quiet note',
    };
    final path = 'api/crud/sanctuary_reflections/contract-row';
    final first = await _json(
      client,
      'PUT',
      base.resolve(path),
      token: ownerToken,
      body: body,
    );
    final second = await _json(
      client,
      'PUT',
      base.resolve(path),
      token: ownerToken,
      body: body,
    );
    if (first.status != 200 ||
        first.body['applied'] != 1 ||
        second.body['applied'] != 1) {
      throw ContractFailure('upsert was ${first.body} then ${second.body}');
    }

    final otherToken = await tokenFor(other);
    final blocked = await _json(
      client,
      'PUT',
      base.resolve(path),
      token: otherToken,
      body: {...body, 'author_id': other, 'body': 'Taken'},
    );
    if (blocked.status != 403) {
      throw ContractFailure('cross-owner write was ${blocked.status}');
    }

    final unknown = await _json(
      client,
      'PUT',
      base.resolve('api/crud/not_a_table/row-1'),
      token: ownerToken,
      body: {'body': 'nope'},
    );
    if (unknown.status != 400) {
      throw ContractFailure('unknown table was ${unknown.status}');
    }
  } finally {
    client.close(force: true);
  }
}

class ContractFailure implements Exception {
  ContractFailure(this.message);
  final String message;
  @override
  String toString() => 'ContractFailure: $message';
}

Map<String, Object?> _jsonPart(String part) {
  final normalized = part.padRight(
    part.length + ((4 - part.length % 4) % 4),
    '=',
  );
  final decoded = jsonDecode(utf8.decode(base64Url.decode(normalized)));
  return (decoded as Map).map((key, value) => MapEntry(key.toString(), value));
}

Future<({int status, Map body})> _json(
  HttpClient client,
  String method,
  Uri url, {
  String? token,
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(method, url);
  if (token != null) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  }
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final response = await request.close();
  final raw = await utf8.decoder.bind(response).join();
  final decoded = raw.isEmpty ? <String, Object?>{} : jsonDecode(raw);
  return (status: response.statusCode, body: decoded as Map);
}
