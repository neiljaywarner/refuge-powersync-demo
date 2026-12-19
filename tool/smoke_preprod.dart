import 'dart:convert';
import 'dart:io';

/// Verifies preprod Serverpod gateway + PowerSync OE endpoints over HTTPS.
Future<void> main(List<String> args) async {
  final gatewayBase = _envOrDefault(
    'GATEWAY_BASE_URL',
    'https://bemademo.refugesite.com',
  );
  final powerSyncBase = _envOrDefault(
    'POWERSYNC_URL',
    'https://bemademo.refugesite.com',
  );

  const deadline = Duration(seconds: 15);
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final health = await _get(client, '$gatewayBase/healthz').timeout(deadline);
    _expectStatus('GET /healthz', health.status, 200);
    final decoded = jsonDecode(health.body) as Map<String, Object?>;
    if (decoded['status'] != 'ok') {
      throw StateError('Unexpected /healthz payload: ${health.body}');
    }

    final token = await _postJson(
      client,
      '$gatewayBase/api/auth/token',
      '{}',
    ).timeout(deadline);
    _expectStatus('POST /api/auth/token (empty)', token.status, 400);

    final stream = await _postJson(
      client,
      '$powerSyncBase/sync/stream',
      '{}',
    ).timeout(deadline);
    _expectStatus('POST /sync/stream (unauth)', stream.status, 401);

    stdout.writeln(
      'smoke_preprod PASS: healthz=200 auth/token=400 sync/stream=401',
    );
  } finally {
    client.close(force: true);
  }
}

String _envOrDefault(String key, String fallback) {
  final value = Platform.environment[key]?.trim();
  return (value == null || value.isEmpty) ? fallback : value;
}

void _expectStatus(String label, int actual, int expected) {
  if (actual != expected) {
    throw StateError('$label returned $actual (expected $expected)');
  }
}

Future<({int status, String body})> _get(HttpClient client, String url) async {
  final req = await client.getUrl(Uri.parse(url));
  final res = await req.close();
  final body = await res.transform(utf8.decoder).join();
  return (status: res.statusCode, body: body);
}

Future<({int status, String body})> _postJson(
  HttpClient client,
  String url,
  String payload,
) async {
  final req = await client.postUrl(Uri.parse(url));
  req.headers.contentType = ContentType.json;
  req.write(payload);
  final res = await req.close();
  final body = await res.transform(utf8.decoder).join();
  return (status: res.statusCode, body: body);
}
