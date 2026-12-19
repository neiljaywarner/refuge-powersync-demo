// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/features/navigation/belong_bottom_nav.dart';
import 'package:refuge_powersync_demo/src/features/notifications/notifications_panel.dart';
import 'package:refuge_powersync_demo/src/features/notifications/notifications_provider.dart';

void main() {
  testWidgets(
    'NotificationsPanel renders notices, marks all read, and opens preferences',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notificationsProvider.overrideWith(
              (ref) => NotificationsNotifier(seededDemoNotices('test')),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: NotificationsPanel()),
            ),
          ),
        ),
      );

      expect(find.text('Notifications (2 unread)'), findsOneWidget);
      expect(find.text('New reply on your reflection'), findsOneWidget);
      expect(find.text('Direct message from Jordan'), findsOneWidget);

      await tester.tap(
        find.byKey(const Key('notifications_preferences_button')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Calm Notification Ethics'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('toggle-notifications-switch')),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(NotificationsPanel)),
      );
      expect(
        container.read(notificationPreferencesProvider).dmAlertsEnabled,
        isFalse,
      );

      await tester.tap(find.byKey(const Key('preferences_done_button')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('mark_all_read_button')));
      await tester.pumpAndSettle();

      expect(find.text('Notifications'), findsOneWidget);
      expect(container.read(unreadNotificationCountProvider), 0);
    },
  );

  testWidgets(
    'Tapping a DM notice marks it read and navigates to Messages tab',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notificationsProvider.overrideWith(
              (ref) => NotificationsNotifier(seededDemoNotices('test')),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: NotificationsPanel()),
            ),
          ),
        ),
      );

      final container = ProviderScope.containerOf(
        tester.element(find.byType(NotificationsPanel)),
      );
      container.read(belongTabProvider.notifier).state =
          BelongTab.notifications;

      await tester.tap(find.text('Direct message from Jordan'));
      await tester.pumpAndSettle();

      expect(container.read(belongTabProvider), BelongTab.messages);
      expect(container.read(unreadNotificationCountProvider), 1);
    },
  );
}
