// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'feature_config.dart';

/// Rail of enabled modules. Type and color come from the surrounding theme.
class ModuleRail extends HookConsumerWidget {
  /// Creates the rail.
  const ModuleRail({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = ref.watch(featureConfigProvider).navLabels;
    final style = Theme.of(context).textTheme.titleMedium;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final label in labels) Text(label, style: style)],
    );
  }
}
