// material_ui is not shipped in this Flutter SDK yet. The material library
// is the supported import until that package exists.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'src/auth/firebase_persona_mapping.dart';
import 'src/bootstrap/web_automation_semantics.dart';
import 'src/data/powersync_store.dart';
import 'src/data/refuge_powersync_connector.dart';
import 'src/features/feature_config.dart';
import 'src/sensory/sensory_preferences.dart';
import 'src/tenant/tenant_pack.dart';
import 'src/ui/demo_screen.dart';
import 'src/ui/refuge_theme.dart' show refugeTheme;

/// Boots the bundled tenant pack, then hands off to [RefugePowerSyncDemoApp].
class RefugeBootstrapApp extends ConsumerStatefulWidget {
  /// Creates the bootstrap shell.
  const RefugeBootstrapApp({super.key});

  @override
  ConsumerState<RefugeBootstrapApp> createState() => _RefugeBootstrapAppState();
}

class _RefugeBootstrapAppState extends ConsumerState<RefugeBootstrapApp> {
  var _ready = false;
  Object? _loadError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadTenant());
  }

  Future<void> _loadTenant() async {
    setState(() => _loadError = null);
    try {
      final pack = await BundledTenantPack.loadBundled(kDefaultTenantSlug);
      if (!mounted) return;
      ref.read(bundledTenantPackProvider.notifier).show(pack);
      setState(() => _ready = true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadError = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loadError != null) {
      return MaterialApp(
        home: Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: .min,
              children: [
                Text('Failed to load tenant pack: $_loadError'),
                ElevatedButton(
                  onPressed: _loadTenant,
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (!_ready) {
      return const MaterialApp(
        home: Scaffold(body: Center(child: CircularProgressIndicator())),
      );
    }
    return const RefugePowerSyncDemoApp();
  }
}

/// Public MIT demo shell.
///
/// The home is a [RefugeDemoScreen]. Color, type, spacing, and radius come
/// from [refugeTheme].
class RefugePowerSyncDemoApp extends HookConsumerWidget {
  /// Creates the demo application.
  const RefugePowerSyncDemoApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(sensoryBootstrapProvider);
    final tenant = ref.watch(tenantPackProvider);
    final mode = ref.watch(sensoryModeProvider);
    final fontScale = ref.watch(fontScaleProvider);
    final palette = ref.watch(tenantPaletteProvider);
    final followSystem = ref.watch(followSystemTextScalerProvider);
    final reducedOverride = ref.watch(reducedMotionOverrideProvider);

    return MaterialApp(
      title: tenant.displayName,
      theme: refugeTheme(mode, tenant: palette),
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        final systemScaler = followSystem
            ? mq.textScaler
            : const TextScaler.linear(1);
        final mergedScaler = AppFontTextScaler(
          systemScaler,
          fontScale.multiplier,
        );
        final disableMotion = reducedOverride ?? mq.disableAnimations;
        return MediaQuery(
          data: mq.copyWith(
            textScaler: mergedScaler,
            disableAnimations: disableMotion,
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const RefugeDemoScreen(),
    );
  }
}

Future<void> main() async {
  enableWebSemanticsForAutomation();
  final endpoints = RefugeEndpointConfig.fromEnvironment();
  final store = endpoints == null
      ? null
      : await LivePowerSyncStore.open(
          path: 'refuge_powersync.db',
          endpoints: endpoints,
          config: const FeatureConfig(
            courses: true,
            community: true,
            directMessages: true,
            comments: true,
          ),
          getFirebaseIdToken: currentFirebaseIdToken,
        );
  runApp(
    ProviderScope(
      overrides: [
        if (store != null) sanctuarySyncStoreProvider.overrideWithValue(store),
      ],
      child: const RefugeBootstrapApp(),
    ),
  );
}
