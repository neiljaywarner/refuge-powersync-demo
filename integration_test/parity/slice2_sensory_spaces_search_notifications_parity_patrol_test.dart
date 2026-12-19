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

/// Black-box Slice 2 parity: sensory theme, Feed/Spaces, reflection composer,
/// community search, and Calm Notification Preferences. Selectors match V1.
///
/// Expected RED until V2 implements the V1 Slice 2 contract.
void main() {
  patrolTest(
    'parity: sensory theme, Feed ↔ Spaces, reflection composer expand and collapse',
    ($) async {
      await pumpParityHome($);

      expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
      expect($('Vote & Feedback'), findsOneWidget);

      // Real app.main() hydrates the persisted sensory mode, so pin sage first.
      await $(find.bySemanticsIdentifier('sensory_theme_toggle_button')).tap();
      await $.pumpAndSettle();
      await $(find.bySemanticsIdentifier('sensory_theme_sage')).tap();
      await $.pumpAndSettle();
      expect(
        find.bySemanticsIdentifier('active_sensory_theme_sage'),
        findsOneWidget,
      );

      await $(find.bySemanticsIdentifier('sensory_theme_toggle_button')).tap();
      await $.pumpAndSettle();
      await $(find.bySemanticsIdentifier('sensory_theme_clean')).tap();
      await $.pumpAndSettle();
      expect(
        find.bySemanticsIdentifier('active_sensory_theme_clean'),
        findsOneWidget,
      );

      await $(find.bySemanticsIdentifier('sensory_theme_toggle_button')).tap();
      await $.pumpAndSettle();
      await $(find.bySemanticsIdentifier('sensory_theme_sage')).tap();
      await $.pumpAndSettle();
      expect(
        find.bySemanticsIdentifier('active_sensory_theme_sage'),
        findsOneWidget,
      );

      await $(find.bySemanticsIdentifier('spaces_tab')).tap();
      await $.pumpAndSettle();
      expect($(const Key('belong_spaces_directory_list')), findsOneWidget);
      expect($('General Chat'), findsWidgets);
      expect(
        find.bySemanticsIdentifier('active_sensory_theme_sage'),
        findsOneWidget,
      );

      await $(find.bySemanticsIdentifier('feed_tab')).tap();
      await $.pumpAndSettle();
      expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
      expect($('Vote & Feedback'), findsOneWidget);
      expect(
        find.bySemanticsIdentifier('active_sensory_theme_sage'),
        findsOneWidget,
      );

      await $(find.bySemanticsIdentifier('reflection_composer')).tap();
      await $.pumpAndSettle();
      expect($(const Key('composer_collapse_button')), findsOneWidget);

      await $(const Key('composer_collapse_button')).tap();
      await $.pumpAndSettle();
      expect($(const Key('composer_expand_button')), findsOneWidget);
      expect(find.bySemanticsIdentifier('reflection_composer'), findsOneWidget);
    },
  );

  patrolTest('parity: search query and notification preferences sheet', (
    $,
  ) async {
    await pumpParityHome($);

    await $(find.bySemanticsIdentifier('bottom_nav_tab_search')).tap();
    await $.pumpAndSettle();
    expect($(const Key('community_search_text_field')), findsOneWidget);

    final searchField = find.byKey(const Key('community_search_text_field'));
    await $.tester.enterText(searchField, 'prayer');
    await $.pumpAndSettle();

    final hasEmptyState = find
        .text('No matching community posts found.')
        .evaluate()
        .isNotEmpty;
    final hasResultsOutsideField = _hasTextOutsideSearchField(
      $.tester,
      searchField,
      'prayer',
    );
    expect(hasEmptyState || hasResultsOutsideField, isTrue);

    await $.tester.enterText(searchField, '');
    await $.pumpAndSettle();
    expect($(const Key('community_search_text_field')), findsOneWidget);

    await $(find.bySemanticsIdentifier('bottom_nav_tab_notifications')).tap();
    await $.pumpAndSettle();
    expect(
      find.bySemanticsIdentifier('notification-preferences-button'),
      findsOneWidget,
    );

    await $(
      find.bySemanticsIdentifier('notification-preferences-button'),
    ).tap();
    await $.pumpAndSettle();
    expect($('Calm Notification Ethics'), findsOneWidget);
    expect(
      $(const ValueKey('save-notification-preferences-button')),
      findsOneWidget,
    );
    expect($(const ValueKey('toggle-notifications-switch')), findsOneWidget);

    await $.tester.tapAt(
      const Offset(20, 60),
    ); // dismiss modal sheet via barrier
    await $.pumpAndSettle();
    expect($('Calm Notification Ethics'), findsNothing);
    expect(
      find.bySemanticsIdentifier('notification-preferences-button'),
      findsOneWidget,
    );
  });
}

bool _hasTextOutsideSearchField(
  WidgetTester tester,
  Finder searchField,
  String needle,
) {
  final haystack = needle.toLowerCase();
  final matches = find.textContaining(
    RegExp(RegExp.escape(needle), caseSensitive: false),
    findRichText: true,
  );
  for (final element in matches.evaluate()) {
    final insideField = find
        .ancestor(
          of: find.byElementPredicate((candidate) => candidate == element),
          matching: searchField,
        )
        .evaluate()
        .isNotEmpty;
    if (insideField) {
      continue;
    }
    final widget = element.widget;
    if (widget is Text) {
      final data = (widget.data ?? widget.textSpan?.toPlainText() ?? '')
          .toLowerCase();
      if (data.contains(haystack)) {
        return true;
      }
    } else if (widget is RichText) {
      if (widget.text.toPlainText().toLowerCase().contains(haystack)) {
        return true;
      }
    }
  }
  return false;
}
