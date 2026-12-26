import 'dart:io';

/// Fast pre-push guard for changed Dart files.
///
/// Enable once per clone:
///   git config core.hooksPath .githooks
///   chmod +x .githooks/pre-push
Future<void> main() async {
  final changed = await _changedDartFiles();
  if (changed.isEmpty) {
    stdout.writeln('pre_push_check: no changed Dart files.');
    return;
  }

  _checkLineLengths(changed, maxLength: 100);
  await _run('dart', [
    'format',
    '--output=none',
    '--set-exit-if-changed',
    ...changed,
  ]);
  await _run('dart', ['analyze', '--fatal-infos', ...changed]);

  stdout.writeln('pre_push_check: ok (${changed.length} file(s)).');
}

Future<List<String>> _changedDartFiles() async {
  final result = await Process.run('git', [
    'diff',
    '--name-only',
    '--diff-filter=ACMR',
    'origin/main...HEAD',
  ]);
  if (result.exitCode != 0) return [];
  final lines = (result.stdout as String).split('\n');
  return [
    for (final line in lines)
      if (line.endsWith('.dart') &&
          !line.endsWith('.g.dart') &&
          !line.endsWith('.freezed.dart') &&
          !line.contains('/generated/') &&
          File(line).existsSync())
        line,
  ];
}

void _checkLineLengths(List<String> files, {required int maxLength}) {
  final violations = <String>[];
  for (final path in files) {
    final lines = File(path).readAsLinesSync();
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.length > maxLength && !line.trimLeft().startsWith('//')) {
        violations.add('$path:${i + 1} (${line.length} > $maxLength chars)');
      }
    }
  }
  if (violations.isNotEmpty) {
    stderr.writeln('pre_push_check: lines exceed $maxLength characters:');
    for (final v in violations) {
      stderr.writeln('  - $v');
    }
    exit(1);
  }
}

Future<void> _run(String executable, List<String> args) async {
  final result = await Process.run(executable, args);
  stdout.write(result.stdout);
  stderr.write(result.stderr);
  if (result.exitCode != 0) exit(result.exitCode);
}
