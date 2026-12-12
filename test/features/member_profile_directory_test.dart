// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/features/member/member_profiles.dart';

import './step/i_dont_see_text.dart';
import './step/i_see_text.dart';
import './step/member_profile_steps.dart';
import './step/the_community_only_demo_is_running.dart';

void main() {
  test('initials use one or two letters', () {
    expect(memberInitials('Maya'), 'M');
    expect(memberInitials('Alex River'), 'AR');
    expect(memberInitials('  '), '');
  });

  test('directory hides opted-out members from other viewers', () {
    final state = MemberProfilesState.seed().copyWith(
      byId: {
        ...MemberProfilesState.seed().byId,
        'jordan': const MemberProfileRow(
          id: 'jordan',
          displayName: 'Jordan',
          listedInDirectory: false,
        ),
      },
    );
    expect(state.directoryFor('alex').map((r) => r.id), ['alex', 'maya']);
  });
  group('''Member profile and directory (Phase 1)''', () {
    testWidgets('''Saving a new display name updates the directory''', (
      tester,
    ) async {
      await theCommunityOnlyDemoIsRunning(tester);
      await theSearchTabIsSelected(tester);
      await mayaOpensHerProfileSheet(tester);
      await mayaSetsDisplayNameTo(tester, 'Maya Field');
      await mayaSavesHerProfile(tester);
      await iSeeText(tester, 'Maya Field');
    });
    testWidgets('''A member who opts out is hidden from other browsers''', (
      tester,
    ) async {
      await theCommunityOnlyDemoIsRunning(tester);
      await jordanOptsOutOfTheMemberDirectory(tester);
      await alexOpensTheSearchTab(tester);
      expect(
        find.byKey(const Key('member_directory_row_jordan')),
        findsNothing,
      );
    });
    testWidgets('''Another member's row opens their profile dialog''', (
      tester,
    ) async {
      await theCommunityOnlyDemoIsRunning(tester);
      await theSearchTabIsSelected(tester);
      await alexOpensTheSearchTab(tester);
      await alexTapsMayaInTheMemberDirectory(tester);
      await iSeeText(tester, 'Listed in the member directory.');
    });
  });

  testWidgets('profile save shows a spinner and records member_profiles sync', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
        ],
        child: const RefugePowerSyncDemoApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MemberProfileButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Field Maya');
    await tester.tap(find.text('Save profile'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text('PUT member_profiles'), findsOneWidget);
  });

  testWidgets('avatar publishes the profile_avatar_button semantics id', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
        ],
        child: const RefugePowerSyncDemoApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MemberProfileButton));
    await tester.pumpAndSettle();
    final avatar = find.descendant(
      of: find.byType(MemberProfileSheet),
      matching: find.byType(MemberInitialsAvatar),
    );
    expect(
      tester.getSemantics(avatar),
      matchesSemantics(
        identifier: MemberSemantics.profileAvatarButton,
        isButton: true,
      ),
    );
  });
}
