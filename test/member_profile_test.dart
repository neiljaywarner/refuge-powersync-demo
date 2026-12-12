// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/features/member/member_profiles.dart';

void main() {
  setUp(resetMemberProfileDeviceStore);

  Widget app(FeatureConfig config) {
    return ProviderScope(
      overrides: [featureConfigProvider.overrideWithValue(config)],
      child: const RefugePowerSyncDemoApp(),
    );
  }

  test('initials use grapheme clusters', () {
    expect(memberInitials('Maya'), 'M');
    expect(memberInitials('Alex River'), 'AR');
    expect(memberInitials('  '), '');
    expect(memberInitials('Émile Dupont'), 'ÉD');
    expect(memberInitials('😀 Helper'), '😀H');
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

  test('saved profile survives provider rebuild', () async {
    final container = ProviderContainer(
      overrides: [
        featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
      ],
    );
    addTearDown(container.dispose);
    await container
        .read(memberProfilesProvider.notifier)
        .saveProfile(
          memberId: 'jordan',
          displayName: 'Jordan Renamed',
          listedInDirectory: false,
        );
    container.invalidate(memberProfilesProvider);
    final restored = container.read(memberProfilesProvider).byId['jordan'];
    expect(restored?.displayName, 'Jordan Renamed');
    expect(restored?.listedInDirectory, isFalse);
  });

  test('directory search filters the viewer row when query is non-empty', () {
    final state = MemberProfilesState.seed();
    expect(state.directoryFor('maya', query: 'alex').map((r) => r.id), [
      'alex',
    ]);
    expect(state.directoryFor('maya', query: 'may').map((r) => r.id), ['maya']);
    expect(
      state.directoryFor('maya', query: '').map((r) => r.id),
      containsAll(['alex', 'jordan', 'maya']),
    );
  });

  testWidgets('courses only hides the profile app-bar button', (tester) async {
    await tester.pumpWidget(app(FeatureConfig.coursesOnly));
    await tester.pumpAndSettle();
    expect(find.byType(MemberProfileButton), findsNothing);
  });

  testWidgets('messages tab shows send a message', (tester) async {
    await tester.pumpWidget(app(FeatureConfig.communityOnly));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bottom_nav_label_messages')));
    await tester.pumpAndSettle();
    expect(find.text('Send a message'), findsOneWidget);
  });

  testWidgets('profile avatar initials update while typing', (tester) async {
    await tester.pumpWidget(app(FeatureConfig.communityOnly));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MemberProfileButton));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key(MemberSemantics.profileDisplayNameField)),
      'Nova Lee',
    );
    await tester.pump();
    expect(find.text('NL'), findsOneWidget);
  });

  testWidgets('profile save shows a spinner and records member_profiles sync', (
    tester,
  ) async {
    await tester.pumpWidget(app(FeatureConfig.communityOnly));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MemberProfileButton));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key(MemberSemantics.profileDisplayNameField)),
      'Field Maya',
    );
    await tester.tap(find.text('Save profile'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text('PUT member_profiles'), findsOneWidget);
  });

  testWidgets('app bar publishes the profile_avatar_button semantics id', (
    tester,
  ) async {
    await tester.pumpWidget(app(FeatureConfig.communityOnly));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.byType(MemberProfileButton)),
      matchesSemantics(
        identifier: MemberSemantics.profileAvatarButton,
        isButton: true,
      ),
    );
  });
}
