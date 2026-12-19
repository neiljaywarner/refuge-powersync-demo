// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/features/navigation/belong_bottom_nav.dart';
import 'package:refuge_powersync_demo/src/features/notifications/notifications_provider.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';

void main() {
  final clock = DateTime.utc(2026, 12, 6, 20, 31);

  Widget app(FeatureConfig config, {int unread = 0}) {
    return ProviderScope(
      overrides: [
        featureConfigProvider.overrideWithValue(config),
        demoClockProvider.overrideWithValue(clock),
        notificationsProvider.overrideWith(
          (ref) => NotificationsNotifier(const []),
        ),
        unreadNotificationCountProvider.overrideWith((ref) => unread),
      ],
      child: const RefugePowerSyncDemoApp(),
    );
  }

  testWidgets('notifications tab is empty and has no badge at zero', (
    tester,
  ) async {
    await tester.pumpWidget(app(FeatureConfig.communityOnly));

    expect(
      find.byKey(const Key('bottom_nav_notifications_badge')),
      findsNothing,
    );

    await tester.tap(find.byKey(const Key('bottom_nav_tab_notifications')));
    await tester.pump();

    expect(find.text('No notifications yet'), findsOneWidget);
    expect(
      find.byKey(const Key('bottom_nav_notifications_badge')),
      findsNothing,
    );
  });

  testWidgets('a non-zero unread count shows a badge and a count line', (
    tester,
  ) async {
    await tester.pumpWidget(app(FeatureConfig.communityOnly, unread: 2));

    expect(
      find.byKey(const Key('bottom_nav_notifications_badge')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('bottom_nav_tab_notifications')));
    await tester.pump();

    expect(find.text('Notifications (2 unread)'), findsOneWidget);
  });
}
