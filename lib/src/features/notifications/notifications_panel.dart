// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_ui/refuge_ui.dart';

import '../../tenant/tenant_pack.dart';
import '../navigation/belong_bottom_nav.dart';
import 'notifications_model.dart';
import 'notifications_provider.dart';

/// Notifications tab panel displaying tenant-scoped [NotificationNotice]s,
/// unread state, deep-link navigation, and a preferences sheet trigger.
class NotificationsPanel extends ConsumerWidget {
  /// Creates the notifications panel.
  const NotificationsPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tenant = ref.watch(bundledTenantPackProvider);
    final config = ref.watch(featureConfigProvider);
    final notices = ref
        .watch(notificationsProvider)
        .where((n) => n.tenantId == tenant.slug)
        .toList();
    final unread = ref.watch(unreadNotificationCountProvider);

    return Semantics(
      identifier: 'notifications_panel',
      container: true,
      explicitChildNodes: true,
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  unread > 0
                      ? 'Notifications ($unread unread)'
                      : 'Notifications',
                  style: theme.textTheme.titleLarge,
                ),
              ),
              if (unread > 0)
                Semantics(
                  identifier: 'mark_all_read_button',
                  button: true,
                  hint: 'Marks every notice as read',
                  child: TextButton(
                    key: const Key('mark_all_read_button'),
                    onPressed: () => ref
                        .read(notificationsProvider.notifier)
                        .markAllRead(tenant.slug),
                    child: const Text('Mark all read'),
                  ),
                ),
              Semantics(
                identifier: 'notification-preferences-button',
                button: true,
                label: 'Notification preferences',
                hint: 'Opens calm notification preferences',
                child: IconButton(
                  key: const Key('notifications_preferences_button'),
                  tooltip: 'Notification preferences',
                  icon: const Icon(Icons.tune_rounded),
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    builder: (_) => const NotificationPreferencesSheet(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (notices.isEmpty)
            Semantics(
              identifier: 'notifications_empty_state',
              child: const EmptyStateCard(
                icon: Icons.notifications_none_rounded,
                title: 'No notifications yet',
                message: 'You are all caught up.',
              ),
            )
          else
            for (final notice in notices)
              _NoticeTile(
                notice: notice,
                onTap: () => _handleNoticeTap(
                  context,
                  ref,
                  notice,
                  messagesEnabled: config.messagesEnabled,
                ),
              ),
        ],
      ),
    );
  }

  void _handleNoticeTap(
    BuildContext context,
    WidgetRef ref,
    NotificationNotice notice, {
    required bool messagesEnabled,
  }) {
    ref.read(notificationsProvider.notifier).markRead(notice.id);
    final target = parseDeepLinkTarget(notice.targetRoute);
    ref.read(selectedDeepLinkTargetProvider.notifier).state = target;
    final nextTab = switch (target) {
      ThreadDeepLink() => BelongTab.home,
      DirectMessageDeepLink() =>
        messagesEnabled ? BelongTab.messages : BelongTab.home,
      HomeDeepLink() => BelongTab.home,
    };
    ref.read(belongTabProvider.notifier).state = nextTab;
  }
}

class _NoticeTile extends StatelessWidget {
  const _NoticeTile({required this.notice, required this.onTap});

  final NotificationNotice notice;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      identifier: 'notice_${notice.id}',
      button: true,
      hint: notice.isRead
          ? 'Opens this notice'
          : 'Opens this unread notice and marks it read',
      child: Card(
        margin: const .only(bottom: 8),
        child: ListTile(
          key: Key('notice_${notice.id}'),
          leading: Icon(
            notice.isRead
                ? Icons.notifications_none_rounded
                : Icons.notifications_active_rounded,
            color: notice.isRead
                ? theme.colorScheme.onSurfaceVariant
                : theme.colorScheme.primary,
          ),
          title: Text(
            notice.title,
            style: notice.isRead
                ? theme.textTheme.titleSmall
                : theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
          ),
          subtitle: Text(notice.body, style: theme.textTheme.bodyMedium),
          trailing: notice.isRead
              ? null
              : Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary,
                    shape: BoxShape.circle,
                  ),
                ),
          onTap: onTap,
        ),
      ),
    );
  }
}

/// Bottom sheet for calm [NotificationPreferences] controls.
class NotificationPreferencesSheet extends ConsumerWidget {
  /// Creates the notification preferences sheet.
  const NotificationPreferencesSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final prefs = ref.watch(notificationPreferencesProvider);

    return Semantics(
      identifier: 'notifications_preferences_sheet',
      namesRoute: true,
      explicitChildNodes: true,
      child: SafeArea(
        child: Padding(
          padding: const .all(16),
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              Text(
                'Calm Notification Ethics',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Semantics(
                identifier: 'toggle-notifications-switch',
                toggled: prefs.dmAlertsEnabled,
                hint: 'Turns quiet direct-message alerts on or off',
                child: SwitchListTile(
                  key: const ValueKey('toggle-notifications-switch'),
                  title: const Text('Direct message alerts'),
                  subtitle: const Text(
                    'Quietly notify when a member messages you',
                  ),
                  value: prefs.dmAlertsEnabled,
                  onChanged: (enabled) {
                    ref
                        .read(notificationPreferencesProvider.notifier)
                        .state = NotificationPreferences(
                      dmAlertsEnabled: enabled,
                      quietHoursStartHour: prefs.quietHoursStartHour,
                      quietHoursEndHour: prefs.quietHoursEndHour,
                    );
                  },
                ),
              ),
              ListTile(
                leading: const Icon(Icons.bedtime_outlined),
                title: const Text('Quiet hours'),
                subtitle: Text(
                  '${prefs.quietHoursStartHour}:00 – ${prefs.quietHoursEndHour}:00',
                ),
              ),
              const SizedBox(height: 8),
              Semantics(
                identifier: 'save-notification-preferences-button',
                button: true,
                label: 'Save & Return',
                hint: 'Saves notification preferences and closes the sheet',
                child: FilledButton(
                  key: const ValueKey('save-notification-preferences-button'),
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Save & Return'),
                ),
              ),
              Semantics(
                identifier: 'preferences_done_button',
                button: true,
                hint: 'Closes notification preferences',
                child: TextButton(
                  key: const Key('preferences_done_button'),
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Done'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
