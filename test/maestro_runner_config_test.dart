import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_testing/refuge_testing.dart';

void main() {
  test('maestroEnv carries tenant display name for hosting smoke', () {
    const belong = MaestroRunnerConfig(
      appBaseUrl: 'http://127.0.0.1:8080',
      tenantSlug: 'belong',
    );
    expect(belong.maestroEnv['MAESTRO_TENANT_DISPLAY_NAME'], 'Belong');

    const bema = MaestroRunnerConfig(
      appBaseUrl: 'http://127.0.0.1:8080',
      tenantSlug: 'bema',
    );
    expect(bema.maestroEnv['MAESTRO_TENANT_DISPLAY_NAME'], 'Bema Study Group');
  });

  test('parityFlows lists the bottom-nav Maestro suite', () {
    expect(
      MaestroRunnerConfig.parityFlows,
      contains('.maestro/parity/bottom_nav_parity.yaml'),
    );
  });
}
