import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/spaces/feed_engagement.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';

void main() {
  final clock = DateTime.utc(2026, 12, 6, 20, 31, 45);
  final fiveMinutesAgo = clock.subtract(const Duration(minutes: 5));

  group('relativeTimestamp', () {
    test('uses minutes for recent posts', () {
      expect(relativeTimestamp(fiveMinutesAgo, clock), '5m ago');
    });

    test('uses hours inside a day', () {
      expect(
        relativeTimestamp(clock.subtract(const Duration(hours: 3)), clock),
        '3h ago',
      );
    });
  });

  group('sortReflections', () {
    final notes = [
      ReflectionNote(
        id: 'a',
        authorId: 'maya',
        authorName: 'Maya',
        spaceId: 'space-notes',
        body: 'Alpha',
        createdAt: clock,
      ),
      ReflectionNote(
        id: 'b',
        authorId: 'alex',
        authorName: 'Alex',
        spaceId: 'space-notes',
        body: 'Beta',
        createdAt: clock.subtract(const Duration(hours: 1)),
      ),
    ];

    test('newest first', () {
      final sorted = sortReflections(
        notes,
        FeedSort.newest,
        careCounts: const {},
        savedIds: const {},
        createdAt: (n) => n.createdAt!,
        id: (n) => n.id,
      );
      expect(sorted.map((n) => n.body), ['Alpha', 'Beta']);
    });

    test('oldest first', () {
      final sorted = sortReflections(
        notes,
        FeedSort.oldest,
        careCounts: const {},
        savedIds: const {},
        createdAt: (n) => n.createdAt!,
        id: (n) => n.id,
      );
      expect(sorted.map((n) => n.body), ['Beta', 'Alpha']);
    });

    test('most care ranks higher counts first', () {
      final sorted = sortReflections(
        notes,
        FeedSort.mostCare,
        careCounts: const {'b': 2, 'a': 1},
        savedIds: const {},
        createdAt: (n) => n.createdAt!,
        id: (n) => n.id,
      );
      expect(sorted.first.body, 'Beta');
    });
  });

  group('toggleCareReaction', () {
    test('adds then removes one reaction per member', () {
      var counts = <String, int>{};
      var mine = <String, String>{};
      var result = toggleCareReaction(
        counts: counts,
        mineByUser: mine,
        userId: 'maya',
        reflectionId: 'r1',
      );
      counts = result.counts;
      mine = result.mineByUser;
      expect(counts['r1'], 1);
      expect(mine['maya'], 'r1');
      result = toggleCareReaction(
        counts: counts,
        mineByUser: mine,
        userId: 'maya',
        reflectionId: 'r1',
      );
      expect(result.counts['r1'], isNull);
      expect(result.mineByUser.containsKey('maya'), isFalse);
    });
  });

  group('DemoSessionNotifier feed', () {
    ProviderContainer scope() => ProviderContainer(
      overrides: [
        featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
        demoClockProvider.overrideWithValue(clock),
        feedAsyncDelayProvider.overrideWithValue(Duration.zero),
      ],
    );

    test('delete removes reflection and records DELETE', () {
      final container = scope();
      addTearDown(container.dispose);
      final notifier = container.read(demoSessionProvider.notifier);
      notifier.postReflection('Remove me');
      final id = container.read(demoSessionProvider).reflections.single.id;
      notifier.deleteReflection(id);
      final session = container.read(demoSessionProvider);
      expect(session.reflections, isEmpty);
      expect(
        session.crud.where(
          (e) => e.op == 'DELETE' && e.table == 'sanctuary_reflections',
        ),
        hasLength(1),
      );
    });

    test('send guard blocks overlapping posts', () async {
      final container = ProviderContainer(
        overrides: [
          featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
          demoClockProvider.overrideWithValue(clock),
          feedAsyncDelayProvider.overrideWith(
            (ref) => const Duration(milliseconds: 50),
          ),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(demoSessionProvider.notifier);
      final first = notifier.postReflectionAsync('Hello feed');
      notifier.postReflectionAsync('Hello feed');
      await first;
      expect(container.read(demoSessionProvider).reflections, hasLength(1));
    });

    test('pending reply stays when thread sheet closes', () async {
      final container = ProviderContainer(
        overrides: [
          featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
          demoClockProvider.overrideWithValue(clock),
          feedAsyncDelayProvider.overrideWith(
            (ref) => const Duration(milliseconds: 200),
          ),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(demoSessionProvider.notifier);
      notifier.postReflection('Thread host');
      final reflectionId = container
          .read(demoSessionProvider)
          .reflections
          .single
          .id;
      notifier.openThread(reflectionId);
      final pending = notifier.postCommentAsync(
        reflectionId: reflectionId,
        body: 'Pending reply',
      );
      // Unit scope: real async delay is fine outside widget binding.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      notifier.closeThread();
      final mid = container.read(demoSessionProvider);
      expect(mid.comments.single.body, 'Pending reply');
      expect(mid.pendingCommentIds, isNotEmpty);
      await pending;
    });
  });
}
