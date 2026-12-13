import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';
import 'package:refuge_powersync_demo/main.dart' as app;
import 'package:refuge_testing/refuge_testing.dart';

/// Black-box Patrol parity: bottom navigation only via published semantics ids
/// (widget keys) and user-visible labels. Launches [app.main] with no provider
/// overrides.
void main() {
  patrolTest('visits Home, Notifications, Messages, and Search tabs', (
    $,
  ) async {
    app.main();
    await $.pumpAndSettle();

    expect($(#belong_bottom_nav), findsOneWidget);

    await $(#bottom_nav_tab_home).tap();
    await $.pumpAndSettle();
    expect($(TenantPack.belong.feedTitle), findsOneWidget);

    await $(#bottom_nav_tab_notifications).tap();
    await $.pumpAndSettle();
    expect($('No notifications yet'), findsOneWidget);

    await $(#bottom_nav_tab_messages).tap();
    await $.pumpAndSettle();
    expect($('No messages yet'), findsOneWidget);

    await $(#bottom_nav_tab_search).tap();
    await $.pumpAndSettle();
    expect($('Search'), findsOneWidget);
    expect($('Community search lands in a later slice.'), findsOneWidget);
  });
}
