// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../ui/refuge_theme.dart';

/// Tenant-neutral About dialog with injected name, build stamp, and install note.
class AboutTenantDialog extends StatelessWidget {
  /// Creates the dialog.
  const AboutTenantDialog({
    required this.tenantName,
    required this.buildStamp,
    super.key,
  });

  /// Display name injected by the active tenant pack.
  final String tenantName;

  /// Build identifier injected by the host app.
  final String buildStamp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final metrics = RefugeMetrics.of(context);
    return Semantics(
      identifier: 'about_belong_dialog',
      namesRoute: true,
      label: 'About Belong',
      explicitChildNodes: true,
      child: AlertDialog(
        key: const Key('about_tenant_dialog'),
        scrollable: true,
        title: Text(tenantName, key: const Key('about_tenant_name')),
        content: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            Text('Build $buildStamp', key: const Key('about_build_stamp')),
            metrics.gapBox,
            Text(
              'Share ideas with Vote & Feedback in the app. On a phone, add '
              'this app to your home screen from the browser install prompt '
              'or the Share menu.',
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
        actions: [
          Semantics(
            identifier: 'about_belong_close_button',
            button: true,
            hint: 'Closes the About dialog',
            child: TextButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('Close'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens [AboutTenantDialog] with injected tenant copy.
Future<void> showAboutTenantDialog(
  BuildContext context, {
  required String tenantName,
  required String buildStamp,
}) => showDialog<void>(
  context: context,
  builder: (context) =>
      AboutTenantDialog(tenantName: tenantName, buildStamp: buildStamp),
);
