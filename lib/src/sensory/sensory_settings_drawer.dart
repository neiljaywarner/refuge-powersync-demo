// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_testing/refuge_testing.dart';
import 'package:refuge_ui/refuge_ui.dart';

import '../feedback/about_tenant_dialog.dart';
import '../tenant/tenant_pack.dart';
import 'sensory_preferences.dart';

/// Opens About from the large-text drawer path.
void showAboutTenantDialogFromDrawer(BuildContext context) {
  final container = ProviderScope.containerOf(context);
  final pack = container.read(bundledTenantPackProvider);
  showAboutTenantDialog(
    context,
    tenantName: pack.displayName,
    buildStamp: '0.1.0',
    copy: pack.copy,
    showSensoryControls: true,
  );
}

/// Navigation drawer entries for sensory accessibility settings.
///
/// [RefugeSemantics.sensoryThemeToggleButton] is on this drawer. Automation
/// should open [Scaffold.drawer] before tapping that semantics id.
class SensorySettingsDrawer extends ConsumerWidget {
  /// Creates the drawer.
  const SensorySettingsDrawer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(sensoryModeProvider);
    final scale = ref.watch(fontScaleProvider);
    final followSystem = ref.watch(followSystemTextScalerProvider);
    final soundscapeOn = ref.watch(soundscapeEnabledProvider);
    final devChrome = ref.watch(devChromeEnabledProvider);
    final saveFailure = ref.watch(sensorySaveFailureProvider);

    return Semantics(
      identifier: 'sensory_settings_drawer',
      container: true,
      label: 'Sensory settings',
      child: Drawer(
        child: SafeArea(
          child: ListView(
            children: [
              const ListTile(title: Text('Sensory settings')),
              Semantics(
                identifier: 'banner_learn_more_button',
                button: true,
                label: 'Learn more',
                hint: 'Opens About and comfort settings',
                child: ListTile(
                  title: const Text('Learn more'),
                  onTap: () async {
                    final navigator = Navigator.of(context);
                    final hostContext = navigator.context;
                    await navigator.maybePop();
                    if (hostContext.mounted) {
                      showAboutTenantDialogFromDrawer(hostContext);
                    }
                  },
                ),
              ),
              if (saveFailure != null)
                MaterialBanner(
                  key: const Key('sensory_save_error_banner'),
                  content: Text(saveFailure.message),
                  leading: const Icon(Icons.error_outline),
                  actions: [
                    Semantics(
                      identifier: 'sensory_save_retry',
                      button: true,
                      label: 'Retry',
                      hint: 'Retries saving sensory settings',
                      child: TextButton(
                        key: const Key('sensory_save_retry'),
                        onPressed: () => retrySensorySave(context),
                        child: const Tooltip(
                          message: 'Retry saving sensory settings',
                          child: Text('Retry'),
                        ),
                      ),
                    ),
                  ],
                ),
              const Divider(),
              for (final pick in SensoryMode.values)
                Semantics(
                  identifier: switch (pick) {
                    SensoryMode.sage => 'about_sensory_theme_sage',
                    SensoryMode.contrast => 'about_high_contrast_switch',
                    _ => 'sensory_theme_${pick.name}',
                  },
                  button: true,
                  label: pick.label,
                  hint: 'Applies the ${pick.label} sensory theme',
                  selected: mode == pick,
                  excludeSemantics: true,
                  onTap: () => persistSensoryMode(context, pick),
                  child: ListTile(
                    leading: Icon(pick.icon),
                    title: Text(pick.label),
                    selected: mode == pick,
                    trailing: mode == pick ? const Icon(Icons.check) : null,
                    onTap: () => persistSensoryMode(context, pick),
                  ),
                ),
              const Divider(),
              ListTile(title: Text('Font scale (${scale.name})')),
              for (final pick in FontScale.values)
                Semantics(
                  identifier: _fontScaleSemanticsId(pick),
                  button: true,
                  label: pick.name,
                  hint: 'Sets the in-app font scale to ${pick.name}',
                  selected: scale == pick,
                  excludeSemantics: true,
                  onTap: () => persistSensoryFontScale(context, pick),
                  child: ListTile(
                    title: Text(pick.name),
                    selected: scale == pick,
                    trailing: scale == pick ? const Icon(Icons.check) : null,
                    onTap: () => persistSensoryFontScale(context, pick),
                  ),
                ),
              Semantics(
                identifier: 'sensory_follow_system_text_size',
                toggled: followSystem,
                label: 'Use system text size',
                hint:
                    'Uses the device text size together with the in-app font scale',
                child: SwitchListTile(
                  title: const Text('Use system text size'),
                  value: followSystem,
                  onChanged: (value) =>
                      persistFollowSystemTextScaler(context, value),
                ),
              ),
              Semantics(
                identifier: 'sensory_soundscape_preview',
                toggled: soundscapeOn,
                label: 'Calm soundscapes (preview)',
                hint:
                    'Turns the calm soundscape preview on or off. This demo plays no audio.',
                child: SwitchListTile(
                  title: const Text('Calm soundscapes (preview)'),
                  subtitle: devChrome
                      ? const Text('Contract only — no audio in the MIT demo.')
                      : null,
                  value: soundscapeOn,
                  onChanged: (value) =>
                      ref.read(soundscapeEnabledProvider.notifier).state =
                          value,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// V1 Slice 4 font-scale ids mapped onto V2 [FontScale] steps.
String _fontScaleSemanticsId(FontScale scale) => switch (scale) {
  FontScale.small => 'sensory_font_scale_standard',
  FontScale.medium => 'sensory_font_scale_medium',
  FontScale.large => 'sensory_font_scale_large',
  FontScale.largest => 'sensory_font_scale_clarity',
};
