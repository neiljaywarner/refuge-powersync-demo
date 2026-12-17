// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_testing/refuge_testing.dart';
import 'package:refuge_ui/refuge_ui.dart';

import 'sensory_preferences.dart';

/// Navigation drawer entries for sensory accessibility settings.
class SensorySettingsDrawer extends ConsumerWidget {
  /// Creates the drawer.
  const SensorySettingsDrawer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(sensoryModeProvider);
    final scale = ref.watch(fontScaleProvider);
    final followSystem = ref.watch(followSystemTextScalerProvider);
    final soundscapeOn = ref.watch(soundscapeEnabledProvider);
    final saveFailure = ref.watch(sensorySaveFailureProvider);

    return Semantics(
      identifier: RefugeSemantics.sensoryThemeToggleButton,
      container: true,
      label: 'Sensory settings',
      child: Drawer(
        child: SafeArea(
          child: ListView(
            children: [
              const ListTile(title: Text('Sensory settings')),
              if (saveFailure != null)
                MaterialBanner(
                  key: const Key('sensory_save_error_banner'),
                  content: Text(saveFailure.message),
                  leading: const Icon(Icons.error_outline),
                  actions: [
                    TextButton(
                      key: const Key('sensory_save_retry'),
                      onPressed: () => retrySensorySave(context),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              const Divider(),
              for (final pick in SensoryMode.values)
                ListTile(
                  leading: Icon(pick.icon),
                  title: Text(pick.label),
                  selected: mode == pick,
                  trailing: mode == pick ? const Icon(Icons.check) : null,
                  onTap: () => persistSensoryMode(context, pick),
                ),
              const Divider(),
              ListTile(title: Text('Font scale (${scale.name})')),
              for (final pick in FontScale.values)
                ListTile(
                  title: Text(pick.name),
                  selected: scale == pick,
                  trailing: scale == pick ? const Icon(Icons.check) : null,
                  onTap: () => persistSensoryFontScale(context, pick),
                ),
              SwitchListTile(
                title: const Text('Use system text size'),
                value: followSystem,
                onChanged: (value) =>
                    ref.read(followSystemTextScalerProvider.notifier).state =
                        value,
              ),
              const Divider(),
              ListTile(title: Text('Font scale (${scale.name})')),
              for (final pick in FontScale.values)
                ListTile(
                  title: Text(pick.name),
                  trailing: scale == pick ? const Icon(Icons.check) : null,
                  onTap: () => persistSensoryFontScale(context, pick),
                ),
              SwitchListTile(
                title: const Text('Use system text size'),
                value: followSystem,
                onChanged: (value) =>
                    ref.read(followSystemTextScalerProvider.notifier).state =
                        value,
              ),
              SwitchListTile(
                title: const Text('Calm soundscapes (preview)'),
                subtitle: const Text(
                  'Contract only — no audio in the MIT demo.',
                ),
                value: soundscapeOn,
                onChanged: (value) =>
                    ref.read(soundscapeEnabledProvider.notifier).state = value,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
