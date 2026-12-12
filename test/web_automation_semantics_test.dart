import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/bootstrap/web_automation_semantics.dart';

void main() {
  test(
    'enableWebSemanticsForAutomation is a no-op when not running on web',
    () {
      expect(enableWebSemanticsForAutomation, returnsNormally);
    },
  );
}
