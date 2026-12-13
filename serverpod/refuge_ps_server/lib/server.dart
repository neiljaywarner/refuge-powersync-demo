import 'dart:io';

import 'package:serverpod_cloud_storage/serverpod_cloud_storage.dart';

import 'src/auth/firebase_id_token.dart';
import 'src/cache_busting.dart';
import 'src/generated/serverpod.dart';
import 'src/web/routes/root.dart';
import 'src/web/routes/token_route.dart';

/// The starting point of the Serverpod server.
void run(List<String> args) async {
  // Initialize Serverpod. The generated Serverpod class is already connected
  // with your project's generated code.
  final pod = Serverpod(args);

  // Setup a default page at the web root.
  // These are used by the default page.
  pod.webServer.addRoute(RootRoute(), '/');
  pod.webServer.addRoute(RootRoute(), '/index.html');
  // Exchanges a Firebase ID token for a PowerSync JWT. Do not log the body.
  registerPowerSyncTokenRoute(pod);

  // Serve all files in the web/static relative directory under /web.
  // These are used by the default web page.
  pod.webServer.addRoute(
    StaticRoute.withCacheBusting(cacheBustingConfig),
    cacheBustingConfig.mountPrefix,
  );

  // Configure cloud storage.
  // This setup works with Serverpod Cloud without extra configuration.
  // If you want to use a custom provider for cloud storage, replace these
  // with your preferred provider.
  pod.addCloudStorage(
    await ServerpodCloudProvider.private(
      fallback: () => DatabaseCloudStorage('private'),
    ),
  );
  pod.addCloudStorage(
    await ServerpodCloudProvider.public(
      fallback: () => DatabaseCloudStorage('public'),
    ),
  );

  // Start the server.
  await pod.start();
}

/// Binds `POST /api/auth/token`.
///
/// Omitted settings come from [tokenMintSettings]. Tests pass a certificate
/// loader so the route does not call Google.
void registerPowerSyncTokenRoute(
  Serverpod pod, {
  String? projectId,
  String? jwtKeyB64Url,
  Future<SecureTokenCertificates> Function()? loadCertificates,
  DateTime Function()? clock,
}) {
  final settings = _resolvedMintSettings(projectId, jwtKeyB64Url);
  pod.webServer.addRoute(
    TokenRoute(
      projectId: settings.projectId,
      jwtKeyB64Url: settings.jwtKeyB64Url,
      loadCertificates: loadCertificates ?? fetchSecureTokenCertificates,
      clock: clock,
    ),
    '/api/auth/token',
  );
}

/// Firebase project id and the PowerSync HMAC key.
///
/// A non-empty process value wins. The nearest `.env` is read only for a
/// setting that is still empty, which is the file PowerSync reads when an
/// operator follows the local launch steps. `serverpod start` does not load
/// that file itself. The key is not logged.
({String projectId, String jwtKeyB64Url}) tokenMintSettings({
  Map<String, String>? environment,
  Map<String, String>? dotenv,
  String? dotenvText,
  Map<String, String> Function()? readDotenv,
}) {
  final env = environment ?? Platform.environment;
  String fromProcess(String name) {
    final current = env[name];
    if (current != null && current.isNotEmpty) return current;
    return '';
  }

  var projectId = fromProcess('FIREBASE_PROJECT_ID');
  var jwtKeyB64Url = fromProcess('PS_JWK_K');
  if (projectId.isEmpty || jwtKeyB64Url.isEmpty) {
    final file =
        dotenv ??
        (dotenvText != null
            ? _tokenEnv(dotenvText)
            : (readDotenv ?? _nearestTokenEnv)());
    if (projectId.isEmpty) projectId = file['FIREBASE_PROJECT_ID'] ?? '';
    if (jwtKeyB64Url.isEmpty) jwtKeyB64Url = file['PS_JWK_K'] ?? '';
  }
  return (projectId: projectId, jwtKeyB64Url: jwtKeyB64Url);
}

Map<String, String> _nearestTokenEnv() {
  var dir = Directory.current;
  for (var depth = 0; depth < 5; depth++) {
    final file = File('${dir.path}/.env');
    if (file.existsSync()) return _tokenEnv(file.readAsStringSync());
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  return const {};
}

/// Reads only the two token settings. Other lines are ignored.
Map<String, String> _tokenEnv(String raw) {
  final values = <String, String>{};
  for (final line in raw.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    final body = trimmed.startsWith('export ')
        ? trimmed.substring(7).trim()
        : trimmed;
    final separator = body.indexOf('=');
    if (separator <= 0) continue;
    final name = body.substring(0, separator).trim();
    if (name != 'FIREBASE_PROJECT_ID' && name != 'PS_JWK_K') continue;
    values[name] = _unquote(body.substring(separator + 1).trim());
  }
  return values;
}

/// Explicit non-empty arguments win. Otherwise [tokenMintSettings] fills
/// the gaps, and that reads `.env` only for a value still missing.
({String projectId, String jwtKeyB64Url}) _resolvedMintSettings(
  String? projectId,
  String? jwtKeyB64Url,
) {
  final project = projectId ?? '';
  final key = jwtKeyB64Url ?? '';
  if (project.isNotEmpty && key.isNotEmpty) {
    return (projectId: project, jwtKeyB64Url: key);
  }
  final settings = tokenMintSettings();
  return (
    projectId: project.isNotEmpty ? project : settings.projectId,
    jwtKeyB64Url: key.isNotEmpty ? key : settings.jwtKeyB64Url,
  );
}

/// Compose-compatible value: a quoted value keeps its text, and an unquoted
/// value drops a whitespace-led `#` comment.
String _unquote(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return '';
  final quote = trimmed[0];
  if (quote == '"' || quote == "'") {
    final end = trimmed.indexOf(quote, 1);
    if (end > 0) return trimmed.substring(1, end);
  }
  final comment = RegExp(r'[ \t]#').firstMatch(trimmed);
  if (comment == null) return trimmed;
  return trimmed.substring(0, comment.start).trimRight();
}
