import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../tenant/tenant_pack.dart';
import 'notifications_model.dart';

/// Sample notices used by widget tests that exercise unread and deep-link paths.
List<NotificationNotice> seededDemoNotices(String tenantId) => [
  NotificationNotice(
    id: '$tenantId-notice-1',
    tenantId: tenantId,
    memberId: 'maya',
    title: 'New reply on your reflection',
    body: 'Alex responded in Evening Gratitude.',
    targetRoute: '/threads/reflection-1',
    isRead: false,
    createdAt: DateTime(2026, 12, 16, 18, 30),
  ),
  NotificationNotice(
    id: '$tenantId-notice-2',
    tenantId: tenantId,
    memberId: 'maya',
    title: 'Direct message from Jordan',
    body: 'Checking in before Sunday gathering.',
    targetRoute: '/messages/dm-jordan',
    isRead: false,
    createdAt: DateTime(2026, 12, 16, 17, 15),
  ),
  NotificationNotice(
    id: '$tenantId-notice-3',
    tenantId: tenantId,
    memberId: 'maya',
    title: 'Weekly study guide ready',
    body: 'Quiet rhythms for this week are now available.',
    targetRoute: '/home',
    isRead: true,
    createdAt: DateTime(2026, 12, 15, 9, 0),
  ),
];

/// Live demo starts with an empty inbox so Slice 1 black-box copy matches V1.
List<NotificationNotice> defaultDemoNotices(String tenantId) => const [];

/// Manages [NotificationNotice] items for the active session.
class NotificationsNotifier extends StateNotifier<List<NotificationNotice>> {
  /// Creates a notifier seeded with [initial] notices.
  NotificationsNotifier(super.initial);

  /// Marks the notice with [id] as read.
  void markRead(String id) {
    state = [
      for (final notice in state)
        if (notice.id == id) notice.copyWith(isRead: true) else notice,
    ];
  }

  /// Marks all notices for [tenantId] as read.
  void markAllRead(String tenantId) {
    state = [
      for (final notice in state)
        if (notice.tenantId == tenantId)
          notice.copyWith(isRead: true)
        else
          notice,
    ];
  }
}

/// Provides the list of [NotificationNotice] items for the active tenant.
final notificationsProvider =
    StateNotifierProvider<NotificationsNotifier, List<NotificationNotice>>((
      ref,
    ) {
      final tenantId = ref.watch(bundledTenantPackProvider).slug;
      return NotificationsNotifier(defaultDemoNotices(tenantId));
    });

/// Provides the member's [NotificationPreferences].
final notificationPreferencesProvider = StateProvider<NotificationPreferences>(
  (ref) => const NotificationPreferences(),
);

/// Holds the most recently opened [DeepLinkTarget] from a notification tap.
final selectedDeepLinkTargetProvider = StateProvider<DeepLinkTarget?>(
  (ref) => null,
);
