// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

import 'package:refuge_powersync_demo/main.dart' as app;

/// V2 executable parity spec: expected RED until V2 implements Slice 3 parity.
Future<void> pumpParityHome(PatrolIntegrationTester $) async {
  app.main();
  await $.pumpAndSettle();
}

/// Black-box Slice 3 parity: About Belong, Discussion & Replies, care reactions
/// (who reacted), and Saved for Later. Selectors are user-visible copy,
/// tooltips, and published semantics ids only.
///
/// Verified on emulator-5558 (Android) 2026-12-18.
void main() {
  patrolTest('parity: About Belong dialog open, read, close', ($) async {
    await pumpParityHome($);
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);

    await $(find.bySemanticsIdentifier('about_belong_info_button')).tap();
    await $.pumpAndSettle();
    expect(
      find.textContaining('About Belong on the Spectrum:'),
      findsOneWidget,
    );
    expect(find.textContaining('Sensory Theme Palettes:'), findsOneWidget);

    await $(find.text('Close')).scrollTo();
    await $(find.text('Close')).tap();
    await $.pumpAndSettle();
    expect(find.textContaining('About Belong on the Spectrum:'), findsNothing);
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
  });

  patrolTest('parity: open Discussion and Replies sheet and close it', (
    $,
  ) async {
    await pumpParityHome($);

    final discussionButton = find.textContaining(
      RegExp(r'^(\d+ Repl(y|ies)|Reply)$'),
    );
    await $(discussionButton).scrollTo();
    await $(discussionButton.first).tap();
    await $.pumpAndSettle();

    expect($('Discussion & Replies'), findsOneWidget);
    expect(find.byTooltip('Close discussion'), findsOneWidget);
    expect(
      find.textContaining('Share an unhurried, gentle thought'),
      findsOneWidget,
    );

    await $(find.byTooltip('Close discussion')).tap();
    await $.pumpAndSettle();
    expect($('Discussion & Replies'), findsNothing);
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
  });

  patrolTest('parity: care reactions long-press Praying shows who reacted', (
    $,
  ) async {
    await pumpParityHome($);

    final praying = find.textContaining(RegExp(r'^\d+ Praying$'));
    await $(praying).scrollTo();
    expect(find.textContaining(RegExp(r'^\d+ Support$')), findsWidgets);

    // Long-press is read-only; a plain tap would add or remove a reaction.
    await $.tester.longPress(praying.first);
    await $.pumpAndSettle();
    expect($('Care Affirmations'), findsOneWidget);

    await $(find.byTooltip('Close')).tap();
    await $.pumpAndSettle();
    expect($('Care Affirmations'), findsNothing);
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
  });

  patrolTest('parity: Saved for Later bookmark, view, and remove', ($) async {
    await pumpParityHome($);

    final save = find.byTooltip('Save for Later (Private)');
    final remove = find.byTooltip('Remove from Saved');

    // Prefer an unsaved reflection. If every visible card is already saved,
    // unsave one first so the save path still runs, then restore it at the end.
    final Finder targetAction;
    final bool initiallySaved;
    if (save.evaluate().isNotEmpty) {
      await $(save).scrollTo();
      targetAction = save.first;
      initiallySaved = false;
    } else {
      expect(remove, findsWidgets);
      await $(remove).scrollTo();
      targetAction = remove.first;
      initiallySaved = true;
    }

    final targetCard = find.ancestor(
      of: targetAction,
      matching: find.byType(Card),
    );
    final bodyFinder = find.descendant(
      of: targetCard,
      matching: find.byType(Text),
    );
    expect(bodyFinder, findsWidgets);
    final bodyWidget = $.tester.widget<Text>(bodyFinder.first);
    final reflectionBody =
        bodyWidget.data ?? bodyWidget.textSpan?.toPlainText() ?? '';
    expect(reflectionBody, isNotEmpty);

    Finder cardForBody() => find.ancestor(
      of: find.text(reflectionBody),
      matching: find.byType(Card),
    );

    Finder actionOnCard(String tooltip) =>
        find.descendant(of: cardForBody(), matching: find.byTooltip(tooltip));

    if (initiallySaved) {
      await $(actionOnCard('Remove from Saved')).tap();
      await $.pumpAndSettle();
    }

    await $(actionOnCard('Save for Later (Private)')).scrollTo();
    await $(actionOnCard('Save for Later (Private)')).tap();
    await $.pumpAndSettle();
    expect(
      find.textContaining('Saved to your private Saved for Later space.'),
      findsOneWidget,
    );

    await $(find.text('View Saved')).tap();
    await $.pumpAndSettle();
    expect(find.text(reflectionBody), findsWidgets);
    expect(find.textContaining('Saved from'), findsWidgets);
    expect(find.textContaining('No saved reflections yet'), findsNothing);

    // Removing inside Saved for Later unmounts the ReflectionCard immediately
    // before its SnackBar can fire (context.mounted == false), so assert this
    // reflection's body leaves the saved list.
    await $(actionOnCard('Remove from Saved')).scrollTo();
    await $(actionOnCard('Remove from Saved')).tap();
    await $.pumpAndSettle();
    expect(
      find.text(reflectionBody),
      findsNothing,
      reason: 'Expected the targeted reflection to leave Saved for Later',
    );

    await $(find.bySemanticsIdentifier('bottom_nav_tab_home')).tap();
    await $(find.bySemanticsIdentifier('feed_tab')).tap();
    await $.pumpAndSettle();
    await $(find.text(reflectionBody)).scrollTo();
    expect(actionOnCard('Save for Later (Private)'), findsOneWidget);

    if (initiallySaved) {
      await $(actionOnCard('Save for Later (Private)')).tap();
      await $.pumpAndSettle();
      expect(actionOnCard('Remove from Saved'), findsOneWidget);
    }
  });
}
