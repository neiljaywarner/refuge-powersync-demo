import 'dart:async';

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
import 'src/ui/demo_session.dart';
import 'src/ui/refuge_theme.dart' show refugeTheme;

/// Boots the bundled tenant pack and PowerSync store, then hands off to
/// [RefugePowerSyncDemoApp].
class RefugeBootstrapApp extends ConsumerStatefulWidget {
  /// Creates the bootstrap shell.
  ///
  /// [openStore] overrides the default environment-based PowerSync open path
  /// and is intended for tests.
  const RefugeBootstrapApp({super.key, this.openStore});

  /// Optional store opener used instead of [LivePowerSyncStore.open].
  final Future<SanctuarySyncStore?> Function()? openStore;

  @override
  ConsumerState<RefugeBootstrapApp> createState() => _RefugeBootstrapAppState();
}

class _RefugeBootstrapAppState extends ConsumerState<RefugeBootstrapApp> {
  var _ready = false;
  Object? _loadError;
  SanctuarySyncStore? _store;
  Future<void> Function()? _flushPendingWrites;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    final store = _store;
    final flush = _flushPendingWrites;
    _store = null;
    _flushPendingWrites = null;
    if (store != null) {
      final pendingWrites = flush?.call() ?? Future<void>.value();
      unawaited(_closeStoreAfterFlush(store, pendingWrites));
    }
    super.dispose();
  }

  Future<void> _closeStoreAfterFlush(
    SanctuarySyncStore store,
    Future<void> pendingWrites,
  ) async {
    try {
      await pendingWrites;
    } catch (_) {
      // Queued write errors are handled by DemoSessionNotifier; always close store.
    } finally {
      await store.close();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loadError = null;
      _ready = false;
    });
    SanctuarySyncStore? opened;
    try {
      final pack = await BundledTenantPack.loadBundled(kDefaultTenantSlug);
      opened = await _openStore();
      if (!mounted) {
        await opened?.close();
        return;
      }
      final previous = _store;
      final previousFlush = _flushPendingWrites;
      _store = opened;
      if (previous != null) {
        final pendingWrites = previousFlush?.call() ?? Future<void>.value();
        unawaited(_closeStoreAfterFlush(previous, pendingWrites));
      }
      ref.read(bootstrappedSanctuarySyncStoreProvider.notifier).state = opened;
      ref.read(bundledTenantPackProvider.notifier).show(pack);
      _flushPendingWrites = opened == null
          ? null
          : ref.read(demoSessionProvider.notifier).flush;
      setState(() => _ready = true);
    } catch (error) {
      await opened?.close();
      if (!mounted) return;
      setState(() => _loadError = error);
    }
  }

  Future<SanctuarySyncStore?> _openStore() async {
    final override = widget.openStore;
    if (override != null) return override();
    final endpoints = RefugeEndpointConfig.fromEnvironment();
    if (endpoints == null) return null;
    return LivePowerSyncStore.open(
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
                Text('Failed to start: $_loadError'),
                ElevatedButton(onPressed: _load, child: const Text('Retry')),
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

void main() {
  enableWebSemanticsForAutomation();
  runApp(const ProviderScope(child: RefugeBootstrapApp()));
}
