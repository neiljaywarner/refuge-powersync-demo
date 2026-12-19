// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_ui/refuge_ui.dart';

import '../sensory/sensory_preferences.dart';
import '../ui/refuge_theme.dart';

/// Tenant-neutral About dialog with injected name, build stamp, and install note.
class AboutTenantDialog extends StatelessWidget {
  /// Creates the dialog.
  const AboutTenantDialog({
    required this.tenantName,
    required this.buildStamp,
    this.copy = const {},
    this.showSensoryControls = false,
    super.key,
  });

  /// Display name injected by the active tenant pack.
  final String tenantName;

  /// Build identifier injected by the host app.
  final String buildStamp;

  /// Optional tenant copy keys such as [aboutHeading].
  final Map<String, String> copy;

  /// When true, exposes high-contrast and font-scale controls.
  final bool showSensoryControls;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final metrics = RefugeMetrics.of(context);
    final aboutHeading = copy['aboutHeading'];
    final palettesHeading = copy['aboutPalettesHeading'];
    final verse = copy['aboutVerse'];
    final buildLabel = copy['aboutBuildLabel'];
    final fontHeading = copy['aboutFontHeading'];
    final supportHeading = copy['aboutSupportHeading'];
    final diagnostics = copy['aboutDiagnostics'];
    return Semantics(
      identifier: 'about_belong_dialog',
      namesRoute: true,
      label: 'About $tenantName',
      explicitChildNodes: true,
      child: AlertDialog(
        key: const Key('about_tenant_dialog'),
        scrollable: true,
        title: Text(tenantName, key: const Key('about_tenant_name')),
        content: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            if (aboutHeading != null && aboutHeading.isNotEmpty) ...[
              Text(aboutHeading, style: theme.textTheme.titleSmall),
              metrics.gapBox,
            ],
            if (verse != null && verse.isNotEmpty) ...[
              Text(verse, style: theme.textTheme.bodyMedium),
              metrics.gapBox,
            ],
            Text(
              buildLabel == null || buildLabel.isEmpty
                  ? 'Build $buildStamp'
                  : '$buildLabel $buildStamp',
              key: const Key('about_build_stamp'),
            ),
            metrics.gapBox,
            Text(
              'Share ideas with Vote & Feedback in the app. On a phone, add '
              'this app to your home screen from the browser install prompt '
              'or the Share menu.',
              style: theme.textTheme.bodyMedium,
            ),
            if (palettesHeading != null && palettesHeading.isNotEmpty) ...[
              metrics.gapBox,
              Text(palettesHeading, style: theme.textTheme.titleSmall),
            ],
            if (showSensoryControls) ...[
              metrics.gapBox,
              const _AboutSensoryControls(),
            ],
            if (fontHeading != null && fontHeading.isNotEmpty) ...[
              metrics.gapBox,
              Text(fontHeading, style: theme.textTheme.titleSmall),
            ],
            if (supportHeading != null && supportHeading.isNotEmpty) ...[
              metrics.gapBox,
              Text(supportHeading, style: theme.textTheme.titleSmall),
            ],
            if (diagnostics != null && diagnostics.isNotEmpty) ...[
              metrics.gapBox,
              Text(diagnostics, style: theme.textTheme.bodyMedium),
            ],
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

class _AboutSensoryControls extends ConsumerWidget {
  const _AboutSensoryControls();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(sensoryModeProvider);
    final scale = ref.watch(fontScaleProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          identifier: 'about_high_contrast_switch',
          toggled: mode == SensoryMode.contrast,
          label: 'High contrast',
          hint: 'Turns the high contrast theme on or off',
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('High contrast'),
            value: mode == SensoryMode.contrast,
            onChanged: (enabled) => persistSensoryMode(
              context,
              enabled ? SensoryMode.contrast : SensoryMode.sage,
            ),
          ),
        ),
        Semantics(
          identifier: 'about_sensory_theme_sage',
          button: true,
          selected: mode == SensoryMode.sage,
          label: SensoryMode.sage.label,
          hint: 'Applies the calm sage theme',
          child: TextButton(
            onPressed: () {
              persistSensoryMode(context, SensoryMode.sage);
              Navigator.of(context).maybePop();
            },
            child: Text(SensoryMode.sage.label),
          ),
        ),
        Semantics(
          identifier: 'sensory_font_scale_standard',
          button: true,
          selected: scale == FontScale.small,
          label: 'Standard text size',
          hint: 'Restores the standard in-app font scale',
          child: TextButton(
            onPressed: () {
              persistSensoryFontScale(context, FontScale.small);
              Navigator.of(context).maybePop();
            },
            child: const Text('Standard'),
          ),
        ),
        Semantics(
          identifier: 'sensory_font_scale_clarity',
          button: true,
          selected: scale == FontScale.largest,
          label: 'Largest text size',
          hint: 'Uses the largest in-app font scale',
          child: TextButton(
            onPressed: () {
              persistSensoryFontScale(context, FontScale.largest);
              Navigator.of(context).maybePop();
            },
            child: const Text('Largest'),
          ),
        ),
      ],
    );
  }
}

/// Opens [AboutTenantDialog] with injected tenant copy.
Future<void> showAboutTenantDialog(
  BuildContext context, {
  required String tenantName,
  required String buildStamp,
  Map<String, String> copy = const {},
  bool showSensoryControls = false,
}) => showDialog<void>(
  context: context,
  builder: (context) => AboutTenantDialog(
    tenantName: tenantName,
    buildStamp: buildStamp,
    copy: copy,
    showSensoryControls: showSensoryControls,
  ),
);
