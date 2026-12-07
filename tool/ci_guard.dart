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
    findings.addAll(await _scanFile(root, entity, skipDirs));
  }
  return findings;
}

/// Scans files Git already tracks under [root].
///
/// A local ignored `.env` is not part of the result. A tracked `.env` still
/// reports `forbidden-filename`.
Future<List<GuardFinding>> scanTracked(Directory root) async {
  final listed = await Process.run('git', ['-C', root.path, 'ls-files', '-z']);
  if (listed.exitCode != 0) {
    throw StateError('git ls-files failed: ${listed.stderr}');
  }
  final findings = <GuardFinding>[];
  final skipDirs = {'.git', '.dart_tool', 'build', 'coverage'};
  final names = '${listed.stdout}'.split('\x00');
  for (final name in names) {
    if (name.isEmpty) continue;
    final relative = name.replaceAll('/', Platform.pathSeparator);
    final entity = File('${root.path}${Platform.pathSeparator}$relative');
    if (!await entity.exists()) continue;
    findings.addAll(await _scanFile(root, entity, skipDirs));
  }
  return findings;
}

Future<List<GuardFinding>> _scanFile(
  Directory root,
  File entity,
  Set<String> skipDirs,
) async {
  final findings = <GuardFinding>[];
  final relative = _relative(root, entity.path);
  if (_skipped(relative, skipDirs)) return findings;
  final name = entity.uri.pathSegments.where((part) => part.isNotEmpty).last;
  if (name == '.env' || name == 'credentials.json' || name == 'id_rsa') {
    findings.add(GuardFinding(relative, 0, 'forbidden-filename'));
    return findings;
  }
  if (_binaryExtension(name)) return findings;
  final text = await _readScanText(entity);
  if (text == null) {
    findings.add(GuardFinding(relative, 0, 'scan-error'));
    return findings;
  }
  final lines = const LineSplitter().convert(text);
  final binary = text.contains('\u0000');
  final exampleEnv = name == '.env.example';
  for (var i = 0; i < lines.length; i++) {
    if (exampleEnv) {
      final token = _populatedForgejoToken(lines[i]);
      if (token != null) {
        findings.add(GuardFinding(relative, i + 1, token));
        continue;
      }
    }
    final rule = _lineRule(lines[i]);
    if (rule == null) continue;
    // A NUL means the file is not plain text. Report secret markers only,
    // and leave an unmarked binary out of the result.
    if (binary && rule != 'token-prefix' && rule != 'private-key') {
      continue;
    }
    findings.add(GuardFinding(relative, i + 1, rule));
  }
  return findings;
}

Future<void> main(List<String> args) async {
  final root = _repoRoot();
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
  if (args.contains('forgejo-fallback')) {
    await _forgejoFallback(root);
    return;
  }
  final findings = await scanTracked(root);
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
  // Generated trees are skipped only at the workspace root so a nested
  // source directory named build or coverage is still checked.
  if (parts.isNotEmpty && skipDirs.contains(parts.first)) return true;
  final name = parts.last;
  return name == 'pubspec_overrides.yaml' || name == 'pubspec.lock';
}

/// Reads [entity] as text. Returns null when the file cannot be decoded or
/// opened, so the caller records `scan-error` instead of a clean pass.
/// ASCII markers in malformed UTF-8 are still visible to [_lineRule] because
/// the bytes are decoded as Latin-1 in that case. The Latin-1 form is
/// returned when it contains a rule hit; otherwise null signals scan-error.
Future<String?> _readScanText(File entity) async {
  List<int> bytes;
  try {
    bytes = await entity.readAsBytes();
  } on FileSystemException {
    return null;
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    final latin = latin1.decode(bytes);
    for (final line in const LineSplitter().convert(latin)) {
      final rule = _lineRule(line);
      if (rule == 'token-prefix' || rule == 'private-key') {
        return latin;
      }
    }
    return null;
  }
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
  final ec = _m('BEGIN EC ', 'PRIVATE KEY');
  if (line.contains(privateKey) ||
      line.contains(openssh) ||
      line.contains(rsa) ||
      line.contains(ec)) {
    return 'private-key';
  }
  final tokenMarkers = [
    _m('gh', 'p_'),
    _m('gh', 'o_'),
    _m('gh', 'u_'),
    _m('gh', 's_'),
    _m('gh', 'r_'),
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
  for (final match in _ipv4.allMatches(line)) {
    final value = match.group(0);
    if (value == '127.0.0.1' || value == '0.0.0.0') continue;
    return 'raw-ip';
  }
  return null;
}

/// One IPv4 address. Alternatives are disjoint so a line cannot backtrack.
final _ipv4 = RegExp(
  r'\b(?:(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.){3}(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\b',
);

/// A tracked example may name [FORGEJO_PUB_TOKEN] only when the value is
/// empty or a variable reference. A literal value is a secret.
String? _populatedForgejoToken(String line) {
  final key = _m('FORGEJO_PUB_', 'TOKEN');
  final index = line.indexOf(key);
  if (index < 0) return null;
  final rest = line.substring(index + key.length).trimLeft();
  if (!rest.startsWith('=')) return null;
  var value = rest.substring(1).trim();
  final comment = value.indexOf(' #');
  if (comment >= 0) value = value.substring(0, comment).trim();
  if ((value.startsWith('"') && value.endsWith('"') && value.length >= 2) ||
      (value.startsWith("'") && value.endsWith("'") && value.length >= 2)) {
    value = value.substring(1, value.length - 1).trim();
  }
  if (value.isEmpty || value.startsWith(r'$')) return null;
  return 'populated-forgejo-token';
}

const _hostedUrl = 'https://pub.refugesite.com/api/packages/refuge/pub';
const _packageCommit = '730231cf8869c401012f821b5fcd4210025badaf';

/// Registries that publish the Forgejo 15 image. Codeberg’s registry
/// sometimes answers 503, so the proof tries the data registry first.
const forgejoImageCandidates = [
  'data.forgejo.org/forgejo/forgejo:15',
  'codeberg.org/forgejo/forgejo:15',
];

Future<void> _forgejoFallback(Directory root) async {
  final provided = Platform.environment['FORGEJO_PUB_TOKEN'] ?? '';
  if (provided.isNotEmpty) {
    await exportTokenForLaterSteps(provided);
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

  final image = await _pullForgejoImage();
  if (image == null) {
    stderr.writeln(
      'SKIPPED: none of ${forgejoImageCandidates.join(', ')} is pullable. '
      'This is not a passing proof.',
    );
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
      image,
    ]);
    if (started.exitCode != 0) {
      stderr.writeln(started.stderr);
      exitCode = started.exitCode == 0 ? 1 : started.exitCode;
      return;
    }
    final base = 'http://127.0.0.1:$port/api/packages/refuge/pub';
    if (!await waitForHttp('http://127.0.0.1:$port/api/healthz')) {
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
      final parent = source.parent;
      if (parent.existsSync()) await parent.delete(recursive: true);
    }

    final mintedToken = token;
    await withEphemeralResolution(
      pubspec: File('${root.path}/pubspec.yaml'),
      ephemeralBase: base,
      body: () async {
        await exportTokenForLaterSteps(mintedToken);
        await _addPubToken(url: base, envVar: 'FORGEJO_PUB_TOKEN');
        final pubGet = await _run(
          'flutter',
          ['pub', 'get'],
          cwd: root.path,
          env: {_m('FORGEJO_PUB_', 'TOKEN'): mintedToken},
          timeout: const Duration(minutes: 5),
        );
        if (pubGet.exitCode != 0) {
          stderr.writeln(_redact('${pubGet.stdout}', mintedToken));
          stderr.writeln(_redact('${pubGet.stderr}', mintedToken));
          exitCode = 1;
          return false;
        }
        keepContainer = Platform.environment['GITHUB_ACTIONS'] == 'true';
        stdout.writeln(
          'forgejo-fallback: PASS ephemeral publish, duplicate response, '
          'authenticated metadata, flutter pub get',
        );
        return keepContainer;
      },
    );
  } finally {
    if (!keepContainer) {
      final removed = await _run('docker', ['rm', '-f', name]);
      if (removed.exitCode != 0) {
        stderr.writeln('docker rm $name exited ${removed.exitCode}');
      }
    }
  }
}

/// Points [pubspec] at [ephemeralBase] while [body] runs.
///
/// Restores the original hosted URL unless [body] returns true. A thrown
/// body restores the file too, including when the temporary server is removed.
Future<void> withEphemeralResolution({
  required File pubspec,
  required String ephemeralBase,
  required Future<bool> Function() body,
}) async {
  final original = await pubspec.readAsString();
  var keep = false;
  try {
    await pubspec.writeAsString(original.replaceAll(_hostedUrl, ephemeralBase));
    keep = await body();
  } finally {
    if (!keep) {
      await pubspec.writeAsString(original);
    }
  }
}

Future<String?> _pullForgejoImage() async {
  for (final image in forgejoImageCandidates) {
    final pull = await _run('docker', [
      'pull',
      image,
    ], timeout: const Duration(minutes: 8));
    if (pull.exitCode == 0) {
      stdout.writeln('forgejo-fallback: using $image');
      return image;
    }
    stderr.writeln(
      'forgejo image $image was not pullable (exit ${pull.exitCode}).',
    );
    stderr.writeln(pull.stderr);
  }
  return null;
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

/// Time left until [deadline], or null when the budget is already spent.
Duration? budgetLeft(DateTime deadline) {
  final left = deadline.difference(DateTime.now());
  if (left <= Duration.zero) return null;
  return left;
}

/// Polls [url] until it answers or [budget] elapses.
///
/// Connecting, reading headers, and reading the body each get only the
/// time still left on one deadline. An exhausted budget is a failed check.
/// The client is closed on the way out, including after a timeout.
Future<bool> waitForHttp(
  String url, {
  Duration budget = const Duration(minutes: 2),
}) async {
  final client = HttpClient();
  final deadline = DateTime.now().add(budget);
  try {
    while (budgetLeft(deadline) != null) {
      try {
        final connect = budgetLeft(deadline);
        if (connect == null) return false;
        final request = await client.getUrl(Uri.parse(url)).timeout(connect);
        final headers = budgetLeft(deadline);
        if (headers == null) return false;
        final response = await request.close().timeout(headers);
        final body = budgetLeft(deadline);
        if (body == null) return false;
        await response.drain<void>().timeout(body);
        if (response.statusCode >= 200 && response.statusCode < 500) {
          return true;
        }
      } on TimeoutException {
        client.close(force: true);
        return false;
      } catch (_) {}
      final left = budgetLeft(deadline);
      if (left == null) break;
      final pause = left < const Duration(seconds: 2)
          ? left
          : const Duration(seconds: 2);
      await Future<void>.delayed(pause);
    }
    return false;
  } finally {
    client.close(force: true);
  }
}

/// Checks out the pinned package commit under a temp directory.
///
/// [run] replaces the process runner in tests. A failure deletes the temp
/// directory before rethrowing. Success leaves it for the caller to remove
/// after publication.
Future<Directory> preparePackageCheckout({
  Future<ProcessResult> Function(
    String executable,
    List<String> args, {
    String? cwd,
    Duration? timeout,
  })?
  run,
}) async {
  final parent = await Directory.systemTemp.createTemp('refuge_demo_src_');
  final dest = Directory('${parent.path}/src');
  Future<ProcessResult> execute(
    String executable,
    List<String> args, {
    String? cwd,
    Duration? timeout,
  }) {
    final runner = run;
    if (runner != null) {
      return runner(executable, args, cwd: cwd, timeout: timeout);
    }
    return _run(
      executable,
      args,
      cwd: cwd,
      timeout: timeout ?? const Duration(minutes: 2),
    );
  }

  try {
    final clone = await execute('git', [
      'clone',
      '--filter=blob:none',
      '--no-checkout',
      'https://github.com/neiljaywarner/refuge-demo.git',
      dest.path,
    ], timeout: const Duration(minutes: 3));
    if (clone.exitCode != 0) {
      throw StateError('git clone failed: ${clone.stderr}');
    }
    final fetch = await execute(
      'git',
      ['fetch', '--depth', '1', 'origin', _packageCommit],
      cwd: dest.path,
      timeout: const Duration(minutes: 3),
    );
    if (fetch.exitCode != 0) {
      throw StateError('git fetch failed: ${fetch.stderr}');
    }
    final checkout = await execute('git', [
      'checkout',
      '--detach',
      'FETCH_HEAD',
    ], cwd: dest.path);
    if (checkout.exitCode != 0) {
      throw StateError('git checkout failed: ${checkout.stderr}');
    }
    return dest;
  } catch (_) {
    if (parent.existsSync()) {
      await parent.delete(recursive: true);
    }
    rethrow;
  }
}

Future<Directory> _checkoutPackagesFixed() => preparePackageCheckout();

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
      ['pub', 'publish', '--force', '-v'],
      cwd: stage.path,
      env: {_m('FORGEJO_PUB_', 'TOKEN'): token},
      timeout: const Duration(minutes: 5),
    );
    final output = _redact('${result.stdout}\n${result.stderr}', token);
    if (repeatPublishAccepted(
      exitCode: result.exitCode,
      output: output,
      allowDuplicate: allowDuplicate,
    )) {
      if (result.exitCode == 0) {
        stdout.writeln('Published ${source.path} to ephemeral Forgejo.');
      } else {
        stdout.writeln('Idempotent duplicate publish accepted.');
      }
      return;
    }
    final name = pubspecField(raw, 'name');
    if (allowDuplicate && name != null) {
      final listed = await _packageStatus(
        Uri.parse('$baseUrl/api/packages/$name'),
        bearer: token,
      );
      stdout.writeln(
        'package availability $name=$listed is not a duplicate proof',
      );
    }
    stderr.writeln(output);
    throw StateError('pub publish failed with exit ${result.exitCode}');
  } finally {
    if (stage.existsSync()) await stage.delete(recursive: true);
  }
}

/// A repeat publish counts only when the attempt itself reports a duplicate.
///
/// A later metadata 200 means the package is listed. It does not prove this
/// attempt uploaded or collided.
bool repeatPublishAccepted({
  required int exitCode,
  required String output,
  required bool allowDuplicate,
}) {
  if (exitCode == 0) return true;
  if (!allowDuplicate) return false;
  final lower = output.toLowerCase();
  // Status token only. A port such as :40937 or a header value of 409 does
  // not count.
  final uploadStatus = RegExp(
    r'(?:http response\s+409\b|status code:?\s*409\b|\(\s*409\b)',
  ).hasMatch(lower);
  final duplicateError =
      lower.contains('already exists') ||
      lower.contains('duplicate version') ||
      lower.contains('duplicate package');
  return uploadStatus || duplicateError;
}

/// Package metadata is available when the authenticated probe is 200.
bool packageListed(int status) => status == 200;

/// Anonymous status is recorded and does not fail the proof.
///
/// Authenticated metadata must be 200. Other anonymous statuses are not
/// evidence that the registry is wrong.
bool metadataProofOk({required int anonymous, required int authenticated}) {
  return authenticated == 200;
}

Future<int?> _packageStatus(Uri uri, {required String bearer}) async {
  try {
    return await exchangeStatus(uri, bearer: bearer);
  } on TimeoutException {
    return null;
  }
}

/// Reads a top-level `name:` or `version:` field from a pubspec.
String? pubspecField(String raw, String field) {
  for (final line in const LineSplitter().convert(raw)) {
    final trimmed = line.trim();
    if (trimmed.startsWith('$field:')) {
      return trimmed.substring(field.length + 1).trim();
    }
  }
  return null;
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
  final anon = await exchangeStatus(uri);
  final auth = await exchangeStatus(uri, bearer: token);
  stdout.writeln('Verified $package metadata (anon=$anon, auth=$auth).');
  if (!metadataProofOk(anonymous: anon, authenticated: auth)) {
    throw StateError('Expected authenticated 200 for $uri, got $auth');
  }
}

/// Reads one metadata response, including its body, within [budget].
///
/// One deadline covers the connection, the headers, and the body. Each wait
/// receives only the time still left. An exhausted budget throws, and the
/// client is closed either way so the proof can remove its container.
Future<int> exchangeStatus(
  Uri uri, {
  String? bearer,
  Duration budget = const Duration(seconds: 30),
}) async {
  final client = HttpClient();
  final deadline = DateTime.now().add(budget);
  try {
    final connect = budgetLeft(deadline);
    if (connect == null) {
      throw TimeoutException('metadata exchange exceeded $budget', budget);
    }
    final request = await client.getUrl(uri).timeout(connect);
    if (bearer != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $bearer');
    }
    final headers = budgetLeft(deadline);
    if (headers == null) {
      throw TimeoutException('metadata exchange exceeded $budget', budget);
    }
    final response = await request.close().timeout(headers);
    final body = budgetLeft(deadline);
    if (body == null) {
      throw TimeoutException('metadata exchange exceeded $budget', budget);
    }
    await response.drain<void>().timeout(body);
    return response.statusCode;
  } on TimeoutException {
    client.close(force: true);
    throw TimeoutException('metadata exchange exceeded $budget', budget);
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

/// Appends [token] to the Actions env file so later steps, including Test,
/// can resolve an env-backed pub credential.
///
/// [githubEnvPath] overrides `GITHUB_ENV` in tests. An empty token or a
/// missing env file is a no-op, which is the local run.
Future<void> exportTokenForLaterSteps(
  String token, {
  String? githubEnvPath,
}) async {
  _mask(token);
  if (token.isEmpty) return;
  final path = githubEnvPath ?? Platform.environment['GITHUB_ENV'];
  if (path == null || path.isEmpty) return;
  await File(
    path,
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
}) {
  return runBounded(executable, args, cwd: cwd, env: env, timeout: timeout);
}

/// Runs a process and returns even when it ignores SIGTERM.
///
/// After [timeout], the process gets SIGTERM. If it is still alive after
/// [killGrace], it gets SIGKILL. Output waits are bounded by the same grace
/// so a stuck pipe cannot block registry or fallback cleanup.
Future<ProcessResult> runBounded(
  String executable,
  List<String> args, {
  String? cwd,
  Map<String, String>? env,
  Duration timeout = const Duration(minutes: 2),
  Duration killGrace = const Duration(seconds: 2),
}) async {
  final process = await Process.start(
    executable,
    args,
    workingDirectory: cwd,
    environment: env == null ? null : {...Platform.environment, ...env},
    runInShell: false,
  );
  final stdoutBuffer = StringBuffer();
  final stderrBuffer = StringBuffer();
  final stdoutDone = Completer<void>();
  final stderrDone = Completer<void>();
  final stdoutSub = process.stdout
      .transform(utf8.decoder)
      .listen(
        stdoutBuffer.write,
        onDone: () => _complete(stdoutDone),
        onError: (Object _) => _complete(stdoutDone),
      );
  final stderrSub = process.stderr
      .transform(utf8.decoder)
      .listen(
        stderrBuffer.write,
        onDone: () => _complete(stderrDone),
        onError: (Object _) => _complete(stderrDone),
      );
  var code = -1;
  try {
    code = await process.exitCode.timeout(timeout);
  } on TimeoutException {
    await _stopProcess(process, grace: killGrace);
    code = -1;
  }
  try {
    await Future.wait<void>([
      stdoutDone.future,
      stderrDone.future,
    ]).timeout(killGrace);
  } on TimeoutException {
    await stdoutSub.cancel();
    await stderrSub.cancel();
    _complete(stdoutDone);
    _complete(stderrDone);
    if (code == -1) process.kill(ProcessSignal.sigkill);
  }
  return ProcessResult(
    process.pid,
    code,
    stdoutBuffer.toString(),
    stderrBuffer.toString(),
  );
}

void _complete(Completer<void> completer) {
  if (!completer.isCompleted) completer.complete();
}

Future<void> _stopProcess(Process process, {required Duration grace}) async {
  process.kill();
  try {
    await process.exitCode.timeout(grace);
  } on TimeoutException {
    process.kill(ProcessSignal.sigkill);
    try {
      await process.exitCode.timeout(grace);
    } on TimeoutException {
      // The caller still returns so its cleanup can run.
    }
  }
}
