import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';
import 'package:refuge_powersync_demo/main.dart' as app;

/// V2 Patrol bootstrap: launch real [app.main] with no provider overrides.
Future<void> pumpDevReadOnlyHome(PatrolIntegrationTester $) async {
  app.main();
  await $.pumpAndSettle();
}

/// Black-box Slice 5 parity: V2 space-filter tiles, optional Bema weekly card,
/// group-call pre-join cancel when a join entry exists, and composer controls.
/// Selectors are Semantics identifiers and user-visible copy only.
///
/// V2-not-yet-built: Actually Autistic Events / RSVP, group-call lobby, and
/// composer attach-media. Those paths run only when the matching identifiers
/// are on screen.
void main() {
  patrolTest(
    'parity: study space filter, optional weekly study card, return to feed',
    ($) async {
      await pumpDevReadOnlyHome($);
      expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);

      await $(find.bySemanticsIdentifier('space_tile_study')).scrollTo();
      await $(find.bySemanticsIdentifier('space_tile_study')).tap();
      await $.pumpAndSettle();
      expect(find.bySemanticsIdentifier('space_tile_study'), findsOneWidget);
      await $(
        find.bySemanticsIdentifier('feed_tab'),
      ).scrollTo(scrollDirection: AxisDirection.up);
      expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);

      final eventsTile = find.bySemanticsIdentifier(
        'space_tile_actually_autistic_events',
      );
      if (eventsTile.evaluate().isNotEmpty) {
        await $(eventsTile).tap();
        await $.pumpAndSettle();
        expect(
          find.bySemanticsIdentifier('actually_autistic_events_view'),
          findsOneWidget,
        );
        expect($('Coming Soon'), findsWidgets);
        expect($('Actually Autistic Weekly Online Fellowship'), findsOneWidget);
        expect(
          find.bySemanticsIdentifier('event_card_event-weekly-online'),
          findsOneWidget,
        );

        await $(
          find.bySemanticsIdentifier('event_open_event-weekly-online'),
        ).tap();
        await $.pumpAndSettle();
        expect(
          find.bySemanticsIdentifier('event_detail_event-weekly-online'),
          findsOneWidget,
        );
        expect($('Quiet room available'), findsOneWidget);

        await $(
          find.bySemanticsIdentifier('event_rsvp_event-weekly-online'),
        ).tap();
        await $.pumpAndSettle();
        expect($('Cancel RSVP'), findsWidgets);
        await $(
          find.bySemanticsIdentifier('event_rsvp_event-weekly-online'),
        ).tap();
        await $.pumpAndSettle();
        expect($('RSVP'), findsWidgets);

        await $(find.bySemanticsIdentifier('event_detail_back_button')).tap();
        await $.pumpAndSettle();
        await $(
          find.bySemanticsIdentifier('events_back_to_spaces_button'),
        ).tap();
        await $.pumpAndSettle();
      }

      final weeklyCard = find.bySemanticsIdentifier('bema_this_week_card');
      if (weeklyCard.evaluate().isNotEmpty) {
        await $(weeklyCard).scrollTo(scrollDirection: AxisDirection.up);
        expect(
          find.bySemanticsIdentifier('bema_weekly_post_body'),
          findsOneWidget,
        );
        expect($('Weekly Study Gathering'), findsWidgets);
      }

      await $(
        find.bySemanticsIdentifier('feed_tab'),
      ).scrollTo(scrollDirection: AxisDirection.up);
      await $(find.bySemanticsIdentifier('feed_tab')).tap();
      await $.pumpAndSettle();
      expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
    },
  );

  patrolTest(
    'parity: group call pre-join cancel without starting a live call',
    ($) async {
      await pumpDevReadOnlyHome($);
      expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);

      final exercised = await _cancelVisibleJoinEntry($);
      if (!exercised) {
        markTestSkipped(
          'Join call is hidden on this guest Patrol harness. V2 has no '
          'preview join, group-call lobby, or Bema weekly join control.',
        );
        return;
      }

      expect(
        find.bySemanticsIdentifier('group_call_leave_button'),
        findsNothing,
      );
      await $(find.bySemanticsIdentifier('feed_tab')).tap();
      await $.pumpAndSettle();
      expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
    },
  );

  patrolTest('parity: composer input, publish control, and optional attach', (
    $,
  ) async {
    await pumpDevReadOnlyHome($);
    await $(find.bySemanticsIdentifier('reflection_composer_input')).scrollTo();
    expect(
      find.bySemanticsIdentifier('reflection_composer_input'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsIdentifier('publish_reflection_button'),
      findsOneWidget,
    );

    final addMeme = find.bySemanticsIdentifier('composer_add_meme_button');
    if (addMeme.evaluate().isEmpty) {
      await $.tester.enterText(
        find.bySemanticsIdentifier('reflection_composer_input'),
        'Parity slice five composer draft',
      );
      await $.pumpAndSettle();
      expect($('Parity slice five composer draft'), findsWidgets);
      await $(
        find.bySemanticsIdentifier('feed_tab'),
      ).scrollTo(scrollDirection: AxisDirection.up);
      expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
      return;
    }

    await $(addMeme).tap();
    await $.pumpAndSettle();
    expect($('Attach media'), findsOneWidget);

    await $(find.bySemanticsIdentifier('attach_media_more')).tap();
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('attach_media_photo')).tap();
    await $.pumpAndSettle();
    expect(
      find.bySemanticsIdentifier('meme_upload_gallery_button'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsIdentifier('meme_upload_camera_button'),
      findsOneWidget,
    );

    await $(find.bySemanticsIdentifier('attach_media_link')).tap();
    await $.pumpAndSettle();
    await $.tester.enterText(
      find.bySemanticsIdentifier('meme_url_input'),
      'javascript:alert(1)',
    );
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('attach_custom_meme_button')).tap();
    await $.pumpAndSettle();
    expect(
      find.bySemanticsIdentifier('attach_media_unsupported_url'),
      findsOneWidget,
    );

    await $(find.bySemanticsIdentifier('meme_gallery_close_button')).tap();
    await $.pumpAndSettle();
    expect($('Attach media'), findsNothing);
    expect(find.textContaining('Attached:'), findsNothing);
    await $(
      find.bySemanticsIdentifier('feed_tab'),
    ).scrollTo(scrollDirection: AxisDirection.up);
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
  });
}

Future<bool> _cancelVisibleJoinEntry(PatrolIntegrationTester $) async {
  final previewJoin = find.bySemanticsIdentifier('preview_join_call_button');
  final bannerJoin = find.bySemanticsIdentifier('group_call_join_button');
  final bemaJoin = find.bySemanticsIdentifier('bema_weekly_join_call');

  if (previewJoin.evaluate().isNotEmpty) {
    await $(previewJoin).tap();
    await $.pumpAndSettle();
    expect(
      find.bySemanticsIdentifier('preview_join_call_sheet'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsIdentifier('preview_join_call_muted_status'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsIdentifier('preview_join_call_camera_status'),
      findsOneWidget,
    );
    await $(
      find.bySemanticsIdentifier('preview_join_call_cancel_button'),
    ).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('preview_join_call_sheet'), findsNothing);
    return true;
  }
  if (bannerJoin.evaluate().isNotEmpty) {
    await $(bannerJoin).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('group_call_lobby'), findsOneWidget);
    expect(find.textContaining('microphone and camera off'), findsWidgets);
    await $(find.bySemanticsIdentifier('group_call_lobby_back_button')).tap();
    await $.pumpAndSettle();
    return true;
  }
  if (bemaJoin.evaluate().isNotEmpty) {
    await $(bemaJoin).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('group_call_lobby'), findsOneWidget);
    await $(find.bySemanticsIdentifier('group_call_lobby_back_button')).tap();
    await $.pumpAndSettle();
    return true;
  }
  return false;
}
