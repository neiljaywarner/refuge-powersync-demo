import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart' as t;

import '../tool/ci_guard.dart';

/// Fails the process when [condition] is false.
void expect(bool condition, String message) {
  if (!condition) {
    throw StateError(message);
  }
}

void main() {
  t.test('nested build is scanned', _nestedBuildIsScanned);
  t.test('root build stays skipped', _rootBuildStaysSkipped);
  t.test('invalid utf-8 is not a clean scan', _invalidUtf8IsNotClean);
  t.test(
    'a token marker before a NUL is still reported',
    _nulFileWithTokenIsReported,
  );
  t.test('EC private key header is detected', _ecPrivateKeyIsDetected);
  t.test(
    'GitHub App token prefixes are detected',
    _githubAppPrefixesAreDetected,
  );
  t.test(
    'a harmless word is not a GitHub token prefix',
    _harmlessWordIsNotAToken,
  );
  t.test('a tracked symlink is not followed', _trackedSymlinkIsNotFollowed);
  t.test('fixture env file is rejected', _fixtureEnvIsRejected);
  t.test('help preempts forgejo fallback', _helpPreemptsFallback);
  t.test('tracked scan ignores a local env file', _trackedScanIgnoresLocalEnv);
  t.test(
    'ephemeral pubspec is restored when a later step fails',
    _ephemeralPubspecRestoresOnFailure,
  );
  t.test(
    'ephemeral pubspec stays rewritten when the server is kept',
    _ephemeralPubspecKeepsRewriteWhenAsked,
  );
  t.test('health body read is bounded by the deadline', _healthBodyIsBounded);
  t.test('a failed health status does not stop polling', _healthPollsUntilOk);
  t.test(
    'health header and body waits share one budget',
    _healthWaitsShareOneBudget,
  );
  t.test(
    'metadata body read is bounded by the deadline',
    _metadataBodyIsBounded,
  );
  t.test(
    'metadata header and body waits share one budget',
    _metadataWaitsShareOneBudget,
  );
  t.test(
    'authenticated metadata requests pub v2',
    _authenticatedMetadataRequestsPubV2,
  );
  t.test('an exhausted budget is rejected', () {
    final past = DateTime.now().subtract(const Duration(seconds: 1));
    t.expect(budgetLeft(past), t.isNull);
  });
  t.test('a hosted token is exported for later steps', _hostedTokenIsExported);
  t.test(
    'a failed checkout deletes its temp dir',
    _failedCheckoutDeletesTempDir,
  );
  t.test(
    'a finished checkout is kept until the caller deletes it',
    _finishedCheckoutIsKept,
  );
  t.test(
    'a command that ignores SIGTERM is killed',
    _timedOutCommandIsKilled,
    timeout: const t.Timeout(Duration(seconds: 15)),
  );
  t.test('pubspec field reads the package version', () {
    const raw = 'name: refuge_core\nversion: 0.1.0\n';
    t.expect(pubspecField(raw, 'name'), 'refuge_core');
    t.expect(pubspecField(raw, 'version'), '0.1.0');
    const nested =
        'name: app\ndependencies:\n  name: nested\n  version: 9.9.9\n';
    t.expect(pubspecField(nested, 'name'), 'app');
    t.expect(pubspecField(nested, 'version'), t.isNull);
  });
  t.test(
    'pubspec sandbox copies workspace lib trees',
    _pubspecSandboxCopiesWorkspaceLib,
  );
  t.test('decodeWorkspaceEntry strips quotes and comments', () {
    expect(
      decodeWorkspaceEntry("'packages/refuge_testing' # main") ==
          'packages/refuge_testing',
      'single-quoted path with comment',
    );
    expect(
      decodeWorkspaceEntry('"packages/demo_pkg"') == 'packages/demo_pkg',
      'double-quoted path',
    );
    expect(
      decodeWorkspaceEntry('packages/plain') == 'packages/plain',
      'plain path',
    );
  });
  t.test('parseWorkspaceMemberEntries reads workspace header with comment', () {
    const manifest = '''
name: app
workspace: # local member packages
  - packages/demo_pkg
environment:
  sdk: ^3.11.0
''';
    final paths = parseWorkspaceMemberEntries(manifest);
    expect(
      paths.length == 1 && paths.first == 'packages/demo_pkg',
      'workspace header comment must not block parsing, got $paths',
    );
  });
  t.test('parseWorkspaceMemberEntries reads quoted workspace paths', () {
    const manifest = '''
name: app
workspace:
  - 'packages/refuge_testing' # parity
  - "packages/other"
environment:
  sdk: ^3.11.0
''';
    final paths = parseWorkspaceMemberEntries(manifest);
    expect(paths.length == 2, 'expected two workspace paths, got $paths');
    expect(
      paths[0] == 'packages/refuge_testing' && paths[1] == 'packages/other',
      'decoded paths mismatch: $paths',
    );
  });
  t.test(
    'resolveWorkspaceMembers expands packages glob',
    _resolveWorkspaceMembersExpandsGlob,
  );
  t.test('the lockfile must use the temporary registry for both packages', () {
    const registry = 'http://127.0.0.1:9/api/packages/refuge/pub';
    const lock =
        '''
  refuge_core:
    description:
      url: "$registry"
    source: hosted
  refuge_ui:
    description:
      url: "https://pub.dev"
    source: hosted
''';
    t.expect(
      lockfileUsesRegistry(
        lock,
        registry: registry,
        packages: const ['refuge_core', 'refuge_ui'],
      ),
      t.isFalse,
    );
    const slashed =
        '''
  refuge_core:
    dependency: "direct main"
    description:
      name: refuge_core
      sha256: "abc"
      url: "$registry/"
    source: hosted
    version: "0.1.0"
  refuge_ui:
    dependency: "direct main"
    description:
      name: refuge_ui
      sha256: "def"
      url: "$registry/"
    source: hosted
    version: "0.1.0"
''';
    t.expect(
      lockfileUsesRegistry(
        slashed,
        registry: registry,
        packages: const ['refuge_core', 'refuge_ui'],
      ),
      t.isTrue,
    );
  });
  t.test('a local proof isolates the pub credential store', () {
    final isolated = proofPubEnv(
      isolate: true,
      token: 't',
      configHome: '/tmp/cfg',
      pubCache: '/tmp/cache',
    );
    t.expect(isolated['XDG_CONFIG_HOME'], '/tmp/cfg');
    t.expect(isolated['HOME'], '/tmp/cfg');
    t.expect(isolated['PUB_CACHE'], '/tmp/cache');
    final shared = proofPubEnv(isolate: false, token: 't');
    t.expect(shared.containsKey('XDG_CONFIG_HOME'), t.isFalse);
    t.expect(shared.containsKey('HOME'), t.isFalse);
  });
  t.test('anonymous metadata status is not a proof failure', () {
    t.expect(metadataProofOk(anonymous: 401, authenticated: 200), t.isTrue);
    t.expect(metadataProofOk(anonymous: 200, authenticated: 200), t.isTrue);
    t.expect(metadataProofOk(anonymous: 500, authenticated: 200), t.isTrue);
    t.expect(metadataProofOk(anonymous: 401, authenticated: 404), t.isFalse);
  });
  t.test(
    'populated example env literals are rejected',
    _populatedExampleSecretsAreRejected,
  );
  t.test('a raw address is flagged and loopback is not', _rawAddressIsFlagged);
  t.test(
    'stdout is drained on a deadline after exit',
    _stdoutDrainIsBounded,
    timeout: const t.Timeout(Duration(seconds: 8)),
  );
  t.test('forgejo image candidates start with the data registry', () {
    t.expect(
      forgejoImageCandidates.first,
      'data.forgejo.org/forgejo/forgejo:15',
    );
    t.expect(
      forgejoImageCandidates,
      t.contains('codeberg.org/forgejo/forgejo:15'),
    );
  });
}

Future<void> _rawAddressIsFlagged() async {
  final root = await _fixture();
  try {
    final marked = File('${root.path}/hosts.txt');
    final address = '${10}.${1}.${2}.${3}';
    await marked.writeAsString('upstream $address\nlocal 127.0.0.1\n');
    final loopback = File('${root.path}/local.txt');
    await loopback.writeAsString('bind 127.0.0.1 and 0.0.0.0\n');
    final findings = await scanWorkspace(root);
    expect(
      findings.any(
        (finding) =>
            finding.rule == 'raw-ip' && finding.path.endsWith('hosts.txt'),
      ),
      'a public-looking address must be raw-ip, got $findings',
    );
    expect(
      findings.every((finding) => !finding.path.endsWith('local.txt')),
      'loopback and wildcard addresses stay quiet, got $findings',
    );
  } finally {
    await root.delete(recursive: true);
  }
}

Future<void> _populatedExampleSecretsAreRejected() async {
  final root = await _fixture();
  try {
    final example = File('${root.path}/.env.example');
    final key = '${'FORGEJO_PUB_'}TOKEN';
    final jwkKey = '${'PS_JWK_'}K';
    await example.writeAsString(
      '$key=\n$key=\${FORGEJO_PUB_TOKEN}\n$key=\$OTHER\n$key=""\n'
      '$key= # comment\n$key=# comment\n'
      '$key=literal-value\n'
      '$jwkKey=\n$jwkKey=replace-me\n'
      "$jwkKey='replace-me'\n$jwkKey=not-empty\n"
      "$key='#private-value'\n",
    );
    final findings = await scanWorkspace(root);
    final hits = findings
        .where((finding) => finding.rule == 'populated-forgejo-token')
        .toList();
    expect(hits.length == 2, 'expected two populated tokens, got $findings');
    expect(
      hits.first.line == 7,
      'first populated value is line 7, got $findings',
    );
    expect(hits.last.line == 12, 'quoted # literal is line 12, got $findings');
    final keys = findings.where(
      (finding) => finding.rule == 'populated-signing-key',
    );
    expect(keys.length == 1, 'expected one signing key, got $findings');
    expect(keys.single.line == 11, 'signing key is line 11, got $findings');
  } finally {
    await root.delete(recursive: true);
  }
}

Future<void> _authenticatedMetadataRequestsPubV2() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  String? accept;
  server.listen((request) {
    accept = request.headers.value(HttpHeaders.acceptHeader);
    request.response.statusCode = 200;
    request.response.close();
  });
  try {
    await exchangeStatus(
      Uri.parse('http://127.0.0.1:${server.port}/api/packages/refuge_core'),
      bearer: 'test-bearer',
    );
    expect(
      accept == 'application/vnd.pub.v2+json',
      'authenticated metadata must request pub v2, got $accept',
    );
  } finally {
    await server.close(force: true);
  }
}

Future<void> _stdoutDrainIsBounded() async {
  final root = await _fixture();
  final pidFile = File('${root.path}/child.pid');
  try {
    final started = DateTime.now();
    final result = await runBounded(
      'python3',
      [
        '-c',
        'import os,signal,sys,time\n'
            'signal.signal(signal.SIGHUP, signal.SIG_IGN)\n'
            'child=os.fork()\n'
            'if child==0:\n'
            '    signal.signal(signal.SIGHUP, signal.SIG_IGN)\n'
            '    time.sleep(30)\n'
            '    os._exit(0)\n'
            'open(sys.argv[1],"w").write(str(child))\n'
            'os._exit(0)\n',
        pidFile.path,
      ],
      timeout: const Duration(seconds: 5),
      killGrace: const Duration(milliseconds: 400),
    );
    final elapsed = DateTime.now().difference(started);
    expect(
      result.exitCode == 0,
      'parent should exit 0, got ${result.exitCode}',
    );
    expect(
      elapsed < const Duration(seconds: 3),
      'stdout drain was not bounded: $elapsed',
    );
  } finally {
    if (pidFile.existsSync()) {
      final child = pidFile.readAsStringSync().trim();
      if (child.isNotEmpty) {
        await Process.run('kill', ['-9', child]);
      }
    }
    if (root.existsSync()) await root.delete(recursive: true);
  }
}

Future<Directory> _fixture() {
  return Directory.systemTemp.createTemp('ci_guard_case_');
}

Future<void> _nestedBuildIsScanned() async {
  final root = await _fixture();
  try {
    final nested = File('${root.path}/lib/build/config.txt');
    await nested.parent.create(recursive: true);
    await nested.writeAsString('${'gh'}p_example\n');
    final findings = await scanWorkspace(root);
    expect(
      findings.any((finding) => finding.rule == 'token-prefix'),
      'nested lib/build must still be scanned, got $findings',
    );
  } finally {
    await root.delete(recursive: true);
  }
}

Future<void> _rootBuildStaysSkipped() async {
  final root = await _fixture();
  try {
    final generated = File('${root.path}/build/out.txt');
    await generated.parent.create(recursive: true);
    await generated.writeAsString('${'gh'}p_example\n');
    final findings = await scanWorkspace(root);
    expect(
      findings.every((finding) => !finding.path.startsWith('build')),
      'root build output must stay skipped, got $findings',
    );
    final trailingFindings = await scanWorkspace(Directory('${root.path}/'));
    expect(
      trailingFindings.every((finding) => !finding.path.startsWith('build')),
      'trailing-separator root build output must stay skipped, got $trailingFindings',
    );
  } finally {
    await root.delete(recursive: true);
  }
}

Future<void> _nulFileWithTokenIsReported() async {
  final root = await _fixture();
  try {
    final marked = File('${root.path}/secret.bin');
    await marked.writeAsBytes([...utf8.encode('${'gh'}p_example'), 0x00, 0xFF]);
    final quiet = File('${root.path}/quiet.bin');
    await quiet.writeAsBytes([0x00, 0x01, 0x02]);
    final findings = await scanWorkspace(root);
    expect(
      findings.any(
        (finding) =>
            finding.rule == 'token-prefix' &&
            finding.path.endsWith('secret.bin'),
      ),
      'a token before NUL must not scan clean, got $findings',
    );
    expect(
      findings.every((finding) => !finding.path.endsWith('quiet.bin')),
      'an unmarked NUL file stays excluded, got $findings',
    );
  } finally {
    await root.delete(recursive: true);
  }
}

Future<void> _failedCheckoutDeletesTempDir() async {
  String? parentPath;
  Object? error;
  try {
    await preparePackageCheckout(
      run: (executable, args, {cwd, timeout}) async {
        if (args.contains('clone')) {
          final dest = args.last;
          parentPath = Directory(dest).parent.path;
          await Directory(dest).create(recursive: true);
          await File('$dest/populated.txt').writeAsString('kept');
          return ProcessResult(0, 0, '', '');
        }
        return ProcessResult(0, 1, '', 'fetch failed');
      },
    );
  } catch (caught) {
    error = caught;
  }
  expect(error is StateError, 'fetch failure must throw, got $error');
  expect(
    parentPath != null && !Directory(parentPath!).existsSync(),
    'checkout temp dir leaked at $parentPath',
  );
}

Future<void> _finishedCheckoutIsKept() async {
  final dest = await preparePackageCheckout(
    run: (executable, args, {cwd, timeout}) async {
      if (args.contains('clone')) {
        await Directory(args.last).create(recursive: true);
      }
      return ProcessResult(0, 0, '', '');
    },
  );
  try {
    expect(
      dest.existsSync(),
      'a successful checkout must stay until publication finishes',
    );
  } finally {
    if (dest.parent.existsSync()) {
      await dest.parent.delete(recursive: true);
    }
  }
}

Future<void> _timedOutCommandIsKilled() async {
  final started = DateTime.now();
  var cleanedUp = false;
  late ProcessResult result;
  try {
    result = await runBounded(
      '/bin/sh',
      ['-c', 'trap "" TERM; echo up; while :; do :; done'],
      timeout: const Duration(milliseconds: 300),
      killGrace: const Duration(milliseconds: 500),
    );
  } finally {
    cleanedUp = true;
  }
  final elapsed = DateTime.now().difference(started);
  expect(cleanedUp, 'fallback cleanup must run after a timed out command');
  expect(result.exitCode == -1, 'timeout must not look like success: $result');
  expect(
    elapsed < const Duration(seconds: 4),
    'SIGTERM alone left the command running for $elapsed',
  );
  final alive = await Process.run('kill', ['-0', '${result.pid}']);
  expect(alive.exitCode != 0, 'pid ${result.pid} survived the timeout');
}

Future<void> _invalidUtf8IsNotClean() async {
  final root = await _fixture();
  try {
    final marked = File('${root.path}/notes.txt');
    await marked.writeAsBytes([...utf8.encode('${'gh'}p_example\n'), 0xFF]);
    final unmarked = File('${root.path}/odd.txt');
    await unmarked.writeAsBytes([0xFF, 0xFE]);
    final findings = await scanWorkspace(root);
    final rules = findings.map((finding) => finding.rule).toSet();
    expect(
      rules.contains('token-prefix'),
      'malformed notes.txt must still report token-prefix, got $findings',
    );
    expect(
      rules.contains('scan-error'),
      'unreadable odd.txt must report scan-error, got $findings',
    );
  } finally {
    await root.delete(recursive: true);
  }
}

Future<void> _ecPrivateKeyIsDetected() async {
  final root = await _fixture();
  try {
    final pem = File('${root.path}/server.pem');
    final header = '-----${'BEGIN EC '}PRIVATE KEY-----';
    await pem.writeAsString('$header\n');
    final findings = await scanWorkspace(root);
    expect(
      findings.any((finding) => finding.rule == 'private-key'),
      'server.pem EC header must be private-key, got $findings',
    );
  } finally {
    await root.delete(recursive: true);
  }
}

Future<void> _harmlessWordIsNotAToken() async {
  final root = await _fixture();
  try {
    await File('${root.path}/words.txt').writeAsString('highs_and_lows\n');
    await File(
      '${root.path}/cred.txt',
    ).writeAsString('${'gh'}s_exampletoken\n');
    final findings = await scanWorkspace(root);
    expect(
      findings.every((finding) => !finding.path.endsWith('words.txt')),
      'highs_and_lows must not be a token, got $findings',
    );
    expect(
      findings.any(
        (finding) =>
            finding.rule == 'token-prefix' && finding.path.endsWith('cred.txt'),
      ),
      'a standalone prefix must still be a token, got $findings',
    );
  } finally {
    await root.delete(recursive: true);
  }
}

Future<void> _trackedSymlinkIsNotFollowed() async {
  final root = await _fixture();
  try {
    final init = await Process.run('git', [
      'init',
    ], workingDirectory: root.path);
    expect(init.exitCode == 0, 'git init failed: ${init.stderr}');
    final outside = File('${root.path}/outside.txt');
    await outside.writeAsString('${'gh'}p_secret\n');
    final link = Link('${root.path}/notes.txt');
    await link.create(outside.path);
    final homeLink = Link('${root.path}/home-link.txt');
    await homeLink.create('/${'home'}/ci-guard/notes');
    final added = await Process.run('git', [
      'add',
      'notes.txt',
      'home-link.txt',
    ], workingDirectory: root.path);
    expect(added.exitCode == 0, 'git add failed: ${added.stderr}');
    final findings = await scanTracked(root);
    expect(
      findings.every((finding) => finding.rule != 'token-prefix'),
      'a symlink target must not be scanned, got $findings',
    );
    expect(
      findings.any(
        (finding) =>
            finding.rule == 'home-path' &&
            finding.path.endsWith('home-link.txt'),
      ),
      'symlink text must be scanned, got $findings',
    );
  } finally {
    await root.delete(recursive: true);
  }
}

Future<void> _githubAppPrefixesAreDetected() async {
  final root = await _fixture();
  try {
    final prefixes = <String>['${'gh'}u_', '${'gh'}s_', '${'gh'}r_'];
    for (final prefix in prefixes) {
      await File('${root.path}/$prefix.txt').writeAsString('$prefix example\n');
    }
    final findings = await scanWorkspace(root);
    expect(
      findings.where((finding) => finding.rule == 'token-prefix').length == 3,
      'each GitHub App prefix must be token-prefix, got $findings',
    );
  } finally {
    await root.delete(recursive: true);
  }
}

Future<void> _fixtureEnvIsRejected() async {
  final root = await _fixture();
  try {
    await File('${root.path}/.env').writeAsString('');
    final findings = await scanWorkspace(root);
    expect(
      findings.any((finding) => finding.rule == 'forbidden-filename'),
      'a fixture .env must be forbidden-filename, got $findings',
    );
  } finally {
    await root.delete(recursive: true);
  }
}

Future<void> _helpPreemptsFallback() async {
  final temp = await Directory.systemTemp.createTemp('ci_guard_help_');
  try {
    await File('tool/ci_guard.dart').copy('${temp.path}/ci_guard.dart');
    final result = await Process.run('dart', [
      '${temp.path}/ci_guard.dart',
      'forgejo-fallback',
      '--help',
    ]).timeout(const Duration(seconds: 15));
    final out = '${result.stdout}';
    expect(
      result.exitCode == 0,
      'help exit ${result.exitCode}: $out ${result.stderr}',
    );
    expect(out.contains('Usage'), 'help must print Usage, got $out');
    expect(
      !out.contains('SKIPPED'),
      'help must not start the fallback, got $out',
    );
  } finally {
    if (temp.existsSync()) await temp.delete(recursive: true);
  }
}

Future<void> _trackedScanIgnoresLocalEnv() async {
  final root = await _fixture();
  try {
    final init = await Process.run('git', [
      'init',
    ], workingDirectory: root.path);
    expect(init.exitCode == 0, 'git init failed: ${init.stderr}');
    await File('${root.path}/.gitignore').writeAsString('.env\n');
    await File('${root.path}/.env').writeAsString('LOCAL=1\n');
    await File('${root.path}/notes.txt').writeAsString('${'gh'}p_example\n');
    final added = await Process.run('git', [
      'add',
      '-A',
    ], workingDirectory: root.path);
    expect(added.exitCode == 0, 'git add failed: ${added.stderr}');
    final findings = await scanTracked(root);
    expect(
      findings.any((finding) => finding.rule == 'token-prefix'),
      'tracked secret must be reported, got $findings',
    );
    expect(
      findings.every((finding) => finding.rule != 'forbidden-filename'),
      'ignored .env must stay out of the tracked scan, got $findings',
    );
  } finally {
    await root.delete(recursive: true);
  }
}

Future<void> _ephemeralPubspecRestoresOnFailure() async {
  final root = await _fixture();
  try {
    final pubspec = File('${root.path}/pubspec.yaml');
    const original =
        '  hosted: https://pub.refugesite.com/api/packages/refuge/pub\n';
    await pubspec.writeAsString(original);
    Object? error;
    try {
      await withEphemeralResolution(
        pubspec: pubspec,
        ephemeralBase: 'http://127.0.0.1:9/api/packages/refuge/pub',
        body: () async {
          throw StateError('later step failed');
        },
      );
    } catch (caught) {
      error = caught;
    }
    expect(
      error is StateError && '$error'.contains('later step failed'),
      'the callback error must reach the caller, got $error',
    );
    expect(
      await pubspec.readAsString() == original,
      'pubspec was left pointing at a removed server',
    );
  } finally {
    await root.delete(recursive: true);
  }
}

Future<void> _ephemeralPubspecKeepsRewriteWhenAsked() async {
  final root = await _fixture();
  try {
    final pubspec = File('${root.path}/pubspec.yaml');
    const original =
        '  hosted: https://pub.refugesite.com/api/packages/refuge/pub\n';
    await pubspec.writeAsString(original);
    await withEphemeralResolution(
      pubspec: pubspec,
      ephemeralBase: 'http://127.0.0.1:9/api/packages/refuge/pub',
      body: () async => true,
    );
    final kept = await pubspec.readAsString();
    expect(
      kept.contains('http://127.0.0.1:9/api/packages/refuge/pub'),
      'Actions should keep the ephemeral resolution, got $kept',
    );
  } finally {
    await root.delete(recursive: true);
  }
}

Future<HttpServer> _hangingBodyAfter(Duration headerDelay) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    await Future<void>.delayed(headerDelay);
    request.response.bufferOutput = false;
    request.response.statusCode = 200;
    request.response.write('x');
  });
  return server;
}

Future<void> _healthWaitsShareOneBudget() async {
  final server = await _hangingBodyAfter(const Duration(milliseconds: 700));
  final started = DateTime.now();
  final ok = await waitForHttp(
    'http://127.0.0.1:${server.port}/healthz',
    budget: const Duration(milliseconds: 1000),
  );
  final elapsed = DateTime.now().difference(started);
  await server.close(force: true);
  expect(!ok, 'a hanging health body must not count as healthy');
  expect(
    elapsed < const Duration(milliseconds: 1400),
    'health waits did not share one budget: $elapsed',
  );
}

Future<void> _metadataWaitsShareOneBudget() async {
  final server = await _hangingBodyAfter(const Duration(milliseconds: 700));
  final started = DateTime.now();
  Object? error;
  try {
    await exchangeStatus(
      Uri.parse('http://127.0.0.1:${server.port}/api/packages/refuge_core'),
      budget: const Duration(milliseconds: 1000),
    );
  } catch (caught) {
    error = caught;
  }
  final elapsed = DateTime.now().difference(started);
  await server.close(force: true);
  expect(error is TimeoutException, 'expected TimeoutException, got $error');
  expect(
    elapsed < const Duration(milliseconds: 1400),
    'metadata waits did not share one budget: $elapsed',
  );
}

Future<void> _hostedTokenIsExported() async {
  final root = await _fixture();
  try {
    final envFile = File('${root.path}/github.env');
    await envFile.writeAsString('EXISTING=1\n');
    await exportTokenForLaterSteps(
      'hosted-example-token',
      githubEnvPath: envFile.path,
    );
    final written = await envFile.readAsString();
    expect(written.startsWith('EXISTING=1\n'), 'must append, got $written');
    expect(
      written.contains('${'FORGEJO_PUB_'}TOKEN=hosted-example-token\n'),
      'later steps, including Test, need the hosted token, got $written',
    );
  } finally {
    await root.delete(recursive: true);
  }
}

Future<void> _healthPollsUntilOk() async {
  var calls = 0;
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) {
    calls += 1;
    request.response.statusCode = calls == 1 ? 404 : (calls == 2 ? 204 : 200);
    request.response.close();
  });
  try {
    final ok = await waitForHttp(
      'http://127.0.0.1:${server.port}/healthz',
      budget: const Duration(seconds: 8),
    );
    expect(ok, 'a later 200 must count as healthy');
    expect(
      calls >= 3,
      'non-200 statuses including 204 must not end the poll, calls=$calls',
    );
  } finally {
    await server.close(force: true);
  }
}

Future<void> _healthBodyIsBounded() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) {
    request.response.bufferOutput = false;
    request.response.statusCode = 200;
    request.response.write('x');
  });
  final started = DateTime.now();
  final ok = await waitForHttp(
    'http://127.0.0.1:${server.port}/healthz',
    budget: const Duration(milliseconds: 400),
  );
  final elapsed = DateTime.now().difference(started);
  await server.close(force: true);
  expect(!ok, 'a hanging health body must not count as healthy');
  expect(elapsed < const Duration(seconds: 3), 'health wait ran for $elapsed');
}

Future<void> _metadataBodyIsBounded() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) {
    request.response.bufferOutput = false;
    request.response.statusCode = 200;
    request.response.write('x');
  });
  final started = DateTime.now();
  Object? error;
  try {
    await exchangeStatus(
      Uri.parse('http://127.0.0.1:${server.port}/api/packages/refuge_core'),
      budget: const Duration(milliseconds: 400),
    );
  } catch (caught) {
    error = caught;
  }
  final elapsed = DateTime.now().difference(started);
  await server.close(force: true);
  expect(error is TimeoutException, 'expected TimeoutException, got $error');
  expect(
    elapsed < const Duration(seconds: 3),
    'metadata exchange ran for $elapsed',
  );
}

Future<void> _resolveWorkspaceMembersExpandsGlob() async {
  final root = await Directory.systemTemp.createTemp('workspace_glob_');
  try {
    for (final name in ['pkg_a', 'pkg_b']) {
      final dir = Directory('${root.path}/packages/$name');
      await dir.create(recursive: true);
      await File('${dir.path}/pubspec.yaml').writeAsString('name: $name\n');
    }
    await File('${root.path}/pubspec.yaml').writeAsString('''
name: sandbox_app
publish_to: none
workspace:
  - packages/*
environment:
  sdk: ^3.11.0
''');
    final manifest = await File('${root.path}/pubspec.yaml').readAsString();
    final members = resolveWorkspaceMembers(root, manifest);
    expect(members.length == 2, 'expected two packages, got $members');
    expect(
      members.contains('packages/pkg_a') && members.contains('packages/pkg_b'),
      'glob must list both packages: $members',
    );
    final staged = await stagePubspecSandbox(File('${root.path}/pubspec.yaml'));
    try {
      expect(
        File('${staged.path}/packages/pkg_a/pubspec.yaml').existsSync(),
        'glob staging must copy pkg_a pubspec',
      );
      expect(
        File('${staged.path}/packages/pkg_b/pubspec.yaml').existsSync(),
        'glob staging must copy pkg_b pubspec',
      );
    } finally {
      if (staged.existsSync()) await staged.delete(recursive: true);
    }
  } finally {
    await root.delete(recursive: true);
  }
}

Future<void> _pubspecSandboxCopiesWorkspaceLib() async {
  final root = await Directory.systemTemp.createTemp('pubspec_sandbox_');
  try {
    final memberLib = File('${root.path}/packages/demo_pkg/lib/demo_pkg.dart');
    await memberLib.parent.create(recursive: true);
    await memberLib.writeAsString('library;\n');
    await File('${root.path}/packages/demo_pkg/pubspec.yaml').writeAsString('''
name: demo_pkg
resolution: workspace
environment:
  sdk: ^3.11.0
''');
    await File('${root.path}/pubspec.yaml').writeAsString('''
name: sandbox_app
publish_to: none
workspace:
  - packages/demo_pkg
environment:
  sdk: ^3.11.0
''');
    final staged = await stagePubspecSandbox(File('${root.path}/pubspec.yaml'));
    try {
      final copied = File('${staged.path}/packages/demo_pkg/lib/demo_pkg.dart');
      expect(copied.existsSync(), 'staged workspace lib file must exist');
      final text = await copied.readAsString();
      expect(text.contains('library'), 'staged lib must keep source');
    } finally {
      if (staged.existsSync()) await staged.delete(recursive: true);
    }
  } finally {
    await root.delete(recursive: true);
  }
}
