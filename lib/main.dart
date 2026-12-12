// material_ui is not shipped in this Flutter SDK yet. The material library
// is the supported import until that package exists.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'src/bootstrap/web_automation_semantics.dart';
import 'src/ui/demo_screen.dart';
import 'src/ui/refuge_theme.dart';

/// Public MIT demo shell.
///
/// The home is a [RefugeDemoScreen]. Color, type, spacing, and radius come
/// from [refugeTheme].
class RefugePowerSyncDemoApp extends HookConsumerWidget {
  /// Creates the demo application.
  const RefugePowerSyncDemoApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(sensoryModeProvider);
    return MaterialApp(
      title: 'Text & Context Study Group',
      theme: refugeTheme(mode),
      home: const RefugeDemoScreen(),
    );
  }
}

void main() {
  enableWebSemanticsForAutomation();
  runApp(const ProviderScope(child: RefugePowerSyncDemoApp()));
}
