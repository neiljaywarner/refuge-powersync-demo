// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_testing/refuge_testing.dart';
import 'package:refuge_ui/refuge_ui.dart';

import '../tenant/tenant_pack.dart';
import 'sensory_preferences.dart';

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
      identifier: RefugeSemantics.sensoryThemeToggleButton,
      container: true,
      label: 'Sensory settings',
      child: Drawer(
        child: SafeArea(
          child: ListView(
            children: [
              ListTile(
                title: const Text('Sensory settings'),
                trailing: IconButton(
                  key: const Key('close_sensory_drawer_button'),
                  tooltip: 'Close sensory settings',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close),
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
              ListTile(title: Text('Text size (${_fontScaleLabel(scale)})')),
              for (final pick in FontScale.values)
                Semantics(
                  identifier: _fontScaleSemanticsId(pick),
                  button: true,
                  label: _fontScaleLabel(pick),
                  hint: 'Sets the in-app text size to ${_fontScaleLabel(pick)}',
                  selected: scale == pick,
                  excludeSemantics: true,
                  onTap: () => persistSensoryFontScale(context, pick),
                  child: ListTile(
                    title: Text(_fontScaleLabel(pick)),
                    selected: scale == pick,
                    trailing: scale == pick ? const Icon(Icons.check) : null,
                    onTap: () => persistSensoryFontScale(context, pick),
                  ),
                ),
              Semantics(
                identifier: 'sensory_follow_system_text_size',
                toggled: followSystem,
                label: 'Use system text size',
                hint: 'Uses the device text size together with the in-app font scale',
                child: SwitchListTile(
                  title: const Text('Use system text size'),
                  value: followSystem,
                  onChanged: (value) =>
                      ref.read(followSystemTextScalerProvider.notifier).state = value,
                ),
              ),
              Semantics(
                identifier: 'sensory_soundscape_preview',
                toggled: soundscapeOn,
                label: 'Calm soundscapes (preview)',
                hint: 'Turns the calm soundscape preview on or off. This demo plays no audio.',
                child: SwitchListTile(
                  title: const Text('Calm soundscapes (preview)'),
                  subtitle: Text(
                    devChrome
                        ? 'Contract only — no audio in the MIT demo.'
                        : 'Audio preview is not available yet',
                  ),
                  value: soundscapeOn,
                  onChanged: (value) => ref.read(soundscapeEnabledProvider.notifier).state = value,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Human-readable label for each [FontScale] step.
String _fontScaleLabel(FontScale scale) => switch (scale) {
  FontScale.small => 'Standard',
  FontScale.medium => 'Medium',
  FontScale.large => 'Large',
  FontScale.largest => 'Largest (Clarity)',
};

/// V1 Slice 4 font-scale ids mapped onto V2 [FontScale] steps.
String _fontScaleSemanticsId(FontScale scale) => switch (scale) {
  FontScale.small => 'sensory_font_scale_standard',
  FontScale.medium => 'sensory_font_scale_medium',
  FontScale.large => 'sensory_font_scale_large',
  FontScale.largest => 'sensory_font_scale_clarity',
};
