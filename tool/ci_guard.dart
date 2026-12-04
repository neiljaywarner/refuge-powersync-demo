import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// One privacy or secret finding in a tracked text file.
class GuardFinding {
  /// Creates a finding.
  const GuardFinding(this.path, this.line, this.rule);

  /// Repo-relative path.
  final String path;

  /// 1-based line number. `0` when the finding is the file name.
  final int line;

  /// Stable rule id.
  final String rule;

  @override
  String toString() => '$path:$line: $rule';
}

/// Scans [root] for tracked secrets, home paths, raw IPs, and dependency hosts
/// this demo is not allowed to use.
Future<List<GuardFinding>> scanWorkspace(Directory root) async {
  final findings = <GuardFinding>[];
  final skipDirs = {'.git', '.dart_tool', 'build', 'coverage'};
  await for (final entity in root.list(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final relative = _relative(root, entity.path);
    if (_skipped(relative, skipDirs)) continue;
    final name = entity.uri.pathSegments.where((s) => s.isNotEmpty).last;
    if (name == '.env' || name == 'credentials.json' || name == 'id_rsa') {
      findings.add(GuardFinding(relative, 0, 'forbidden-filename'));
      continue;
    }
    if (_binaryExtension(name)) continue;
    String text;
    try {
      text = await entity.readAsString();
    } on FileSystemException {
      continue;
    } catch (_) {
      continue;
    }
    if (text.contains('\u0000')) continue;
    final lines = const LineSplitter().convert(text);
    for (var i = 0; i < lines.length; i++) {
      final rule = _lineRule(lines[i]);
      if (rule != null) {
        findings.add(GuardFinding(relative, i + 1, rule));
      }
    }
  }
  return findings;
}

Future<void> main(List<String> args) async {
  final root = _repoRoot();
  if (args.contains('forgejo-fallback')) {
    await _forgejoFallback(root);
    return;
  }
  if (args.contains('--help') || args.contains('-h')) {
    stdout.writeln(
      'Usage: dart tool/ci_guard.dart [forgejo-fallback]\n'
      '  (default)         Scan the repo for secrets and disallowed hosts.\n'
      '  forgejo-fallback  Use FORGEJO_PUB_TOKEN when set; otherwise publish\n'
      '                    refuge_core and refuge_ui to an ephemeral Forgejo 15\n'
      '                    and point this checkout at it. Exit 2 means the\n'
      '                    proof did not run. That is not a pass.',
    );
    return;
  }
  final findings = await scanWorkspace(root);
  if (findings.isEmpty) {
    stdout.writeln('ci_guard: no findings');
    return;
  }
  for (final finding in findings) {
    stderr.writeln(finding);
  }
  exitCode = 1;
}

Directory _repoRoot() {
  final script = File.fromUri(Platform.script);
  return script.parent.parent;
}

String _relative(Directory root, String path) {
  final prefix = root.path.endsWith(Platform.pathSeparator)
      ? root.path
      : '${root.path}${Platform.pathSeparator}';
  return path.startsWith(prefix) ? path.substring(prefix.length) : path;
}

bool _skipped(String relative, Set<String> skipDirs) {
  final parts = relative.split(Platform.pathSeparator);
  if (parts.any(skipDirs.contains)) return true;
  final name = parts.last;
  return name == 'pubspec_overrides.yaml' || name == 'pubspec.lock';
}

bool _binaryExtension(String name) {
  const extensions = {
    '.png',
    '.jpg',
    '.jpeg',
    '.gif',
    '.webp',
    '.wasm',
    '.ico',
    '.zip',
    '.gz',
  };
  final lower = name.toLowerCase();
  return extensions.any(lower.endsWith);
}

String _m(String a, String b) => '$a$b';

String? _lineRule(String line) {
  final privateKey = _m('BEGIN ', 'PRIVATE KEY');
  final openssh = _m('BEGIN OPENSSH ', 'PRIVATE KEY');
  final rsa = _m('BEGIN RSA ', 'PRIVATE KEY');
  if (line.contains(privateKey) ||
      line.contains(openssh) ||
      line.contains(rsa)) {
    return 'private-key';
  }
  final tokenMarkers = [
    _m('gh', 'p_'),
    _m('gh', 'o_'),
    _m('github_', 'pat_'),
    _m('AK', 'IA'),
  ];
  for (final marker in tokenMarkers) {
    if (line.contains(marker)) return 'token-prefix';
  }
  final homeMarkers = [_m('/Users', '/'), _m('/home', '/')];
  for (final marker in homeMarkers) {
    if (line.contains(marker)) return 'home-path';
  }
  if (line.contains(_m('mongo', 'db://')) ||
      line.contains(_m('mongo', 'db+srv://'))) {
    return 'mongodb-url';
  }
  if (line.contains(_m('supabase', '.co'))) return 'supabase-host';
  final ipv4 = RegExp(
    r'\b(?:(?:25[0-5]|2[0-4]\d|[01]?\d\d?)\.){3}(?:25[0-5]|2[0-4]\d|[01]?\d\d?)\b',
  );
  for (final match in ipv4.allMatches(line)) {
    final value = match.group(0);
    if (value == '127.0.0.1' || value == '0.0.0.0') continue;
    return 'raw-ip';
  }
  return null;
}

const _hostedUrl = 'https://pub.refugesite.com/api/packages/refuge/pub';
const _packageCommit = '730231cf8869c401012f821b5fcd4210025badaf';
const _forgejoImage = 'codeberg.org/forgejo/forgejo:15';

Future<void> _forgejoFallback(Directory root) async {
  final provided = Platform.environment['FORGEJO_PUB_TOKEN'] ?? '';
  if (provided.isNotEmpty) {
    await _addPubToken(url: _hostedUrl, envVar: 'FORGEJO_PUB_TOKEN');
    stdout.writeln(
      'forgejo-fallback: FORGEJO_PUB_TOKEN is set; using $_hostedUrl',
    );
    final pubGet = await _run(
      'flutter',
      ['pub', 'get'],
      cwd: root.path,
      timeout: const Duration(minutes: 5),
    );
    if (pubGet.exitCode != 0) {
      stderr.writeln(_redact(pubGet.stdout.toString(), provided));
      stderr.writeln(_redact(pubGet.stderr.toString(), provided));
      exitCode = pubGet.exitCode;
    }
    return;
  }

  if (!await _commandExists('docker')) {
    stderr.writeln(
      'SKIPPED: Docker is not on PATH, so the ephemeral Forgejo publish '
      'proof did not run. This is not a passing proof.',
    );
    exitCode = 2;
    return;
  }

  final pull = await _run('docker', [
    'pull',
    _forgejoImage,
  ], timeout: const Duration(minutes: 8));
  if (pull.exitCode != 0) {
    stderr.writeln(
      'SKIPPED: $_forgejoImage is not pullable '
      '(exit ${pull.exitCode}). This is not a passing proof.',
    );
    stderr.writeln(pull.stderr);
    exitCode = 2;
    return;
  }

  final port = await _freePort();
  final name = 'refuge_forgejo_${pid}_$port';
  final password = _randomSecret(24);
  String? token;
  var keepContainer = false;
  try {
    final started = await _run('docker', [
      'run',
      '-d',
      '--name',
      name,
      '-p',
      '127.0.0.1:$port:3000',
      '-e',
      'FORGEJO__database__DB_TYPE=sqlite3',
      '-e',
      'FORGEJO__security__INSTALL_LOCK=true',
      '-e',
      'FORGEJO__service__DISABLE_REGISTRATION=true',
      '-e',
      'FORGEJO__service__REQUIRE_SIGNIN_VIEW=true',
      '-e',
      'FORGEJO__packages__ENABLED=true',
      '-e',
      'FORGEJO__server__ROOT_URL=http://127.0.0.1:$port/',
      _forgejoImage,
    ]);
    if (started.exitCode != 0) {
      stderr.writeln(started.stderr);
      exitCode = started.exitCode == 0 ? 1 : started.exitCode;
      return;
    }
    final base = 'http://127.0.0.1:$port/api/packages/refuge/pub';
    if (!await _waitForHttp('http://127.0.0.1:$port/api/healthz')) {
      stderr.writeln('Forgejo health check failed for $name.');
      exitCode = 1;
      return;
    }
    final user = await _run('docker', [
      'exec',
      '-u',
      'git',
      name,
      'forgejo',
      'admin',
      'user',
      'create',
      '--username',
      'refuge',
      '--password',
      password,
      '--email',
      'refuge-ci@example.com',
      '--admin',
    ]);
    if (user.exitCode != 0) {
      stderr.writeln('Forgejo admin user create failed.');
      stderr.writeln(user.stderr);
      exitCode = 1;
      return;
    }
    final minted = await _run('docker', [
      'exec',
      '-u',
      'git',
      name,
      'forgejo',
      'admin',
      'user',
      'generate-access-token',
      '--username',
      'refuge',
      '--token-name',
      'ci-pub',
      '--scopes',
      'write:package,read:package',
      '--raw',
    ]);
    token = (minted.stdout as String).trim();
    if (minted.exitCode != 0 || token.isEmpty) {
      stderr.writeln('Forgejo token mint failed (token not printed).');
      exitCode = 1;
      return;
    }
    _mask(token);
    final source = await _checkoutPackagesFixed();
    try {
      await _publishStaged(
        source: Directory('${source.path}/packages/refuge_core'),
        baseUrl: base,
        token: token,
        license: File('${source.path}/LICENSE'),
      );
      await _publishStaged(
        source: Directory('${source.path}/packages/refuge_ui'),
        baseUrl: base,
        token: token,
        license: File('${source.path}/LICENSE'),
        allowDuplicate: false,
      );
      await _publishStaged(
        source: Directory('${source.path}/packages/refuge_core'),
        baseUrl: base,
        token: token,
        license: File('${source.path}/LICENSE'),
        allowDuplicate: true,
      );
      await _proveMetadata(baseUrl: base, token: token, package: 'refuge_core');
    } finally {
      if (source.existsSync()) await source.delete(recursive: true);
    }

    final pubspec = File('${root.path}/pubspec.yaml');
    final rewritten = (await pubspec.readAsString()).replaceAll(
      _hostedUrl,
      base,
    );
    await pubspec.writeAsString(rewritten);
    await _exportToken(token);
    await _addPubToken(url: base, envVar: 'FORGEJO_PUB_TOKEN');
    final pubGet = await _run(
      'flutter',
      ['pub', 'get'],
      cwd: root.path,
      env: {...Platform.environment, 'FORGEJO_PUB_TOKEN': token},
      timeout: const Duration(minutes: 5),
    );
    if (pubGet.exitCode != 0) {
      stderr.writeln(_redact('${pubGet.stdout}', token));
      stderr.writeln(_redact('${pubGet.stderr}', token));
      exitCode = 1;
      return;
    }
    keepContainer = Platform.environment['GITHUB_ACTIONS'] == 'true';
    stdout.writeln(
      'forgejo-fallback: PASS ephemeral publish, duplicate, '
      'anonymous 401/403, authenticated 200, flutter pub get',
    );
  } finally {
    if (!keepContainer) {
      await _run('docker', ['rm', '-f', name]);
    }
  }
}

Future<bool> _commandExists(String name) async {
  final result = await _run('which', [name]);
  return result.exitCode == 0 && (result.stdout as String).trim().isNotEmpty;
}

Future<int> _freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

Future<bool> _waitForHttp(String url) async {
  final client = HttpClient();
  try {
    final deadline = DateTime.now().add(const Duration(minutes: 2));
    while (DateTime.now().isBefore(deadline)) {
      try {
        final request = await client.getUrl(Uri.parse(url));
        final response = await request.close().timeout(
          const Duration(seconds: 3),
        );
        await response.drain<void>();
        if (response.statusCode >= 200 && response.statusCode < 500) {
          return true;
        }
      } catch (_) {}
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    return false;
  } finally {
    client.close(force: true);
  }
}

Future<Directory> _checkoutPackagesFixed() async {
  final parent = await Directory.systemTemp.createTemp('refuge_demo_src_');
  final dest = Directory('${parent.path}/src');
  final clone = await _run('git', [
    'clone',
    '--filter=blob:none',
    '--no-checkout',
    'https://github.com/neiljaywarner/refuge-demo.git',
    dest.path,
  ], timeout: const Duration(minutes: 3));
  if (clone.exitCode != 0) {
    throw StateError('git clone failed: ${clone.stderr}');
  }
  final fetch = await _run(
    'git',
    ['fetch', '--depth', '1', 'origin', _packageCommit],
    cwd: dest.path,
    timeout: const Duration(minutes: 3),
  );
  if (fetch.exitCode != 0) {
    throw StateError('git fetch failed: ${fetch.stderr}');
  }
  final checkout = await _run('git', [
    'checkout',
    '--detach',
    'FETCH_HEAD',
  ], cwd: dest.path);
  if (checkout.exitCode != 0) {
    throw StateError('git checkout failed: ${checkout.stderr}');
  }
  return dest;
}

Future<void> _publishStaged({
  required Directory source,
  required String baseUrl,
  required String token,
  required File license,
  bool allowDuplicate = false,
}) async {
  if (!source.existsSync()) {
    throw StateError('Package directory missing: ${source.path}');
  }
  final stage = await Directory.systemTemp.createTemp('refuge_pub_stage_');
  try {
    await _copyDirectory(source, stage);
    final stagedLicense = File('${stage.path}/LICENSE');
    if (!stagedLicense.existsSync() && license.existsSync()) {
      await license.copy(stagedLicense.path);
    }
    final pubspecFile = File('${stage.path}/pubspec.yaml');
    final raw = await pubspecFile.readAsString();
    await pubspecFile.writeAsString(
      _rewritePubspecForPublish(raw, baseUrl: baseUrl),
    );
    await _addPubToken(url: baseUrl, envVar: 'FORGEJO_PUB_TOKEN');
    final flutterPackage = raw.contains('sdk: flutter');
    final tool = flutterPackage ? 'flutter' : 'dart';
    final result = await _run(
      tool,
      ['pub', 'publish', '--force'],
      cwd: stage.path,
      env: {...Platform.environment, 'FORGEJO_PUB_TOKEN': token},
      timeout: const Duration(minutes: 5),
    );
    final output = _redact('${result.stdout}\n${result.stderr}', token);
    if (result.exitCode == 0) {
      stdout.writeln('Published ${source.path} to ephemeral Forgejo.');
      return;
    }
    final duplicate =
        output.contains('409') || output.toLowerCase().contains('already');
    if (allowDuplicate && duplicate) {
      stdout.writeln('Idempotent duplicate publish accepted.');
      return;
    }
    stderr.writeln(output);
    throw StateError('pub publish failed with exit ${result.exitCode}');
  } finally {
    if (stage.existsSync()) await stage.delete(recursive: true);
  }
}

String _rewritePubspecForPublish(String raw, {required String baseUrl}) {
  final lines = const LineSplitter().convert(raw);
  final out = <String>[];
  var inDeps = false;
  var skipPath = false;
  for (final line in lines) {
    final trimmed = line.trim();
    if (trimmed.startsWith('resolution:')) continue;
    if (trimmed.startsWith('publish_to:')) {
      out.add('publish_to: $baseUrl');
      continue;
    }
    if (trimmed == 'dependencies:' || trimmed == 'dev_dependencies:') {
      inDeps = true;
      out.add(line);
      continue;
    }
    if (inDeps && line.isNotEmpty && !line.startsWith(' ')) inDeps = false;
    if (skipPath) {
      skipPath = false;
      if (trimmed.startsWith('path:')) continue;
    }
    if (inDeps && trimmed == 'refuge_core:') {
      out.add(line);
      out.add('    hosted: $baseUrl');
      out.add('    version: ^0.1.0');
      skipPath = true;
      continue;
    }
    out.add(line);
  }
  return '${out.join('\n')}\n';
}

Future<void> _copyDirectory(Directory src, Directory dst) async {
  await for (final entity in src.list(followLinks: false)) {
    final name = entity.uri.pathSegments.where((s) => s.isNotEmpty).last;
    if (name == '.dart_tool' || name == 'build') continue;
    final target = '${dst.path}${Platform.pathSeparator}$name';
    if (entity is Directory) {
      final child = await Directory(target).create(recursive: true);
      await _copyDirectory(entity, child);
    } else if (entity is File) {
      await entity.copy(target);
    }
  }
}

Future<void> _proveMetadata({
  required String baseUrl,
  required String token,
  required String package,
}) async {
  final uri = Uri.parse('$baseUrl/api/packages/$package');
  final client = HttpClient();
  try {
    final anonRequest = await client.getUrl(uri);
    final anon = await anonRequest.close();
    await anon.drain<void>();
    if (anon.statusCode != 401 && anon.statusCode != 403) {
      throw StateError(
        'Expected 401/403 for anonymous $uri, got ${anon.statusCode}',
      );
    }
    final authRequest = await client.getUrl(uri);
    authRequest.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    final auth = await authRequest.close();
    await auth.drain<void>();
    if (auth.statusCode != 200) {
      throw StateError(
        'Expected 200 for authenticated $uri, got ${auth.statusCode}',
      );
    }
    stdout.writeln(
      'Verified $package metadata (anon=${anon.statusCode}, auth=200).',
    );
  } finally {
    client.close(force: true);
  }
}

Future<void> _addPubToken({required String url, required String envVar}) async {
  final result = await _run('dart', [
    'pub',
    'token',
    'add',
    url,
    '--env-var',
    envVar,
  ]);
  if (result.exitCode != 0) {
    throw StateError('dart pub token add failed: ${result.stderr}');
  }
}

Future<void> _exportToken(String token) async {
  _mask(token);
  final githubEnv = Platform.environment['GITHUB_ENV'];
  if (githubEnv == null || githubEnv.isEmpty) return;
  await File(
    githubEnv,
  ).writeAsString('FORGEJO_PUB_TOKEN=$token\n', mode: FileMode.append);
}

void _mask(String token) {
  if (Platform.environment['GITHUB_ACTIONS'] == 'true' && token.isNotEmpty) {
    stdout.writeln('::add-mask::$token');
  }
}

String _redact(String input, String secret) {
  if (secret.isEmpty) return input;
  return input.replaceAll(secret, '[redacted]');
}

String _randomSecret(int length) {
  const alphabet =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  final random = Random.secure();
  return List.generate(
    length,
    (_) => alphabet[random.nextInt(alphabet.length)],
  ).join();
}

Future<ProcessResult> _run(
  String executable,
  List<String> args, {
  String? cwd,
  Map<String, String>? env,
  Duration timeout = const Duration(minutes: 2),
}) async {
  final process = await Process.start(
    executable,
    args,
    workingDirectory: cwd,
    environment: env,
    runInShell: false,
  );
  final stdoutBuffer = StringBuffer();
  final stderrBuffer = StringBuffer();
  final stdoutDone = process.stdout
      .transform(utf8.decoder)
      .listen(stdoutBuffer.write)
      .asFuture<void>();
  final stderrDone = process.stderr
      .transform(utf8.decoder)
      .listen(stderrBuffer.write)
      .asFuture<void>();
  var code = -1;
  try {
    code = await process.exitCode.timeout(timeout);
  } on TimeoutException {
    process.kill();
    code = -1;
  }
  await stdoutDone;
  await stderrDone;
  return ProcessResult(
    process.pid,
    code,
    stdoutBuffer.toString(),
    stderrBuffer.toString(),
  );
}
