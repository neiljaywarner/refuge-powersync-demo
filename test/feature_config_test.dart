// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/features/module_rail.dart';

void main() {
  test('courses only keeps community data and messages off', () {
    const config = FeatureConfig.coursesOnly;
    expect(config.navLabels, ['Courses']);
    expect(config.syncTables, isEmpty);
    expect(config.showsComments, isFalse);
  });

  test('community only includes comments and messages', () {
    const config = FeatureConfig.communityOnly;
    expect(config.navLabels, ['Community', 'Messages']);
    expect(config.syncTables, [
      'sanctuary_spaces',
      'sanctuary_reflections',
      'sanctuary_comments',
      'direct_messages',
      'member_profiles',
    ]);
    expect(config.showsComments, isTrue);
  });

  test('community without direct messages omits the message module', () {
    const config = FeatureConfig.communityWithoutDirectMessages;
    expect(config.navLabels, ['Community']);
    expect(config.syncTables, isNot(contains('direct_messages')));
    expect(config.syncTables, contains('sanctuary_reflections'));
    expect(config.showsComments, isTrue);
  });

  test('comments can be off while community stays on', () {
    const config = FeatureConfig(
      courses: false,
      community: true,
      directMessages: true,
      comments: false,
    );
    expect(config.showsComments, isFalse);
    expect(config.syncTables, isNot(contains('sanctuary_comments')));
    expect(config.navLabels, contains('Messages'));
  });

  test('json config loads independent flags', () {
    final config = FeatureConfig.fromJson(const {
      'courses': true,
      'community': false,
      'directMessages': true,
      'comments': true,
    });
    expect(config.navLabels, ['Courses']);
    expect(config.syncTables, isEmpty);
  });

  testWidgets('courses-only rail does not show community or messages', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          featureConfigProvider.overrideWithValue(FeatureConfig.coursesOnly),
        ],
        child: const MaterialApp(home: ModuleRail()),
      ),
    );
    expect(find.text('Courses'), findsOneWidget);
    expect(find.text('Community'), findsNothing);
    expect(find.text('Messages'), findsNothing);
  });

  testWidgets('community-only rail shows community and messages', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
        ],
        child: const MaterialApp(home: ModuleRail()),
      ),
    );
    expect(find.text('Community'), findsOneWidget);
    expect(find.text('Messages'), findsOneWidget);
    expect(find.text('Courses'), findsNothing);
  });

  testWidgets('community without messages hides the messages entry', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          featureConfigProvider.overrideWithValue(
            FeatureConfig.communityWithoutDirectMessages,
          ),
        ],
        child: const MaterialApp(home: ModuleRail()),
      ),
    );
    expect(find.text('Community'), findsOneWidget);
    expect(find.text('Messages'), findsNothing);
    expect(find.text('Courses'), findsNothing);
  });
}
