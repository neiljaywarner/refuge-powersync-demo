import 'dart:io';

import 'package:serverpod_cloud_storage/serverpod_cloud_storage.dart';

import 'src/auth/demo_token.dart';
import 'src/auth/firebase_id_token.dart';
import 'src/cache_busting.dart';
import 'src/crud/crud_gateway.dart';
import 'src/crud/powersync_bearer.dart';
import 'src/generated/serverpod.dart';
import 'src/web/routes/crud_route.dart';
import 'src/web/routes/demo_token_route.dart';
import 'src/media/media_gateway.dart';
import 'src/web/routes/health_route.dart';
import 'src/web/routes/media_route.dart';
import 'src/web/routes/root.dart';
import 'src/web/routes/token_route.dart';

/// The starting point of the Serverpod server.
void run(List<String> args) async {
  final String jwtKey;
  try {
    jwtKey = requirePowerSyncKey(tokenMintSettings().jwtKeyB64Url);
  } on MissingPowerSyncKeyException catch (error) {
    stderr.writeln(error.reason);
    exitCode = 1;
    return;
  }

  // Initialize Serverpod. The generated Serverpod class is already connected
  // with your project's generated code.
  final pod = Serverpod(
    args,
    authenticationHandler: routeHandledAuthentication,
  );

  // Setup a default page at the web root.
  // These are used by the default page.
  registerRefugeRoutes(pod, jwtKeyB64Url: jwtKey);
  pod.webServer.addRoute(RootRoute(), '/');
  pod.webServer.addRoute(RootRoute(), '/index.html');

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

/// Leaves Serverpod RPC sessions unauthenticated so HTTP routes (`POST /batch`,
/// `POST /api/auth/token`) perform their own bearer/ID-token verification
/// without triggering Serverpod's throwing `defaultAuthenticationHandler`.
Future<AuthenticationInfo?> routeHandledAuthentication(
  Session session,
  String key,
) async => null;

/// Binds `GET /healthz`, `POST /api/auth/token`, `POST /api/auth/demo-token`, and `POST /batch` on [pod].
///
/// Tests inject [database], [loadCertificates], and [clock] so the shared
/// contract suite exercises the production routes without live Google calls.
void registerRefugeRoutes(
  Serverpod pod, {
  String? projectId,
  String? jwtKeyB64Url,
  CrudSql? database,
  CrudDatabaseTarget? databaseTarget,
  Future<SecureTokenCertificates> Function()? loadCertificates,
  DateTime Function()? clock,
  String? allowPreProdDemo,
}) {
  final settings = _resolvedMintSettings(projectId, jwtKeyB64Url);
  pod.webServer.addRoute(HealthRoute(), '/healthz');
  registerPowerSyncTokenRoute(
    pod,
    projectId: settings.projectId,
    jwtKeyB64Url: settings.jwtKeyB64Url,
    loadCertificates: loadCertificates,
    clock: clock,
  );
  registerPreProdDemoTokenRoute(
    pod,
    jwtKeyB64Url: settings.jwtKeyB64Url,
    allowPreProdDemo: allowPreProdDemo,
    clock: clock,
  );
  registerMediaRoutes(pod, jwtKeyB64Url: settings.jwtKeyB64Url, clock: clock);
  pod.webServer.addRoute(
    CrudRoute(
      jwtKeyB64Url: settings.jwtKeyB64Url,
      database: database,
      databaseTarget: databaseTarget,
      clock: clock,
      demoWritesEnabled: preProdDemoEnabled(
        allowPreProdDemo ?? Platform.environment[preProdDemoFlag],
      ),
    ),
    '/batch',
  );
}

/// Binds `POST /api/auth/demo-token`.
///
/// The route answers 404 unless [allowPreProdDemo], or `ALLOW_PREPROD_DEMO`
/// from the process environment when it is omitted, is `true`.
void registerPreProdDemoTokenRoute(
  Serverpod pod, {
  required String jwtKeyB64Url,
  String? allowPreProdDemo,
  DateTime Function()? clock,
}) {
  pod.webServer.addRoute(
    DemoTokenRoute(
      enabled: preProdDemoEnabled(
        allowPreProdDemo ?? Platform.environment[preProdDemoFlag],
      ),
      jwtKeyB64Url: jwtKeyB64Url,
      clock: clock,
    ),
    '/api/auth/demo-token',
  );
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
/// A non-empty process value wins. That is the value a launcher passes to
/// Serverpod and to Compose. `serverpod start` does not load a file itself.
///
/// With the process value empty, `PS_JWK_K` follows the Compose invocation
/// measured with fixture keys. `deploy/preprod/.env` is the runbook
/// `--env-file`: it supplies the key for both PowerSync and the gateway, and
/// it does not fall back to the checkout. Serverpod is not a service in that
/// file. When the file is present the mint uses it, so the JWT matches
/// PowerSync. There is no second launcher.
///
/// Otherwise a checkout `COMPOSE_FILE` matches `docker compose` with no
/// `-f`: the checkout key wins over the compose-project `.env`, and a
/// rejected project key stays unavailable. With no `COMPOSE_FILE`,
/// `infra/.env` matches `docker compose -f infra/compose.yaml`. A rejected
/// key there does not fall back either. `FIREBASE_PROJECT_ID` still comes
/// from the closest `.env` beside `.env.example`. An unreadable file leaves
/// that setting empty. The key is not logged.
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
    // A reader failure must not escape startup. Unrelated routes stay up
    // and the token route reports the mint unavailable.
    Map<String, String> file;
    try {
      file = _tokenFile(
        env,
        dotenv: dotenv,
        dotenvText: dotenvText,
        readDotenv: readDotenv,
        start: dotenvDirectory,
      );
    } on Exception {
      file = const {};
    }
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
  if (dotenvText != null) return _tokenEnv(dotenvText, environment).settings;
  if (readDotenv != null) {
    try {
      return readDotenv();
    } on FileSystemException {
      return const {};
    }
  }
  return _outerTokenEnv(environment, start: start);
}

/// The closest `.env` beside `.env.example` wins over a higher one. An
/// unmarked package file does not. `PS_JWK_K` then follows the Compose
/// source selected for that directory.
Map<String, String> _outerTokenEnv(
  Map<String, String> environment, {
  Directory? start,
}) {
  final origin = start ?? Directory.current;
  final checkoutFile = _checkoutEnv(origin);
  final checkout = _readDotenv(checkoutFile, environment);
  final preprodFile = _namedEnv(origin, 'deploy/preprod');
  final preprod = preprodFile == null ? null : _readDotenv(preprodFile, environment);
  final declared = _declaredComposeFile(
    origin,
    checkoutFile,
    checkout,
    environment,
  );
  final projectFile = declared == null ? _namedEnv(origin, 'infra') : _siblingEnv(declared);
  final project = _readDotenv(projectFile, environment);
  final projectId = _firstText([
    checkout.setting('FIREBASE_PROJECT_ID'),
    preprod?.setting('FIREBASE_PROJECT_ID') ?? '',
    project.setting('FIREBASE_PROJECT_ID'),
  ]);
  final jwtKey = _composeSigningKey(
    explicit: preprod,
    checkout: checkout,
    composeFileSet: declared != null,
    project: project,
    infraSelected: declared == null && projectFile != null,
  );
  return {
    if (projectId.isNotEmpty) 'FIREBASE_PROJECT_ID': projectId,
    if (jwtKey.isNotEmpty) 'PS_JWK_K': jwtKey,
  };
}

/// Absent is empty. Rejected is empty and blocks every later file.
String _composeSigningKey({
  required _Dotenv? explicit,
  required _Dotenv checkout,
  required bool composeFileSet,
  required _Dotenv project,
  required bool infraSelected,
}) {
  if (explicit != null) {
    if (explicit.rejects('PS_JWK_K')) return '';
    return explicit.setting('PS_JWK_K');
  }
  if (composeFileSet) {
    if (project.rejects('PS_JWK_K')) return '';
    final preferred = checkout.setting('PS_JWK_K');
    if (preferred.isNotEmpty) return preferred;
    return project.setting('PS_JWK_K');
  }
  if (infraSelected) {
    if (project.rejects('PS_JWK_K')) return '';
    final preferred = project.setting('PS_JWK_K');
    if (preferred.isNotEmpty) return preferred;
    return checkout.setting('PS_JWK_K');
  }
  return checkout.setting('PS_JWK_K');
}

String _firstText(List<String> values) {
  for (final value in values) {
    if (value.isNotEmpty) return value;
  }
  return '';
}

File? _checkoutEnv(Directory start) {
  var dir = start;
  File? nearest;
  File? marked;
  for (var depth = 0; depth < 5; depth++) {
    final envFile = File('${dir.path}/.env');
    if (envFile.existsSync()) {
      nearest ??= envFile;
      if (File('${dir.path}/.env.example').existsSync()) {
        marked ??= envFile;
      }
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  return marked ?? nearest;
}

/// `deploy/preprod/.env` or `infra/.env` beside its compose file.
File? _namedEnv(Directory start, String directory) {
  var dir = start;
  for (var depth = 0; depth < 5; depth++) {
    final compose = File('${dir.path}/$directory/compose.yaml');
    final env = File('${dir.path}/$directory/.env');
    if (compose.existsSync() && env.existsSync()) return env;
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  return null;
}

File? _siblingEnv(File composeFile) {
  final env = File('${composeFile.parent.path}/.env');
  if (env.existsSync()) return env;
  return null;
}

/// Process `COMPOSE_FILE`, else the checkout file. The first path wins.
File? _declaredComposeFile(
  Directory origin,
  File? checkoutFile,
  _Dotenv checkout,
  Map<String, String> environment,
) {
  final fromProcess = environment['COMPOSE_FILE'] ?? '';
  if (fromProcess.isNotEmpty) return _composePath(origin, fromProcess);
  final fromFile = checkout.setting('COMPOSE_FILE');
  if (fromFile.isEmpty || checkoutFile == null) return null;
  return _composePath(checkoutFile.parent, fromFile);
}

File _composePath(Directory base, String raw) {
  final first = raw.split(':').first.trim();
  if (first.startsWith('/')) return File(first);
  return File('${base.path}/$first');
}

_Dotenv _readDotenv(File? file, Map<String, String> environment) {
  if (file == null) return _Dotenv.empty;
  try {
    return _tokenEnv(file.readAsStringSync(), environment);
  } on FileSystemException {
    return _Dotenv.empty;
  }
}

/// Reads the two token settings. Other names stay available for `${...}`.
///
/// A quoted value may span lines, and that whole value is one assignment.
/// Compose and this reader then see the same key. A tab after `export` is
/// the same prefix as a space. An unterminated quote does not throw and
/// does not publish the following lines as other keys.
_Dotenv _tokenEnv(String raw, Map<String, String> environment) {
  final defined = <String, String>{};
  final rejected = <String>{};
  final source = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  var index = 0;
  while (index < source.length) {
    index = _statementStart(source, index);
    if (index >= source.length) break;
    if (source.startsWith('export', index) &&
        index + 6 < source.length &&
        _horizontalSpace(source.codeUnitAt(index + 6))) {
      index = _skipHorizontal(source, index + 6);
    }
    final separated = _keyAndSeparator(source, index);
    if (separated == null) {
      index = _lineEnd(source, index);
      continue;
    }
    index = _skipHorizontal(source, separated.valueAt);
    final parsed = _scanValue(source, index);
    index = parsed.next;
    if (!parsed.assign) continue;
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
      defined.remove(separated.name);
      rejected.add(separated.name);
      continue;
    }
    defined[separated.name] = resolved;
    rejected.remove(separated.name);
  }
  return _Dotenv(defined, rejected);
}

/// Every assigned name, plus names whose required expression failed.
class _Dotenv {
  const _Dotenv(this.defined, this.rejected);

  static const empty = _Dotenv({}, {});

  final Map<String, String> defined;
  final Set<String> rejected;

  String setting(String name) => defined[name] ?? '';

  bool rejects(String name) => rejected.contains(name);

  Map<String, String> get settings => {
    if (setting('FIREBASE_PROJECT_ID').isNotEmpty)
      'FIREBASE_PROJECT_ID': setting('FIREBASE_PROJECT_ID'),
    if (setting('PS_JWK_K').isNotEmpty) 'PS_JWK_K': setting('PS_JWK_K'),
  };
}

int _statementStart(String source, int index) {
  while (index < source.length) {
    final unit = source.codeUnitAt(index);
    if (unit == 0x0a || _statementSpace(unit)) {
      index++;
      continue;
    }
    if (source[index] == '#') {
      index = _lineEnd(source, index);
      continue;
    }
    return index;
  }
  return index;
}

int _lineEnd(String source, int index) {
  final newline = source.indexOf('\n', index);
  return newline < 0 ? source.length : newline + 1;
}

int _skipHorizontal(String source, int index) {
  while (index < source.length && _horizontalSpace(source.codeUnitAt(index))) {
    index++;
  }
  return index;
}

/// Compose `isSpace`: space, tab, vertical tab, form feed, CR, U+0085, and
/// U+00A0. A line break is not one of these. Quoted text is not trimmed.
bool _horizontalSpace(int unit) =>
    unit == 0x09 ||
    unit == 0x0b ||
    unit == 0x0c ||
    unit == 0x0d ||
    unit == 0x20 ||
    unit == 0x85 ||
    unit == 0xa0;

/// Statement whitespace Compose skips before `export` or a name.
///
/// U+2003 is one of these. It is not removed from a value.
bool _statementSpace(int unit) =>
    _horizontalSpace(unit) ||
    unit == 0x1680 ||
    (unit >= 0x2000 && unit <= 0x200a) ||
    unit == 0x202f ||
    unit == 0x205f ||
    unit == 0x3000;

({String name, int valueAt})? _keyAndSeparator(String source, int index) {
  final start = index;
  while (index < source.length) {
    final unit = source.codeUnitAt(index);
    if (unit == 0x3d || unit == 0x3a) {
      final name = source.substring(start, index).trim();
      if (name.isEmpty || !_nameUnits(name)) return null;
      return (name: name, valueAt: index + 1);
    }
    if (unit == 0x0a) return null;
    index++;
  }
  return null;
}

bool _nameUnits(String name) => name.codeUnits.every(_keyUnit);

bool _keyUnit(int unit) =>
    unit == 0x5f ||
    unit == 0x2e ||
    unit == 0x2d ||
    unit == 0x5b ||
    unit == 0x5d ||
    (unit >= 0x30 && unit <= 0x39) ||
    (unit >= 0x41 && unit <= 0x5a) ||
    (unit >= 0x61 && unit <= 0x7a);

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

/// A quoted value keeps its text, including newlines. An unquoted value
/// stops at the line break and drops a `#` comment.
///
/// Double quotes decode Compose escapes, then interpolation runs. `\$`
/// becomes a literal `$`. Single quotes stay literal, including backslashes.
/// [assign] is false when a quote never closes, so later lines stay inside
/// that value and are not read as other keys.
({String text, bool interpolate, int next, bool assign}) _scanValue(
  String source,
  int index,
) {
  if (index >= source.length) {
    return (text: '', interpolate: false, next: index, assign: true);
  }
  final quote = source[index];
  if (quote == "'" || quote == '"') {
    final quoted = _scanQuoted(source, index, quote);
    if (quoted != null) return quoted;
    return (text: '', interpolate: false, next: source.length, assign: false);
  }
  final newline = source.indexOf('\n', index);
  final end = newline < 0 ? source.length : newline;
  var text = source.substring(index, end);
  // Compose starts an unquoted comment at a space and `#`, not at a tab.
  final comment = text.indexOf(' #');
  if (comment >= 0) text = text.substring(0, comment);
  return (
    text: text.trimRight(),
    interpolate: true,
    next: newline < 0 ? source.length : newline + 1,
    assign: true,
  );
}

/// The inside of a quoted assignment, or null when the quote never closes.
({String text, bool interpolate, int next, bool assign})? _scanQuoted(
  String source,
  int start,
  String quote,
) {
  final chars = StringBuffer();
  var escaped = false;
  for (var i = start + 1; i < source.length; i++) {
    final char = source[i];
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
    final text = quote == "'" ? inner : _expandEscapes(inner);
    return (
      text: text,
      interpolate: quote == '"',
      next: i + 1,
      assign: true,
    );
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
    if (expr.startsWith(':-', i) || expr.startsWith(':+', i) || expr.startsWith(':?', i)) {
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

/// Binds `POST /api/media/upload`, `DELETE /api/media`, and `GET /api/media/file/**`.
///
/// Files are stored under `MEDIA_ROOT` (default `media_store` beside the server).
/// Returned URLs start with `MEDIA_PUBLIC_BASE_URL` (default the pre-prod origin).
void registerMediaRoutes(
  Serverpod pod, {
  required String jwtKeyB64Url,
  DateTime Function()? clock,
  String? mediaRoot,
  String? publicBaseUrl,
}) {
  final base = (publicBaseUrl ?? Platform.environment['MEDIA_PUBLIC_BASE_URL'] ?? '').trim();
  final store = MediaStore(
    root: Directory(mediaRoot ?? Platform.environment['MEDIA_ROOT'] ?? 'media_store'),
    publicBaseUrl: (base.isEmpty ? 'https://belong-dev.refugesite.com' : base).replaceAll(
      RegExp(r'/+$'),
      '',
    ),
  );
  pod.webServer.addRoute(
    MediaUploadRoute(store: store, jwtKeyB64Url: jwtKeyB64Url, clock: clock),
    '/api/media/upload',
  );
  pod.webServer.addRoute(
    MediaDeleteRoute(store: store, jwtKeyB64Url: jwtKeyB64Url, clock: clock),
    '/api/media',
  );
  pod.webServer.addRoute(MediaFileRoute(store: store), '/api/media/file/**');
}
