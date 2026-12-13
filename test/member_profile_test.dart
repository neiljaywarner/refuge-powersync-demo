// material_ui is not shipped in this Flutter SDK yet.
// ignore_for_file: deprecated_member_use
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/features/member/member_profile_storage_io.dart';
import 'package:refuge_powersync_demo/src/features/member/member_profiles.dart';
import 'package:refuge_testing/refuge_testing.dart';

void main() {
  late MemberProfilePersistence testPersistence;

  setUp(() {
    testPersistence = MemberProfilePersistence.memory();
    testMemberProfileStoragePath = null;
    resetMemberProfileDeviceStore();
  });

  List<Override> profileOverrides(FeatureConfig config) => [
    featureConfigProvider.overrideWithValue(config),
    memberProfilePersistenceProvider.overrideWithValue(testPersistence),
  ];

  Widget app(FeatureConfig config) => ProviderScope(
    overrides: profileOverrides(config),
    child: const RefugePowerSyncDemoApp(),
  );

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

  test('saved profile survives provider rebuild in one container', () async {
    final container = ProviderContainer(
      overrides: [
        featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
        memberProfilePersistenceProvider.overrideWithValue(testPersistence),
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

  test('saved profile survives a brand-new ProviderContainer', () async {
    final persistence = MemberProfilePersistence.memory();
    final overrides = [
      featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
      memberProfilePersistenceProvider.overrideWithValue(persistence),
    ];
    final first = ProviderContainer(overrides: overrides);
    await first
        .read(memberProfilesProvider.notifier)
        .saveProfile(
          memberId: 'jordan',
          displayName: 'Jordan Renamed',
          listedInDirectory: false,
        );
    first.dispose();
    final second = ProviderContainer(overrides: overrides);
    addTearDown(second.dispose);
    final restored = second.read(memberProfilesProvider).byId['jordan'];
    expect(restored?.displayName, 'Jordan Renamed');
    expect(restored?.listedInDirectory, isFalse);
  });

  test(
    'saved profile survives a new container backed by JSON file storage',
    () async {
      final dir = await Directory.systemTemp.createTemp('member_profiles_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      testMemberProfileStoragePath = '${dir.path}/member_profiles.json';
      final overrides = [
        featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
        memberProfilePersistenceProvider.overrideWithValue(
          MemberProfilePersistence.device(),
        ),
      ];
      final first = ProviderContainer(overrides: overrides);
      await first
          .read(memberProfilesProvider.notifier)
          .saveProfile(
            memberId: 'jordan',
            displayName: 'Jordan File',
            listedInDirectory: false,
          );
      first.dispose();
      final second = ProviderContainer(overrides: overrides);
      addTearDown(second.dispose);
      final restored = second.read(memberProfilesProvider).byId['jordan'];
      expect(restored?.displayName, 'Jordan File');
      expect(restored?.listedInDirectory, isFalse);
    },
  );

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
    final semantics = tester.getSemantics(find.byType(MemberProfileButton));
    expect(semantics.identifier, RefugeSemantics.profileAvatarButton);
    expect(semantics.flagsCollection.isButton, isTrue);
  });
}
