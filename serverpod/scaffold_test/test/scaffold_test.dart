import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('generated server references the health check', () {
    final fromPackage = File(
      '../refuge_ps_server/lib/src/generated/serverpod.dart',
    );
    final serverpod = fromPackage.existsSync()
        ? fromPackage
        : File('serverpod/refuge_ps_server/lib/src/generated/serverpod.dart');
    expect(
      serverpod.existsSync(),
      isTrue,
      reason: 'serverpod create should write the server package',
    );
    expect(serverpod.readAsStringSync(), contains('HealthCheckHandler'));
    final client = fromPackage.existsSync()
        ? Directory('../refuge_ps_client')
        : Directory('serverpod/refuge_ps_client');
    expect(
      client.existsSync(),
      isTrue,
      reason: 'the generated client package stays beside the server',
    );
  });
}
