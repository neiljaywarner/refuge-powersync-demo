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
  Duration bodyTimeout = tokenBodyReadTimeout,
}) {
  final settings = _resolvedMintSettings(projectId, jwtKeyB64Url);
  pod.webServer.addRoute(
    TokenRoute(
      projectId: settings.projectId,
      jwtKeyB64Url: settings.jwtKeyB64Url,
      loadCertificates: loadCertificates ?? fetchSecureTokenCertificates,
      clock: clock,
      bodyTimeout: bodyTimeout,
    ),
    '/api/auth/token',
  );
}

/// Firebase project id and the PowerSync HMAC key.
///
/// A non-empty process value wins. `.env` is read only for a setting that is
/// still empty. The file next to `.env.example` wins over a closer package
/// file, which is the file Compose reads for `PS_JWK_K`. An unreadable file
/// leaves that setting empty. `serverpod start` does not load the file
/// itself. The key is not logged.
({String projectId, String jwtKeyB64Url}) tokenMintSettings({
  Map<String, String>? environment,
  Map<String, String>? dotenv,
  String? dotenvText,
  Map<String, String> Function()? readDotenv,
  Directory? dotenvDirectory,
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
    final file = _tokenFile(
      env,
      dotenv: dotenv,
      dotenvText: dotenvText,
      readDotenv: readDotenv,
      start: dotenvDirectory,
    );
    if (projectId.isEmpty) projectId = file['FIREBASE_PROJECT_ID'] ?? '';
    if (jwtKeyB64Url.isEmpty) jwtKeyB64Url = file['PS_JWK_K'] ?? '';
  }
  return (projectId: projectId, jwtKeyB64Url: jwtKeyB64Url);
}

Map<String, String> _tokenFile(
  Map<String, String> environment, {
  Map<String, String>? dotenv,
  String? dotenvText,
  Map<String, String> Function()? readDotenv,
  Directory? start,
}) {
  if (dotenv != null) return dotenv;
  if (dotenvText != null) return _tokenEnv(dotenvText, environment);
  if (readDotenv != null) {
    try {
      return readDotenv();
    } on FileSystemException {
      return const {};
    }
  }
  return _outerTokenEnv(environment, start: start);
}

/// The `.env` beside `.env.example` wins. A closer package file does not.
Map<String, String> _outerTokenEnv(
  Map<String, String> environment, {
  Directory? start,
}) {
  var dir = start ?? Directory.current;
  File? nearest;
  File? marked;
  for (var depth = 0; depth < 5; depth++) {
    final envFile = File('${dir.path}/.env');
    if (envFile.existsSync()) {
      nearest ??= envFile;
      if (File('${dir.path}/.env.example').existsSync()) marked = envFile;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  final chosen = marked ?? nearest;
  if (chosen == null) return const {};
  try {
    return _tokenEnv(chosen.readAsStringSync(), environment);
  } on FileSystemException {
    return const {};
  }
}

/// Reads the two token settings. Other names stay available for `${...}`.
Map<String, String> _tokenEnv(String raw, Map<String, String> environment) {
  final values = <String, String>{};
  final defined = <String, String>{};
  for (final line in raw.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    final body = trimmed.startsWith('export ')
        ? trimmed.substring(7).trim()
        : trimmed;
    final separator = _assignment(body);
    if (separator <= 0) continue;
    final name = body.substring(0, separator).trim();
    final parsed = _dotenvValue(body.substring(separator + 1));
    final String resolved;
    try {
      resolved = _interpolate(
        parsed.text,
        interpolate: parsed.interpolate,
        environment: environment,
        file: defined,
      );
    } on _RequiredUnset {
      // ${VAR:?message} is unset or empty, or ${VAR?message} is unset.
      // The message is not a value. Drop any earlier assignment of this
      // name so a later reference does not keep the rejected value.
      // Startup continues and the token route reports the mint unavailable.
      defined.remove(name);
      values.remove(name);
      continue;
    }
    defined[name] = resolved;
    if (name == 'FIREBASE_PROJECT_ID' || name == 'PS_JWK_K') {
      values[name] = resolved;
    }
  }
  return values;
}

/// Explicit non-empty arguments win before any file read.
({String projectId, String jwtKeyB64Url}) _resolvedMintSettings(
  String? projectId,
  String? jwtKeyB64Url,
) {
  final project = projectId ?? '';
  final key = jwtKeyB64Url ?? '';
  if (project.isNotEmpty && key.isNotEmpty) {
    return (projectId: project, jwtKeyB64Url: key);
  }
  final settings = tokenMintSettings(
    environment: {
      ...Platform.environment,
      if (project.isNotEmpty) 'FIREBASE_PROJECT_ID': project,
      if (key.isNotEmpty) 'PS_JWK_K': key,
    },
  );
  return (projectId: settings.projectId, jwtKeyB64Url: settings.jwtKeyB64Url);
}

/// A quoted value keeps its text. An unquoted value drops a `#` comment.
///
/// Double quotes decode Compose escapes, then interpolation runs. `\$`
/// becomes a literal `$`. Single quotes stay literal, including backslashes.
({String text, bool interpolate}) _dotenvValue(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return (text: '', interpolate: false);
  final quote = trimmed[0];
  if (quote == "'" || quote == '"') {
    final quoted = _readQuoted(trimmed, quote);
    if (quoted != null) return quoted;
  }
  final comment = RegExp(r'[ \t]#').firstMatch(trimmed);
  final text = comment == null
      ? trimmed
      : trimmed.substring(0, comment.start).trimRight();
  return (text: text, interpolate: true);
}

/// The inside of a quoted assignment, or null when the quote never closes.
({String text, bool interpolate})? _readQuoted(String raw, String quote) {
  final chars = StringBuffer();
  var escaped = false;
  for (var i = 1; i < raw.length; i++) {
    final char = raw[i];
    if (char != quote) {
      if (!escaped && char == r'\') {
        escaped = true;
        continue;
      }
      if (escaped) {
        escaped = false;
        chars.write(r'\');
      }
      chars.write(char);
      continue;
    }
    if (escaped) {
      escaped = false;
      chars.write(char);
      continue;
    }
    final inner = chars.toString();
    if (quote == "'") return (text: inner, interpolate: false);
    return (text: _expandEscapes(inner), interpolate: true);
  }
  return null;
}

/// Compose double-quote escapes. `\$` is `$$` so interpolation keeps `$`.
String _expandEscapes(String value) {
  final pattern = RegExp(r'\\(?:[abcfnrtv$"\\]|0\d{0,3})');
  return value.replaceAllMapped(pattern, (match) {
    final text = match.group(0)!;
    if (text == r'\$') return r'$$';
    final literal = text.startsWith(r'\0') ? '\\${text.substring(2)}' : text;
    return _unquoteEscape(literal) ?? text;
  });
}

/// One Go-style escape, or null when [match] is not one of them.
String? _unquoteEscape(String match) {
  if (match.length < 2 || !match.startsWith(r'\')) return null;
  const simple = {
    'a': 0x07,
    'b': 0x08,
    'f': 0x0c,
    'n': 0x0a,
    'r': 0x0d,
    't': 0x09,
    'v': 0x0b,
    r'\': 0x5c,
    '"': 0x22,
  };
  if (match.length == 2) {
    final code = simple[match[1]];
    if (code != null) return String.fromCharCode(code);
  }
  final digits = match.substring(1);
  if (digits.isEmpty || digits.length > 3) return null;
  for (final unit in digits.codeUnits) {
    if (unit < 0x30 || unit > 0x37) return null;
  }
  return String.fromCharCode(int.parse(digits, radix: 8));
}

/// First `=` or `:`. Later delimiters stay in the value.
int _assignment(String body) {
  final equals = body.indexOf('=');
  final colon = body.indexOf(':');
  if (equals < 0 || (colon >= 0 && colon < equals)) return colon;
  return equals;
}

/// A required Compose variable was unset, or `:?` saw an empty value.
class _RequiredUnset implements Exception {
  const _RequiredUnset();
}

/// Compose substitution. A process value wins over an earlier file value.
///
/// `${VAR:-default}` and `${VAR-default}` supply a default. `${VAR:+alt}`
/// and `${VAR+alt}` supply an alternative. `${VAR:?message}` fails when
/// the variable is unset or empty. `${VAR?message}` fails only when it is
/// unset, so an empty value stays empty. The message is an error string,
/// not a default. `$$` is a literal `$`.
String _interpolate(
  String value, {
  required bool interpolate,
  required Map<String, String> environment,
  required Map<String, String> file,
}) {
  if (!interpolate || !value.contains('\$')) return value;
  final out = StringBuffer();
  for (var i = 0; i < value.length; i++) {
    if (value[i] != '\$') {
      out.write(value[i]);
      continue;
    }
    if (i + 1 < value.length && value[i + 1] == '\$') {
      out.write('\$');
      i++;
      continue;
    }
    if (i + 1 < value.length && value[i + 1] == '{') {
      final end = _closingBrace(value, i + 1);
      if (end < 0) {
        out.write(value[i]);
        continue;
      }
      out.write(_composeExpr(value.substring(i + 2, end), environment, file));
      i = end;
      continue;
    }
    final name = RegExp(
      r'[A-Za-z_][A-Za-z0-9_]*',
    ).matchAsPrefix(value, i + 1);
    if (name == null) {
      out.write('\$');
      continue;
    }
    out.write(_lookupVar(name.group(0)!, environment, file) ?? '');
    i = name.end - 1;
  }
  return out.toString();
}

int _closingBrace(String value, int open) {
  var depth = 0;
  for (var i = open; i < value.length; i++) {
    if (value[i] == '{') depth++;
    if (value[i] == '}') {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}

String _composeExpr(
  String expr,
  Map<String, String> environment,
  Map<String, String> file,
) {
  final op = _composeOp(expr);
  if (op == null) return _lookupVar(expr, environment, file) ?? '';
  final name = expr.substring(0, op.index);
  if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(name)) {
    return _lookupVar(expr, environment, file) ?? '';
  }
  final current = _lookupVar(name, environment, file);
  final set = current != null;
  final blank = !set || current.isEmpty;
  // Expand only the operand this operator selects. An unused fallback
  // must not fail a required variable the value does not use.
  final usesRest = switch (op.op) {
    ':-' => blank,
    '-' => !set,
    ':+' => !blank,
    '+' => set,
    _ => false,
  };
  final rest = usesRest
      ? _interpolate(
          expr.substring(op.index + op.op.length),
          interpolate: true,
          environment: environment,
          file: file,
        )
      : '';
  if (op.op == ':?' && blank) throw const _RequiredUnset();
  if (op.op == '?' && !set) throw const _RequiredUnset();
  return switch (op.op) {
    ':-' => blank ? rest : current,
    '-' => current ?? rest,
    ':+' => blank ? '' : rest,
    '+' => set ? rest : '',
    ':?' || '?' => current ?? '',
    _ => current ?? '',
  };
}

({int index, String op})? _composeOp(String expr) {
  var depth = 0;
  for (var i = 1; i < expr.length; i++) {
    if (i + 1 < expr.length && expr[i] == '\$' && expr[i + 1] == '{') {
      depth++;
      i++;
      continue;
    }
    if (expr[i] == '}' && depth > 0) {
      depth--;
      continue;
    }
    if (depth != 0) continue;
    if (expr.startsWith(':-', i) ||
        expr.startsWith(':+', i) ||
        expr.startsWith(':?', i)) {
      return (index: i, op: expr.substring(i, i + 2));
    }
    if (expr[i] == '-' || expr[i] == '+' || expr[i] == '?') {
      return (index: i, op: expr[i]);
    }
  }
  return null;
}

String? _lookupVar(
  String name,
  Map<String, String> environment,
  Map<String, String> file,
) {
  if (environment.containsKey(name)) return environment[name];
  if (file.containsKey(name)) return file[name];
  return null;
}
