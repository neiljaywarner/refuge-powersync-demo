/// Shared black-box fixtures: semantics-id contract, tenant packs, Maestro env.
library;

import 'dart:io';

/// Stable `Semantics.identifier` values shared by Maestro, BDD, and Patrol.
abstract final class RefugeSemantics {
  /// Bump when ids are added or removed; Maestro docs reference this number.
  static const int contractVersion = 1;

  /// Bottom navigation chrome.
  static const String belongBottomNav = 'belong_bottom_nav';

  /// Home feed panel (production Maestro `feed_tab`).
  static const String feedTab = 'feed_tab';

  /// Bottom-nav tabs (Flutter widget keys and semantics stay aligned).
  static const String bottomNavTabHome = 'bottom_nav_tab_home';

  /// Notifications tab.
  static const String bottomNavTabNotifications =
      'bottom_nav_tab_notifications';

  /// Messages tab.
  static const String bottomNavTabMessages = 'bottom_nav_tab_messages';

  /// Search tab.
  static const String bottomNavTabSearch = 'bottom_nav_tab_search';

  /// Profile entry in the app bar (production #719).
  static const String profileAvatarButton = 'profile_avatar_button';

  /// Reflection / note composer region.
  static const String reflectionComposer = 'reflection_composer';

  /// Sensory theme control.
  static const String sensoryThemeToggleButton = 'sensory_theme_toggle_button';

  /// Published contract. Removing a member breaks [refugeSemanticsContractBaseline].
  static const Set<String> published = {
    belongBottomNav,
    feedTab,
    bottomNavTabHome,
    bottomNavTabNotifications,
    bottomNavTabMessages,
    bottomNavTabSearch,
    profileAvatarButton,
    reflectionComposer,
    sensoryThemeToggleButton,
  };

  /// Human hint when automation cannot find an element by contract id.
  static String missingContractHint(String id) =>
      'Maestro/BDD: semantics id "$id" is not on screen. '
      'Check RefugeSemantics.contractVersion=$contractVersion '
      'and RefugeSemantics.published; restore "$id" or update the flow.';

  /// Throws when [id] was dropped from the published contract.
  static void ensurePublished(String id) {
    if (published.contains(id)) return;
    throw ArgumentError(missingContractHint(id));
  }
}

/// Frozen v1 list for regression tests. Do not edit unless bumping
/// [RefugeSemantics.contractVersion].
const refugeSemanticsContractBaseline = <String>{
  'belong_bottom_nav',
  'feed_tab',
  'bottom_nav_tab_home',
  'bottom_nav_tab_notifications',
  'bottom_nav_tab_messages',
  'bottom_nav_tab_search',
  'profile_avatar_button',
  'reflection_composer',
  'sensory_theme_toggle_button',
};

/// Per-tenant copy injected at app start (`tenants/<slug>/template.json` in
/// refuge-demo). Packages stay tenant-neutral; only packs carry display names.
final class TenantPack {
  /// Creates a pack.
  const TenantPack({
    required this.slug,
    required this.displayName,
    required this.feedTitle,
  });

  /// Belong parity tenant (Maestro smoke expects this title on screen).
  static const belong = TenantPack(
    slug: 'belong',
    displayName: 'Belong',
    feedTitle: 'Feed',
  );

  /// Bema white-label tenant.
  static const bema = TenantPack(
    slug: 'bema',
    displayName: 'Bema Study Group',
    feedTitle: 'Feed',
  );

  /// Tenant slug, e.g. `belong` or `bema`.
  final String slug;

  /// App bar / hosting smoke string.
  final String displayName;

  /// Home panel heading (semantics label for [RefugeSemantics.feedTab]).
  final String feedTitle;

  /// Resolves a pack for Maestro/BDD overrides.
  static TenantPack forSlug(String slug) => switch (slug) {
    'bema' => bema,
    _ => belong,
  };
}

/// Configuration-only targeting for the shared Maestro web suite.
final class MaestroRunnerConfig {
  /// Creates config.
  const MaestroRunnerConfig({
    required this.appBaseUrl,
    required this.tenantSlug,
  });

  /// Default belong-dev web base URL.
  static const defaultAppBaseUrl = 'http://127.0.0.1:8080';

  /// Default tenant slug for parity flows.
  static const defaultTenantSlug = 'belong';

  /// Reads `MAESTRO_APP_BASE_URL` and `MAESTRO_TENANT_SLUG`.
  factory MaestroRunnerConfig.fromPlatformEnvironment() {
    final env = Platform.environment;
    return MaestroRunnerConfig(
      appBaseUrl: env['MAESTRO_APP_BASE_URL'] ?? defaultAppBaseUrl,
      tenantSlug: env['MAESTRO_TENANT_SLUG'] ?? defaultTenantSlug,
    );
  }

  /// Base URL for `url: ${MAESTRO_APP_BASE_URL}` in web flows.
  final String appBaseUrl;

  /// Selects [TenantPack.forSlug].
  final String tenantSlug;

  /// Environment entries forwarded to `maestro test --env`.
  Map<String, String> get maestroEnv => {
    'MAESTRO_APP_BASE_URL': appBaseUrl,
    'MAESTRO_TENANT_SLUG': tenantSlug,
    'MAESTRO_TENANT_DISPLAY_NAME': TenantPack.forSlug(tenantSlug).displayName,
  };

  /// Relative web flows shipped with this repo.
  static const webFlows = <String>[
    'packages/refuge_testing/maestro/web/dev_hosting_smoke.yaml',
  ];

  /// Black-box mobile parity flows (Maestro native; Patrol twin in
  /// `integration_test/parity/`).
  static const parityFlows = <String>['.maestro/parity/bottom_nav_parity.yaml'];
}
