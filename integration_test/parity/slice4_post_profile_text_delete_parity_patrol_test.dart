// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';
import 'package:refuge_powersync_demo/main.dart' as app;

/// V2 Patrol bootstrap: launch real [app.main] with no provider overrides.
Future<void> pumpParityHome(PatrolIntegrationTester $) async {
  app.main();
  await $.pumpAndSettle();
}

/// Slice 4 black-box parity: publish/cleanup, profile edit, large text,
/// delete-account cancel. Selectors match V1 Slice 4.
///
/// Expected RED until V2 implements the V1 Slice 4 contract.
const _parityReflection = 'Parity slice four quiet thought';

void main() {
  patrolTest('parity: publish a reflection and delete own post cleanup', (
    $,
  ) async {
    await pumpParityHome($);

    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
    expect(find.bySemanticsIdentifier('reflection_composer'), findsOneWidget);

    await _deleteParityReflectionIfPresent($);

    await $(find.bySemanticsIdentifier('reflection_composer')).tap();
    await $.pumpAndSettle();
    await $.tester.enterText(
      find.bySemanticsIdentifier('reflection_composer_input'),
      _parityReflection,
    );
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('publish_reflection_button')).tap();
    await $.pumpAndSettle();

    expect($(_parityReflection), findsWidgets);
    expect(_parityDeleteButton(), findsOneWidget);

    await $(_parityDeleteButton()).tap();
    await $.pumpAndSettle();
    expect(
      find.bySemanticsIdentifier('delete_own_reflection_dialog'),
      findsOneWidget,
    );
    await $(
      find.bySemanticsIdentifier('delete_own_reflection_cancel_button'),
    ).tap();
    await $.pumpAndSettle();
    expect($(_parityReflection), findsWidgets);

    await $(_parityDeleteButton()).tap();
    await $.pumpAndSettle();
    await $(
      find.bySemanticsIdentifier('delete_own_reflection_confirm_button'),
    ).tap();
    await $.pumpAndSettle();
    expect($(_parityReflection), findsNothing);
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
  });

  patrolTest('parity: profile edit fields and avatar picker cancel', ($) async {
    await pumpParityHome($);

    await $(find.bySemanticsIdentifier('profile_avatar_button')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('member_profile_dialog'), findsOneWidget);
    expect(
      find.bySemanticsIdentifier('profile_display_name_field'),
      findsOneWidget,
    );
    expect(find.bySemanticsIdentifier('profile_bio_field'), findsOneWidget);
    expect(find.bySemanticsIdentifier('profile_save_button'), findsOneWidget);
    expect(find.bySemanticsIdentifier('profile_cancel_button'), findsOneWidget);
    expect(find.bySemanticsIdentifier('edit_avatar_button'), findsOneWidget);

    await $(find.bySemanticsIdentifier('edit_avatar_button')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('avatar_picker_sheet'), findsOneWidget);
    expect(find.bySemanticsIdentifier('avatar_source_camera'), findsOneWidget);
    expect(find.bySemanticsIdentifier('avatar_source_gallery'), findsOneWidget);

    await $(find.bySemanticsIdentifier('avatar_picker_close_button')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('avatar_picker_sheet'), findsNothing);
    expect(find.bySemanticsIdentifier('member_profile_dialog'), findsOneWidget);

    await $(find.bySemanticsIdentifier('profile_cancel_button')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
  });

  patrolTest('parity: large text and sensory comfort restore defaults', (
    $,
  ) async {
    await pumpParityHome($);

    expect(
      find.bySemanticsIdentifier('about_belong_info_button'),
      findsOneWidget,
    );
    await $(find.bySemanticsIdentifier('about_belong_info_button')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('about_belong_dialog'), findsOneWidget);
    expect(
      find.bySemanticsIdentifier('about_high_contrast_switch'),
      findsOneWidget,
    );

    await $.tester.ensureVisible(
      find.bySemanticsIdentifier('sensory_font_scale_clarity'),
    );
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('sensory_font_scale_clarity')).tap();
    await $.pumpAndSettle();

    expect(
      find.bySemanticsIdentifier('large_font_open_drawer_button'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsIdentifier('large_font_share_thought_button'),
      findsOneWidget,
    );
    expect(find.bySemanticsIdentifier('bottom_nav_tab_home'), findsOneWidget);
    expect(
      find.bySemanticsIdentifier('home_high_contrast_toggle_button'),
      findsOneWidget,
    );

    await $(
      find.bySemanticsIdentifier('home_high_contrast_toggle_button'),
    ).tap();
    await $.pumpAndSettle();
    await $(
      find.bySemanticsIdentifier('home_high_contrast_toggle_button'),
    ).tap();
    await $.pumpAndSettle();
    expect(
      find.bySemanticsIdentifier('large_font_share_thought_button'),
      findsOneWidget,
    );

    await $(find.bySemanticsIdentifier('large_font_open_drawer_button')).tap();
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('banner_learn_more_button')).tap();
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('about_sensory_theme_sage')).tap();
    await $.pumpAndSettle();

    if (find
        .bySemanticsIdentifier('large_font_open_drawer_button')
        .evaluate()
        .isNotEmpty) {
      await $(
        find.bySemanticsIdentifier('large_font_open_drawer_button'),
      ).tap();
      await $.pumpAndSettle();
      await $(find.bySemanticsIdentifier('banner_learn_more_button')).tap();
      await $.pumpAndSettle();
    } else {
      await $(find.bySemanticsIdentifier('about_belong_info_button')).tap();
      await $.pumpAndSettle();
    }
    await $.tester.ensureVisible(
      find.bySemanticsIdentifier('sensory_font_scale_standard'),
    );
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('sensory_font_scale_standard')).tap();
    await $.pumpAndSettle();

    expect(
      find.bySemanticsIdentifier('about_belong_info_button'),
      findsOneWidget,
    );
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
  });

  patrolTest('parity: delete account confirmation cancel and return', (
    $,
  ) async {
    await pumpParityHome($);

    await $(find.bySemanticsIdentifier('profile_avatar_button')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('member_profile_dialog'), findsOneWidget);

    await $.tester.scrollUntilVisible(
      find.bySemanticsIdentifier('delete_my_account_button'),
      240,
      scrollable: find.byType(Scrollable).last,
    );
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('delete_my_account_button')).tap();
    await $.pumpAndSettle();

    expect(
      find.bySemanticsIdentifier('delete_my_account_dialog'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsIdentifier('delete_my_account_confirm_field'),
      findsOneWidget,
    );
    expect($('Type DELETE to confirm'), findsWidgets);
    expect(
      find.bySemanticsIdentifier('delete_my_account_cancel_button'),
      findsOneWidget,
    );

    await $(
      find.bySemanticsIdentifier('delete_my_account_cancel_button'),
    ).tap();
    await $.pumpAndSettle();
    expect(
      find.bySemanticsIdentifier('delete_my_account_dialog'),
      findsNothing,
    );
    expect(find.bySemanticsIdentifier('member_profile_dialog'), findsOneWidget);

    await $(find.bySemanticsIdentifier('profile_cancel_button')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
  });
}

Finder _parityDeleteButton() =>
    find.bySemanticsLabel('Delete my reflection: $_parityReflection');

Future<void> _deleteParityReflectionIfPresent(PatrolIntegrationTester $) async {
  if ($(_parityReflection).evaluate().isEmpty) return;
  if (_parityDeleteButton().evaluate().isEmpty) {
    return;
  }
  await $(_parityDeleteButton()).tap();
  await $.pumpAndSettle();
  await $(
    find.bySemanticsIdentifier('delete_own_reflection_confirm_button'),
  ).tap();
  await $.pumpAndSettle();
}
