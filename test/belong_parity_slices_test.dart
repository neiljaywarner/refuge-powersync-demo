// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/src/feedback/about_tenant_dialog.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/features/navigation/belong_bottom_nav.dart';
import 'package:refuge_powersync_demo/src/tenant/tenant_pack.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';
import 'package:refuge_powersync_demo/src/ui/refuge_theme.dart';
import 'package:refuge_ui/refuge_ui.dart';

import 'features/step/tenant_pack_harness.dart';

void main() {
  Future<void> pumpBelongParityHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpTenantPackDemo(tester, 'belong');
  }

  testWidgets('Slice 1 notifications tab starts empty for black-box parity', (
    tester,
  ) async {
    await pumpBelongParityHome(tester);
    await tester.tap(find.byKey(const Key('bottom_nav_tab_notifications')));
    await tester.pumpAndSettle();
    expect(find.text('No notifications yet'), findsOneWidget);
    expect(find.text('Notifications (2 unread)'), findsNothing);
  });

  testWidgets('Slice 1 messages tab starts empty for black-box parity', (
    tester,
  ) async {
    await pumpBelongParityHome(tester);
    await tester.tap(find.byKey(const Key('bottom_nav_tab_messages')));
    await tester.pumpAndSettle();
    expect(find.text('No messages yet'), findsOneWidget);
  });

  testWidgets('Slice 2 sensory toggle opens a sage and clean theme picker', (
    tester,
  ) async {
    await pumpBelongParityHome(tester);
    expect(
      find.bySemanticsIdentifier('sensory_theme_toggle_button'),
      findsWidgets,
    );
    await tester.tap(
      find.bySemanticsIdentifier('sensory_theme_toggle_button').first,
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('sensory_theme_sage'), findsOneWidget);
    expect(find.bySemanticsIdentifier('sensory_theme_clean'), findsOneWidget);
    await tester.tap(find.bySemanticsIdentifier('sensory_theme_sage'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsIdentifier('active_sensory_theme_sage'),
      findsOneWidget,
    );
  });

  testWidgets('Slice 2 search tab exposes community post search', (
    tester,
  ) async {
    await pumpBelongParityHome(tester);
    await tester.tap(find.byKey(const Key('bottom_nav_tab_search')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('community_search_text_field')),
      findsOneWidget,
    );
    expect(find.text('Search posts'), findsWidgets);
    expect(find.text('No matching community posts found.'), findsNothing);
    await tester.enterText(
      find.byKey(const Key('community_search_text_field')),
      'prayer',
    );
    await tester.pumpAndSettle();
    expect(find.text('No matching community posts found.'), findsOneWidget);
    expect(
      find.bySemanticsIdentifier('member_directory_search'),
      findsOneWidget,
    );
  });

  testWidgets('Slice 2 notification preferences match the V1 calm sheet', (
    tester,
  ) async {
    await pumpBelongParityHome(tester);
    await tester.tap(find.byKey(const Key('bottom_nav_tab_notifications')));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsIdentifier('notification-preferences-button'),
      findsOneWidget,
    );
    await tester.tap(
      find.bySemanticsIdentifier('notification-preferences-button'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Calm Notification Ethics'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('save-notification-preferences-button')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('toggle-notifications-switch')),
      findsOneWidget,
    );
  });

  testWidgets(
    'Slice 3 About dialog uses tenant headings and sensory controls',
    (tester) async {
      await pumpBelongParityHome(tester);
      await tester.tap(find.bySemanticsIdentifier('about_belong_info_button'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsIdentifier('about_belong_dialog'), findsOneWidget);
      expect(
        find.textContaining('About Belong on the Spectrum:'),
        findsOneWidget,
      );
      expect(find.textContaining('Sensory Theme Palettes:'), findsOneWidget);
      expect(
        find.bySemanticsIdentifier('about_high_contrast_switch'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsIdentifier('sensory_font_scale_standard'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsIdentifier('sensory_font_scale_clarity'),
        findsOneWidget,
      );
      final sageFinder = find.bySemanticsIdentifier('about_sensory_theme_sage');
      await tester.ensureVisible(sageFinder);
      await tester.pumpAndSettle();
      await tester.tap(sageFinder);
      await tester.pumpAndSettle();
      expect(find.bySemanticsIdentifier('about_belong_dialog'), findsNothing);
      await tester.tap(find.bySemanticsIdentifier('about_belong_info_button'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.bySemanticsIdentifier('sensory_font_scale_clarity'),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsIdentifier('about_belong_dialog'), findsNothing);
      expect(
        find.bySemanticsIdentifier('large_font_open_drawer_button'),
        findsOneWidget,
      );
      await tester.tap(
        find.bySemanticsIdentifier('large_font_open_drawer_button'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsIdentifier('banner_learn_more_button'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsIdentifier('about_belong_dialog'), findsOneWidget);
      await tester.ensureVisible(
        find.bySemanticsIdentifier('sensory_font_scale_standard'),
      );
      await tester.tap(
        find.bySemanticsIdentifier('sensory_font_scale_standard'),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsIdentifier('about_belong_dialog'), findsNothing);
    },
  );

  testWidgets('Slice 3 feed cards expose replies, praying, and save tooltips', (
    tester,
  ) async {
    await pumpBelongParityHome(tester);
    expect(
      find.textContaining(RegExp(r'^(\d+ Repl(y|ies)|Reply)$')),
      findsWidgets,
    );
    expect(find.textContaining(RegExp(r'^\d+ Praying$')), findsWidgets);
    expect(find.textContaining(RegExp(r'^\d+ Support$')), findsWidgets);
    expect(find.byTooltip('Save for Later (Private)'), findsWidgets);

    await tester.tap(
      find.textContaining(RegExp(r'^(\d+ Repl(y|ies)|Reply)$')).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Discussion & Replies'), findsOneWidget);
    expect(find.byTooltip('Close discussion'), findsOneWidget);
    expect(
      find.textContaining('Share an unhurried, gentle thought'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Close discussion'));
    await tester.pumpAndSettle();

    final praying = find.textContaining(RegExp(r'^\d+ Praying$')).first;
    await tester.tap(praying);
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^\d+ Praying$')), findsWidgets);

    await tester.longPress(find.textContaining(RegExp(r'^\d+ Praying$')).first);
    await tester.pumpAndSettle();
    expect(find.text('Care Affirmations'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Save for Later (Private)').first);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Saved to your private Saved for Later space.'),
      findsOneWidget,
    );
    expect(find.byTooltip('Remove from Saved'), findsWidgets);
    await tester.tap(find.text('View Saved'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Saved from'), findsWidgets);
    expect(find.byTooltip('Remove from Saved'), findsWidgets);
    await tester.tap(find.byTooltip('Remove from Saved').first);
    await tester.pumpAndSettle();
    expect(find.text('No saved reflections yet'), findsOneWidget);
    await tester.tap(find.byKey(const Key('bottom_nav_tab_home')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Save for Later (Private)'), findsWidgets);
  });

  testWidgets('Slice 4 composer, profile bio, and delete account path', (
    tester,
  ) async {
    await pumpBelongParityHome(tester);
    final composer = find.bySemanticsIdentifier('reflection_composer');
    expect(composer, findsOneWidget);
    final composerSize = tester.getSize(composer);
    expect(composerSize.width, greaterThan(0));
    expect(composerSize.height, greaterThan(0));
    expect(
      find.descendant(
        of: composer,
        matching: find.bySemanticsIdentifier('reflection_composer_input'),
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsIdentifier('reflection_composer_input'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsIdentifier('publish_reflection_button'),
      findsOneWidget,
    );

    await tester.tap(find.bySemanticsIdentifier('profile_avatar_button'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('member_profile_dialog'), findsOneWidget);
    expect(
      find.bySemanticsIdentifier('profile_display_name_field'),
      findsOneWidget,
    );
    expect(find.bySemanticsIdentifier('profile_bio_field'), findsOneWidget);
    expect(find.bySemanticsIdentifier('profile_save_button'), findsOneWidget);
    expect(find.bySemanticsIdentifier('profile_cancel_button'), findsOneWidget);
    expect(find.bySemanticsIdentifier('edit_avatar_button'), findsOneWidget);
    expect(
      find.bySemanticsIdentifier('delete_my_account_button'),
      findsOneWidget,
    );

    await tester.enterText(
      find.bySemanticsIdentifier('profile_bio_field'),
      'A quiet bio',
    );
    await tester.tap(find.bySemanticsIdentifier('profile_save_button'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsIdentifier('profile_cancel_button'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsIdentifier('profile_avatar_button'));
    await tester.pumpAndSettle();
    expect(find.text('A quiet bio'), findsOneWidget);

    await tester.tap(find.bySemanticsIdentifier('delete_my_account_button'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsIdentifier('delete_my_account_dialog'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsIdentifier('delete_my_account_confirm_field'),
      findsOneWidget,
    );
    expect(find.textContaining('Type DELETE to confirm'), findsWidgets);
    expect(find.text('Cancel'), findsWidgets);
    await tester.tap(
      find.bySemanticsIdentifier('delete_my_account_confirm_button'),
    );
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsIdentifier('delete_my_account_dialog'),
      findsOneWidget,
    );
    await tester.tap(
      find.bySemanticsIdentifier('delete_my_account_cancel_button'),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('member_profile_dialog'), findsOneWidget);
  });

  testWidgets('Harbor House About dialog stays tenant-neutral', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: refugeTheme(SensoryMode.sage),
          home: const AboutTenantDialog(
            tenantName: 'Harbor House',
            buildStamp: '0.1.0',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Harbor House'), findsOneWidget);
    expect(find.textContaining('About Belong on the Spectrum:'), findsNothing);
    expect(find.textContaining('Sensory Theme Palettes:'), findsNothing);
    final pack = BundledTenantPack.minimal(FeatureConfig.communityOnly);
    expect(pack.copy['aboutHeading'], isNull);
    expect(BelongTab.home.label, 'Home');
    expect(demoSessionProvider, isNotNull);
  });
}
