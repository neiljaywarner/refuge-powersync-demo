// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/feedback/about_tenant_dialog.dart';
import 'package:refuge_powersync_demo/src/ui/refuge_theme.dart';
import 'package:refuge_ui/refuge_ui.dart';

/// Usage: the about dialog is shown
Future<void> theAboutDialogIsShown(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: refugeTheme(SensoryMode.sage),
      home: const AboutTenantDialog(tenantName: 'Belong', buildStamp: '0.1.0'),
    ),
  );
  await tester.pumpAndSettle();
}
