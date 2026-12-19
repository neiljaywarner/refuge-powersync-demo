import 'dart:convert';

// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import '../features/feature_config.dart';
import '../features/navigation/belong_bottom_nav.dart';
import '../ui/demo_session.dart';
import '../ui/refuge_theme.dart';

/// Release channel baked in at compile time (`--dart-define=BUILD_FLAVOR=`).
enum DemoBuildFlavor {
  /// Local developer build.
  dev('dev'),

  /// Partner QA build.
  qa('qa'),

  /// Store-ready production build.
  prod('prod');

  const DemoBuildFlavor(this.wireName);

  /// Value written on the flavor chip.
  final String wireName;

  /// Parses [raw] or returns [dev] when unknown.
  static DemoBuildFlavor parse(String? raw) =>
      switch (raw?.trim().toLowerCase()) {
        'qa' => DemoBuildFlavor.qa,
        'prod' => DemoBuildFlavor.prod,
        _ => DemoBuildFlavor.dev,
      };
}

/// Cross-tenant strings that must not appear outside their pack (regression
/// targets for refuge #1028, #1029, #1066–#1068).
const tenantIsolationMarkers = <String, List<String>>{
  'belong': [
    'Welcome to Belong',
    'Belong on the Spectrum',
    'Welcome Porch',
    'fellowship',
    'autism',
    'sensory',
  ],
  'bema': [
    'Weekly Study Gathering',
    'Text & Context Study Group',
    'Summary questions for this week',
    'Weekly Discussion',
  ],
};

/// All copy keys reviewers expect in each tenant pack.
const requiredCopyKeys = <String>[
  'welcomeTitle',
  'welcomeBody',
  'profileTagline',
  'passwordResetSubject',
  'spaceHeaderTitle',
  'spaceHeaderSubtitle',
  'reflectionSeedBody',
  'emailGreeting',
];

/// Loaded `tenants/<slug>/template.json` plus derived module flags.
class BundledTenantPack {
  /// Creates a pack.
  const BundledTenantPack({
    required this.slug,
    required this.displayName,
    required this.primaryColorHex,
    required this.featureConfig,
    required this.copy,
    required this.showWeeklyStudyCard,
    required this.seedReflections,
  });

  /// Neutral pack for widget tests that only exercise [FeatureConfig].
  factory BundledTenantPack.minimal(FeatureConfig config) => BundledTenantPack(
    slug: 'test',
    displayName: 'Demo Shell',
    primaryColorHex: '#0F766E',
    featureConfig: config,
    copy: const {
      'welcomeTitle': 'Welcome',
      'welcomeBody': 'Test shell',
      'profileTagline': 'Tester',
      'passwordResetSubject': 'Reset password',
      'spaceHeaderTitle': 'Notes',
      'spaceHeaderSubtitle': 'Local only',
      'reflectionSeedBody': 'A quiet note',
      'emailGreeting': 'Hello',
    },
    showWeeklyStudyCard: false,
    seedReflections: const [],
  );

  /// Parses the shared refuge-demo template schema plus `copy`, `modules`, `seed`.
  factory BundledTenantPack.fromJson(Map<String, Object?> json) {
    final tenant = json['tenant'] as Map<String, Object?>? ?? {};
    final slug = (tenant['slug'] ?? 'belong').toString();
    final colors = tenant['colors'] as Map<String, Object?>? ?? {};
    final featureFallback = slug == 'bema'
        ? const FeatureConfig(
            courses: true,
            community: true,
            directMessages: false,
            comments: true,
          )
        : FeatureConfig.communityOnly;
    final featuresJson =
        json['features'] as Map<String, Object?>? ?? <String, Object?>{};
    final modules = json['modules'] as Map<String, Object?>? ?? {};
    final copySection = json['copy'] as Map<String, Object?>? ?? {};
    final copy = <String, String>{
      for (final entry in copySection.entries)
        entry.key: entry.value.toString(),
    };
    final seed = json['seed'] as Map<String, Object?>? ?? {};
    final rawReflections = seed['reflections'] as List<Object?>? ?? const [];
    final reflections = [
      for (final row in rawReflections)
        if (row is Map<Object?, Object?>)
          TenantSeedReflection.fromJson(Map<String, Object?>.from(row)),
    ];

    return BundledTenantPack(
      slug: slug,
      displayName: (tenant['displayName'] ?? 'Refuge Demo').toString(),
      primaryColorHex: (colors['primary'] ?? '#0F766E').toString(),
      featureConfig: FeatureConfig.fromTenantTemplate(
        featuresJson,
        fallback: featureFallback,
      ),
      copy: copy,
      showWeeklyStudyCard: modules['weeklyStudyCard'] == true,
      seedReflections: reflections,
    );
  }

  /// Loads a bundled pack from `tenants/packs.json`.
  static Future<BundledTenantPack> loadBundled(String slug) async {
    final raw = await rootBundle.loadString('tenants/packs.json');
    final catalog = jsonDecode(raw) as Map<String, Object?>;
    final pack = catalog[slug];
    if (pack is! Map<String, Object?>) {
      throw StateError('Unknown tenant slug "$slug" in tenants/packs.json');
    }
    return BundledTenantPack.fromJson(pack);
  }

  /// Tenant slug (`belong`, `bema`, ...).
  final String slug;

  /// Human-readable community title.
  final String displayName;

  /// Brand primary color from the pack.
  final String primaryColorHex;

  /// Module flags for navigation, schema, and the gateway allowlist.
  final FeatureConfig featureConfig;

  /// Per-tenant copy keys (welcome, email templates, headers).
  final Map<String, String> copy;

  /// Whether the optional weekly study card module is enabled.
  final bool showWeeklyStudyCard;

  /// Seed reflections shipped with the pack.
  final List<TenantSeedReflection> seedReflections;

  /// Welcome title copy key.
  String get welcomeTitle => copy['welcomeTitle'] ?? displayName;

  /// Weekly card headline when [showWeeklyStudyCard] is true.
  String? get weeklyStudyTitle => copy['weeklyStudyTitle'];

  /// Weekly card body copy.
  String? get weeklyStudyPrompt => copy['weeklyStudyPrompt'];

  /// Home feed panel title for Maestro semantics ([RefugeSemantics.feedTab]).
  String get feedTitle => copy['feedTitle'] ?? 'Feed';

  /// Builds a starting [DemoSession] from [seedReflections].
  DemoSession seededSession({String personaId = 'maya'}) {
    if (seedReflections.isEmpty) return DemoSession.initial;
    return DemoSession(
      personaId: personaId,
      offline: false,
      reflections: [
        for (final row in seedReflections)
          ReflectionNote(
            id: row.id,
            authorId: 'seed',
            authorName: row.authorName,
            spaceId: 'seed-$slug',
            body: row.body,
          ),
      ],
      comments: const [],
      messages: DemoSession.initial.messages,
      crud: const [],
    );
  }

  /// Returns leaked foreign markers present in [text].
  List<String> foreignMarkersIn(String text) {
    final foreign = <String>[];
    for (final entry in tenantIsolationMarkers.entries) {
      if (entry.key == slug) continue;
      for (final marker in entry.value) {
        if (text.contains(marker)) foreign.add(marker);
      }
    }
    return foreign;
  }
}

/// One seeded reflection row from the template pack.
class TenantSeedReflection {
  /// Creates seed data.
  const TenantSeedReflection({
    required this.id,
    required this.authorName,
    required this.body,
  });

  /// Parses JSON seed row.
  factory TenantSeedReflection.fromJson(Map<String, Object?> json) =>
      TenantSeedReflection(
        id: (json['id'] ?? 'seed').toString(),
        authorName: (json['authorName'] ?? 'Guest').toString(),
        body: (json['body'] ?? '').toString(),
      );

  /// Stable seed id.
  final String id;

  /// Display name for the seeded author.
  final String authorName;

  /// Seed note body (from copy keys).
  final String body;
}

/// Compile-time tenant slug (`--dart-define=TENANT_SLUG=`).
const kDefaultTenantSlug = String.fromEnvironment(
  'TENANT_SLUG',
  defaultValue: 'belong',
);

/// Compile-time build flavor wire value.
const kDefaultBuildFlavorWire = String.fromEnvironment(
  'BUILD_FLAVOR',
  defaultValue: 'dev',
);

/// Compile-time reviewer chrome (`--dart-define=DEV_CHROME=true`).
const kDevChromeDefine = bool.fromEnvironment('DEV_CHROME');

/// Widget tests set this so existing selectors still find reviewer chrome.
/// Stakeholder builds leave it false.
bool debugDevChromeForTests = false;

/// Reviewer chrome is off unless a build flag, `?dev=1`, or a test forces it.
bool resolveDevChromeEnabled() {
  if (debugDevChromeForTests) return true;
  if (kDevChromeDefine) return true;
  return Uri.base.queryParameters['dev'] == '1';
}

/// Copy that belongs behind reviewer chrome, not the stakeholder demo.
bool isDevDisclaimer(String text) {
  const markers = <String>[
    'Contract only',
    'MIT demo',
    'This demo keeps direct messages on the device',
    'Notes stay on this device until the gateway accepts them',
  ];
  return markers.any(text.contains);
}

/// Active release flavor.
final buildFlavorProvider = Provider<DemoBuildFlavor>(
  (ref) => DemoBuildFlavor.parse(kDefaultBuildFlavorWire),
);

/// Reviewer chrome (flavor chip, persona switcher, sync inspector).
final devChromeEnabledProvider = Provider<bool>(
  (ref) => resolveDevChromeEnabled(),
);

/// When true, [demoSessionProvider] boots from [bundledTenantPackProvider] seed rows.
final applyTenantSeedProvider = Provider<bool>((ref) => false);

/// Switches the active bundled tenant pack at runtime (preview mode).
class ActiveBundledTenantPack extends Notifier<BundledTenantPack> {
  @override
  BundledTenantPack build() =>
      BundledTenantPack.minimal(FeatureConfig.communityOnly);

  /// Replaces the pack shown in the shell.
  void show(BundledTenantPack pack) {
    state = pack;
    if (!pack.featureConfig.messagesEnabled &&
        ref.read(belongTabProvider) == BelongTab.messages) {
      ref.read(belongTabProvider.notifier).state = BelongTab.home;
    }
  }

  /// Loads another bundled slug for previews.
  Future<void> previewBundled(String slug) async =>
      show(await BundledTenantPack.loadBundled(slug));
}

/// Bundled `tenants/packs.json` entry driving copy, seeds, and feature flags.
final bundledTenantPackProvider =
    NotifierProvider<ActiveBundledTenantPack, BundledTenantPack>(
      ActiveBundledTenantPack.new,
    );

/// Active module configuration. Override in tests; otherwise follows the pack.
final featureConfigProvider = Provider<FeatureConfig>(
  (ref) => ref.watch(bundledTenantPackProvider).featureConfig,
);

/// Small chip showing tenant slug and build flavor for reviewers.
class BuildFlavorChip extends ConsumerWidget {
  /// Creates the chip.
  const BuildFlavorChip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pack = ref.watch(bundledTenantPackProvider);
    final flavor = ref.watch(buildFlavorProvider);
    final theme = Theme.of(context);
    final metrics = RefugeMetrics.of(context);
    return InputChip(
      key: const Key('build_flavor_chip'),
      label: Text(
        '${pack.slug} · ${flavor.wireName}',
        style: theme.textTheme.labelSmall,
      ),
      padding: metrics.chipPadding,
      visualDensity: VisualDensity.compact,
      onPressed: () async {
        final target = pack.slug == 'bema' ? 'belong' : 'bema';
        await ref
            .read(bundledTenantPackProvider.notifier)
            .previewBundled(target);
      },
    );
  }
}

/// Weekly study card module for the Bema tenant pack.
class WeeklyStudyCard extends ConsumerWidget {
  /// Creates the card.
  const WeeklyStudyCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pack = ref.watch(bundledTenantPackProvider);
    if (!pack.showWeeklyStudyCard) return const SizedBox.shrink();
    final title = pack.weeklyStudyTitle;
    final prompt = pack.weeklyStudyPrompt;
    if (title == null || prompt == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final metrics = RefugeMetrics.of(context);
    return Semantics(
      identifier: 'bema_this_week_card',
      hint: 'This week\'s study gathering title and discussion prompt.',
      child: Card(
        key: const Key('weekly_study_card'),
        child: Padding(
          padding: metrics.pagePadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                identifier: 'bema_weekly_post_body',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium),
                    metrics.gapBox,
                    Text(prompt, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
