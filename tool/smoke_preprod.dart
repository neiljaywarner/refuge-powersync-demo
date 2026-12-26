import 'dart:convert';
import 'dart:io';

/// Default smoke origin when no override or URL env is set.
const smokeDefaultBaseUrl = 'https://bemademo.refugesite.com';

/// Gateway and PowerSync origins used by one smoke run.
final class SmokeTargets {
  /// Creates a resolved origin pair.
  const SmokeTargets({required this.gatewayBase, required this.powerSyncBase});

  /// Serverpod origin for `/healthz`, `/api/auth/token`, and `/batch`.
  final String gatewayBase;

  /// PowerSync origin for `/sync/stream`.
  final String powerSyncBase;
}

/// One HTTP response captured by the smoke client.
final class SmokeHttpResponse {
  /// Creates a captured response.
  const SmokeHttpResponse({
    required this.status,
    required this.body,
    this.contentType,
    this.wwwAuthenticate,
  });

  /// HTTP status code.
  final int status;

  /// Response body decoded as UTF-8.
  final String body;

  /// `Content-Type` header, if present.
  final String? contentType;

  /// `WWW-Authenticate` header, if present.
  final String? wwwAuthenticate;
}

/// Resolves smoke origins from CLI args and process environment.
///
/// Precedence: `--base-url`, then `PREPROD_BASE_URL`, then
/// `GATEWAY_BASE_URL` / `POWERSYNC_URL`, then [smokeDefaultBaseUrl].
/// A `--base-url` or `PREPROD_BASE_URL` value sets both origins.
SmokeTargets resolveSmokeTargets({
  List<String> args = const [],
  Map<String, String>? environment,
}) {
  final env = environment ?? Platform.environment;
  final argOverride = _argBaseUrl(args);
  if (argOverride != null) {
    final base = normalizeBaseUrl(argOverride);
    return SmokeTargets(gatewayBase: base, powerSyncBase: base);
  }
  final envOverride = _nonEmpty(env['PREPROD_BASE_URL']);
  if (envOverride != null) {
    final base = normalizeBaseUrl(envOverride);
    return SmokeTargets(gatewayBase: base, powerSyncBase: base);
  }
  return SmokeTargets(
    gatewayBase: normalizeBaseUrl(
      _nonEmpty(env['GATEWAY_BASE_URL']) ?? smokeDefaultBaseUrl,
    ),
    powerSyncBase: normalizeBaseUrl(
      _nonEmpty(env['POWERSYNC_URL']) ?? smokeDefaultBaseUrl,
    ),
  );
}

/// Strips surrounding space and trailing slashes from [value].
String normalizeBaseUrl(String value) {
  var url = value.trim();
  while (url.endsWith('/')) {
    url = url.substring(0, url.length - 1);
  }
  if (url.isEmpty) {
    throw ArgumentError('base URL is empty');
  }
  return url;
}

/// Fails unless `GET /healthz` is JSON `{"status":"ok"}`.
///
/// A `200` `text/html` SPA shell is never treated as a pass.
void expectHealthzOk(SmokeHttpResponse response) {
  _expectStatus('GET /healthz', response.status, 200);
  _rejectHtml('GET /healthz', response);
  _expectJsonContentType('GET /healthz', response.contentType);
  final Object? decoded;
  try {
    decoded = jsonDecode(response.body);
  } on FormatException {
    throw StateError('GET /healthz body is not JSON: ${response.body}');
  }
  if (decoded is! Map || decoded['status'] != 'ok') {
    throw StateError('Unexpected /healthz payload: ${response.body}');
  }
}

/// Fails unless empty `POST /api/auth/token` returns `400`.
void expectEmptyTokenRejected(SmokeHttpResponse response) {
  _expectStatus('POST /api/auth/token (empty)', response.status, 400);
}

/// Fails unless unauthenticated `POST /batch` is JSON `401` with Bearer.
void expectBatchUnauthorized(SmokeHttpResponse response) {
  _expectStatus('POST /batch (unauth)', response.status, 401);
  _rejectHtml('POST /batch (unauth)', response);
  _expectJsonContentType('POST /batch (unauth)', response.contentType);
  try {
    jsonDecode(response.body);
  } on FormatException {
    throw StateError('POST /batch 401 body is not JSON: ${response.body}');
  }
  final challenge = response.wwwAuthenticate ?? '';
  if (!challenge.toLowerCase().contains('bearer')) {
    throw StateError('POST /batch 401 missing WWW-Authenticate Bearer');
  }
}

/// Fails unless unauthenticated `POST /sync/stream` returns `401`.
void expectSyncStreamUnauthorized(SmokeHttpResponse response) {
  _expectStatus('POST /sync/stream (unauth)', response.status, 401);
}

/// Runs the four preprod HTTPS checks against [targets].
Future<void> runSmokeChecks(
  SmokeTargets targets, {
  HttpClient? client,
  Duration deadline = const Duration(seconds: 15),
}) async {
  final owned = client == null;
  final http =
      client ?? (HttpClient()..connectionTimeout = const Duration(seconds: 10));
  try {
    final health = await _get(
      http,
      '${targets.gatewayBase}/healthz',
    ).timeout(deadline);
    expectHealthzOk(health);

    final token = await _postJson(
      http,
      '${targets.gatewayBase}/api/auth/token',
      '{}',
    ).timeout(deadline);
    expectEmptyTokenRejected(token);

    final batch = await _postJson(
      http,
      '${targets.gatewayBase}/batch',
      '{}',
    ).timeout(deadline);
    expectBatchUnauthorized(batch);

    final stream = await _postJson(
      http,
      '${targets.powerSyncBase}/sync/stream',
      '{}',
    ).timeout(deadline);
    expectSyncStreamUnauthorized(stream);
  } finally {
    if (owned) http.close(force: true);
  }
}

/// Verifies preprod Serverpod gateway + PowerSync OE endpoints over HTTPS.
Future<void> main(List<String> args) async {
  if (args.contains('--help') || args.contains('-h')) {
    stdout.writeln(
      'Usage: dart tool/smoke_preprod.dart [--base-url URL]\n'
      '  PREPROD_BASE_URL sets GATEWAY_BASE_URL and POWERSYNC_URL.\n'
      '  --base-url overrides PREPROD_BASE_URL and those URL env vars.',
    );
    return;
  }
  final targets = resolveSmokeTargets(args: args);
  await runSmokeChecks(targets);
  stdout.writeln(
    'smoke_preprod PASS: healthz=200 auth/token=400 '
    'batch=401 sync/stream=401',
  );
}

String? _argBaseUrl(List<String> args) {
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--base-url') {
      if (i + 1 >= args.length || args[i + 1].startsWith('-')) {
        throw ArgumentError('--base-url requires a URL');
      }
      return args[i + 1];
    }
    if (arg.startsWith('--base-url=')) {
      return arg.substring('--base-url='.length);
    }
    if (arg == '--help' || arg == '-h') continue;
    throw ArgumentError('unknown argument: $arg');
  }
  return null;
}

String? _nonEmpty(String? value) {
  final trimmed = value?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  return trimmed;
}

void _expectStatus(String label, int actual, int expected) {
  if (actual != expected) {
    throw StateError('$label returned $actual (expected $expected)');
  }
}

void _rejectHtml(String label, SmokeHttpResponse response) {
  final type = (response.contentType ?? '').toLowerCase();
  final trimmed = response.body.trimLeft().toLowerCase();
  if (type.contains('text/html') ||
      trimmed.startsWith('<!doctype') ||
      trimmed.startsWith('<html')) {
    throw StateError(
      '$label returned the SPA HTML shell, not a JSON API response',
    );
  }
}

void _expectJsonContentType(String label, String? contentType) {
  final type = (contentType ?? '').toLowerCase();
  if (type.isEmpty) return;
  if (!type.contains('json')) {
    throw StateError('$label Content-Type is $contentType (expected JSON)');
  }
}

Future<SmokeHttpResponse> _get(HttpClient client, String url) async {
  final req = await client.getUrl(Uri.parse(url));
  final res = await req.close();
  return _readResponse(res);
}

Future<SmokeHttpResponse> _postJson(
  HttpClient client,
  String url,
  String payload,
) async {
  final req = await client.postUrl(Uri.parse(url));
  req.headers.contentType = ContentType.json;
  req.write(payload);
  final res = await req.close();
  return _readResponse(res);
}

Future<SmokeHttpResponse> _readResponse(HttpClientResponse res) async {
  final body = await res.transform(utf8.decoder).join();
  return SmokeHttpResponse(
    status: res.statusCode,
    body: body,
    contentType:
        res.headers.contentType?.mimeType ??
        res.headers.value(HttpHeaders.contentTypeHeader),
    wwwAuthenticate: res.headers.value(HttpHeaders.wwwAuthenticateHeader),
  );
}
