// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/features/member/member_profiles.dart';

Future<void> _pumpCommunity(WidgetTester tester) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
      ],
      child: const RefugePowerSyncDemoApp(),
    ),
  );
  await tester.pumpAndSettle();
}

/// Usage: the Search tab is selected
Future<void> theSearchTabIsSelected(WidgetTester tester) async {
  await _pumpCommunity(tester);
  await tester.tap(find.byKey(const Key('bottom_nav_label_search')));
  await tester.pumpAndSettle();
}

/// Usage: Maya opens her profile sheet
Future<void> mayaOpensHerProfileSheet(WidgetTester tester) async {
  await tester.tap(find.byType(MemberProfileButton));
  await tester.pumpAndSettle();
}

/// Usage: Maya sets display name to "..."
Future<void> mayaSetsDisplayNameTo(WidgetTester tester, String name) async {
  await tester.enterText(find.byType(TextField).first, name);
}

/// Usage: Maya saves her profile
Future<void> mayaSavesHerProfile(WidgetTester tester) async {
  await tester.tap(find.text('Save profile'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
}

Future<void> _selectPersona(WidgetTester tester, String label) async {
  await tester.tap(
    find.ancestor(of: find.text(label), matching: find.byType(TextButton)),
  );
}

/// Usage: Jordan opts out of the member directory
Future<void> jordanOptsOutOfTheMemberDirectory(WidgetTester tester) async {
  await _selectPersona(tester, 'Jordan');
  await tester.pumpAndSettle();
  await tester.tap(find.byType(MemberProfileButton));
  await tester.pumpAndSettle();
  await tester.tap(find.byType(SwitchListTile));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Save profile'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

/// Usage: Alex opens the Search tab
Future<void> alexOpensTheSearchTab(WidgetTester tester) async {
  await _selectPersona(tester, 'Alex');
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('bottom_nav_label_search')));
  await tester.pumpAndSettle();
}

/// Usage: Alex taps Maya in the member directory
Future<void> alexTapsMayaInTheMemberDirectory(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('member_directory_row_maya')));
  await tester.pumpAndSettle();
}
