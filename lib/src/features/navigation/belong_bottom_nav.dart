import 'dart:math' as math;

// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_testing/refuge_testing.dart';

import '../feature_config.dart';
import '../notifications/notifications_model.dart';
import '../notifications/notifications_provider.dart';

/// Belong's primary tabs. Messages is omitted when direct messages are off.
enum BelongTab {
  /// Home feed.
  home('Home'),

  /// Notifications.
  notifications('Notifications'),

  /// Direct messages.
  messages('Messages'),

  /// Community search.
  search('Search');

  /// Creates a tab with its visible [label].
  const BelongTab(this.label);

  /// Short label drawn in the bar.
  final String label;
}

/// Tabs visible for [config], in bar order.
List<BelongTab> belongTabsFor(FeatureConfig config) => [
  BelongTab.home,
  BelongTab.notifications,
  if (config.messagesEnabled) BelongTab.messages,
  BelongTab.search,
];

/// Which Belong tab is selected.
final belongTabProvider = StateProvider<BelongTab>((ref) => BelongTab.home);

/// True while Home shows the private Saved for Later list.
final savedForLaterVisibleProvider = StateProvider<bool>((ref) => false);

/// Unread notifications kept on this device. Zero draws no badge.
final unreadNotificationCountProvider = Provider<int>(
  (ref) => unreadNoticeCount(
    ref.watch(notificationsProvider),
    tenantId: ref.watch(bundledTenantPackProvider).slug,
  ),
);

/// WCAG contrast ratio between two opaque colors.
@visibleForTesting
double belongNavContrastRatio(Color foreground, Color background) {
  final first = foreground.computeLuminance();
  final second = background.computeLuminance();
  final lighter = math.max(first, second);
  final darker = math.min(first, second);
  return (lighter + 0.05) / (darker + 0.05);
}

/// Label and icon ink that stays at WCAG AA against the bar surface.
@visibleForTesting
Color belongNavInk(ThemeData theme, {required bool selected}) {
  final background = theme.scaffoldBackgroundColor;
  final onSurface = theme.colorScheme.onSurface;
  final preferred = selected ? theme.colorScheme.primary : onSurface;
  final ink = belongNavContrastRatio(preferred, background) >= 4.5
      ? preferred
      : onSurface;
  if (!selected) return ink;
  final stronger = Color.lerp(ink, onSurface, 0.22)!;
  return belongNavContrastRatio(stronger, background) >= 4.5 ? stronger : ink;
}

IconData _iconFor(BelongTab tab, {required bool selected}) => switch (tab) {
  BelongTab.home => selected ? Icons.home : Icons.home_outlined,
  BelongTab.notifications =>
    selected ? Icons.notifications : Icons.notifications_outlined,
  BelongTab.messages =>
    selected ? Icons.chat_bubble : Icons.chat_bubble_outline,
  BelongTab.search => selected ? Icons.search : Icons.search_outlined,
};

/// Four-tab bar matching production Belong. Paint follows the theme.
///
/// The selected tab is stored here. Notifications shows a local empty state.
/// Messages and Search panels land in later slices.
class BelongBottomNav extends ConsumerWidget {
  /// Creates the bar.
  const BelongBottomNav({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabs = belongTabsFor(ref.watch(featureConfigProvider));
    final chosen = ref.watch(belongTabProvider);
    final current = tabs.contains(chosen) ? chosen : BelongTab.home;
    final unread = ref.watch(unreadNotificationCountProvider);
    final theme = Theme.of(context);

    return Semantics(
      identifier: RefugeSemantics.belongBottomNav,
      child: Material(
        key: const Key('belong_bottom_nav'),
        color: theme.scaffoldBackgroundColor,
        child: SafeArea(
          top: false,
          maintainBottomViewPadding: true,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: theme.colorScheme.primary)),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    for (final tab in tabs)
                      Expanded(
                        child: _NavTab(
                          tab: tab,
                          selected: tab == current,
                          unread: tab == BelongTab.notifications ? unread : 0,
                          onTap: () {
                            ref.read(belongTabProvider.notifier).state = tab;
                            final savedVisible = ref.read(
                              savedForLaterVisibleProvider.notifier,
                            );
                            savedVisible.state = false;
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavTab extends StatelessWidget {
  const _NavTab({
    required this.tab,
    required this.selected,
    required this.unread,
    required this.onTap,
  });

  final BelongTab tab;
  final bool selected;
  final int unread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = belongNavInk(theme, selected: selected);
    final semanticsId = switch (tab) {
      BelongTab.home => RefugeSemantics.bottomNavTabHome,
      BelongTab.notifications => RefugeSemantics.bottomNavTabNotifications,
      BelongTab.messages => RefugeSemantics.bottomNavTabMessages,
      BelongTab.search => RefugeSemantics.bottomNavTabSearch,
    };
    final icon = Icon(
      _iconFor(tab, selected: selected),
      key: Key('bottom_nav_icon_${tab.name}'),
      color: color,
      size: 24,
    );
    final glyph = unread > 0
        ? Badge.count(
            key: const Key('bottom_nav_notifications_badge'),
            count: unread,
            child: icon,
          )
        : icon;
    final label = Text(
      tab.label,
      key: Key('bottom_nav_label_${tab.name}'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12,
        fontWeight: selected ? FontWeight.bold : FontWeight.w600,
        color: color,
      ),
    );
    return Semantics(
      identifier: semanticsId,
      key: Key('bottom_nav_tab_${tab.name}'),
      button: true,
      selected: selected,
      container: true,
      label: '${tab.label} tab',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
            child: Column(
              mainAxisSize: .min,
              mainAxisAlignment: .center,
              children: [
                glyph,
                const SizedBox(height: 2),
                FittedBox(fit: .scaleDown, child: label),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
