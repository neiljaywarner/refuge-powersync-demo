import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

/// Turns on the web semantics DOM for Maestro and Patrol on Flutter web.
///
/// Harmless off web; safe to call before [runApp].
void enableWebSemanticsForAutomation() {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) {
    SemanticsBinding.instance.ensureSemantics();
  }
}
