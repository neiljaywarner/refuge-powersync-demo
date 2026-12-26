// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/spaces/feed_engagement.dart';
import 'package:refuge_powersync_demo/src/ui/demo_screen.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';
import 'package:refuge_powersync_demo/src/ui/feed/feed_widgets.dart';
import 'package:refuge_powersync_demo/src/ui/refuge_theme.dart';
import 'package:refuge_ui/refuge_ui.dart';

void main() {
  final clock = DateTime.utc(2026, 12, 6, 20, 31);

  group('CodeRabbit batch fixes', () {
    test('postReflectionAsync keeps author captured before delay', () async {
      final container = ProviderContainer(
        overrides: [
          featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
          demoClockProvider.overrideWithValue(clock),
          feedAsyncDelayProvider.overrideWith(
            (ref) => const Duration(milliseconds: 80),
          ),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(demoSessionProvider.notifier);
      final send = notifier.postReflectionAsync('Maya note');
      notifier.selectPersona('alex');
      await send;
      final note = container.read(demoSessionProvider).reflections.single;
      expect(note.authorId, 'maya');
      expect(note.authorName, 'Maya');
    });

    test('deleteReflection drops completed child comment writes from crud', () {
      final container = ProviderContainer(
        overrides: [
          featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
          demoClockProvider.overrideWithValue(clock),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(demoSessionProvider.notifier);
      notifier.postReflection('Parent post');
      final reflectionId = container
          .read(demoSessionProvider)
          .reflections
          .single
          .id;
      notifier.addReply();
      final commentId = container.read(demoSessionProvider).comments.single.id;
      notifier.deleteReflection(reflectionId);
      final session = container.read(demoSessionProvider);
      expect(session.reflections, isEmpty);
      expect(session.comments, isEmpty);
      expect(
        session.crud.where(
          (e) => e.table == 'sanctuary_comments' && e.id == commentId,
        ),
        isEmpty,
      );
      final reflectionWrites = session.crud.where(
        (e) => e.table == 'sanctuary_reflections' && e.id == reflectionId,
      );
      expect(reflectionWrites, hasLength(1));
      expect(reflectionWrites.first.op, 'DELETE');
      expect(session.crud, hasLength(1));
    });

    test(
      'racing addReply and delayed async reply upserts one comment row',
      () async {
        final container = ProviderContainer(
          overrides: [
            featureConfigProvider.overrideWithValue(
              FeatureConfig.communityOnly,
            ),
            demoClockProvider.overrideWithValue(clock),
            feedAsyncDelayProvider.overrideWith(
              (ref) => const Duration(milliseconds: 100),
            ),
          ],
        );
        addTearDown(container.dispose);
        final notifier = container.read(demoSessionProvider.notifier);
        notifier.postReflection('Host');
        final reflectionId = container
            .read(demoSessionProvider)
            .reflections
            .single
            .id;
        final delayed = notifier.postCommentAsync(
          reflectionId: reflectionId,
          body: 'A nested reply',
        );
        notifier.addReply();
        final mid = container.read(demoSessionProvider);
        expect(mid.comments, hasLength(1));
        expect(
          mid.crud.where((e) => e.table == 'sanctuary_comments'),
          hasLength(1),
        );
        await delayed;
        final done = container.read(demoSessionProvider);
        expect(done.comments, hasLength(1));
        expect(done.comments.single.pending, isFalse);
      },
    );

    test('sync reply skips pending parent for nesting', () async {
      final container = ProviderContainer(
        overrides: [
          featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
          demoClockProvider.overrideWithValue(clock),
          feedAsyncDelayProvider.overrideWith(
            (ref) => const Duration(milliseconds: 100),
          ),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(demoSessionProvider.notifier);
      notifier.postReflection('Host');
      final reflectionId = container
          .read(demoSessionProvider)
          .reflections
          .single
          .id;
      final pending = notifier.postCommentAsync(
        reflectionId: reflectionId,
        body: 'Still pending',
      );
      notifier.addReply();
      final mid = container.read(demoSessionProvider);
      final nested = mid.comments.last;
      expect(nested.body, 'A nested reply');
      expect(nested.parentCommentId, isNull);
      await pending;
    });

    test('saved posts are scoped per persona', () {
      final container = ProviderContainer(
        overrides: [
          featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
          demoClockProvider.overrideWithValue(clock),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(demoSessionProvider.notifier);
      notifier.postReflection('Saved once');
      final id = container.read(demoSessionProvider).reflections.single.id;
      notifier.toggleSaved(id);
      expect(container.read(demoSessionProvider).savedIds, contains(id));
      notifier.selectPersona('alex');
      expect(container.read(demoSessionProvider).savedIds, isEmpty);
    });

    test('sortReflections preserves input order on ties', () {
      final sameTime = clock;
      final notes = [
        ReflectionNote(
          id: 'first',
          authorId: 'maya',
          authorName: 'Maya',
          spaceId: 'space-notes',
          body: 'One',
          createdAt: sameTime,
        ),
        ReflectionNote(
          id: 'second',
          authorId: 'maya',
          authorName: 'Maya',
          spaceId: 'space-notes',
          body: 'Two',
          createdAt: sameTime,
        ),
      ];
      final sorted = sortReflections(
        notes,
        FeedSort.newest,
        careCounts: const {},
        savedIds: const {},
        createdAt: (n) => n.createdAt!,
        id: (n) => n.id,
      );
      expect(sorted.map((n) => n.id), ['first', 'second']);
    });
  });

  group('FeedComposer', () {
    Widget composerApp({Duration delay = const Duration(milliseconds: 200)}) =>
        ProviderScope(
          overrides: [
            featureConfigProvider.overrideWithValue(
              FeatureConfig.communityOnly,
            ),
            demoClockProvider.overrideWithValue(clock),
            feedAsyncDelayProvider.overrideWith((ref) => delay),
          ],
          child: MaterialApp(
            theme: refugeTheme(SensoryMode.sage),
            home: const Scaffold(body: FeedComposer()),
          ),
        );

    testWidgets('does not clear text typed during a pending send', (
      tester,
    ) async {
      await tester.pumpWidget(composerApp());
      await tester.enterText(
        find.byKey(const Key('feed_composer_field')),
        'First draft',
      );
      await tester.tap(find.byKey(const Key('feed_composer_send')));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('feed_composer_field')),
        'Second draft',
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Second draft'), findsOneWidget);
    });
  });

  group('ReflectionThreadSheet', () {
    testWidgets('scrolls many replies without overflow on phone viewport', (
      tester,
    ) async {
      final scope = ProviderContainer(
        overrides: [
          featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
          demoClockProvider.overrideWithValue(clock),
        ],
      );
      addTearDown(scope.dispose);
      final notifier = scope.read(demoSessionProvider.notifier);
      notifier.postReflection('Busy thread');
      final reflectionId = scope
          .read(demoSessionProvider)
          .reflections
          .single
          .id;
      for (var i = 0; i < 30; i++) {
        await notifier.postCommentAsync(
          reflectionId: reflectionId,
          body: 'Reply $i',
        );
      }
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: scope,
          child: MaterialApp(
            theme: refugeTheme(SensoryMode.sage),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    builder: (context) =>
                        ReflectionThreadSheet(reflectionId: reflectionId),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('thread_composer_field')), findsOneWidget);
      expect(find.text('Reply 0'), findsOneWidget);
      final composerBox = tester.renderObject<RenderBox>(
        find.byKey(const Key('thread_composer_field')),
      );
      expect(composerBox.hasSize, isTrue);
      final viewportHeight = tester.getSize(find.byType(MaterialApp)).height;
      expect(
        composerBox.localToGlobal(Offset.zero).dy + composerBox.size.height,
        lessThanOrEqualTo(viewportHeight + 1),
      );
    });
  });

  testWidgets('Thread entry is hidden when comments are disabled', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          featureConfigProvider.overrideWithValue(
            const FeatureConfig(
              courses: false,
              community: true,
              directMessages: false,
              comments: false,
            ),
          ),
          demoClockProvider.overrideWithValue(clock),
        ],
        child: const RefugePowerSyncDemoApp(),
      ),
    );
    await tester.pump();
    final notifier = ProviderScope.containerOf(
      tester.element(find.byType(RefugeDemoScreen)),
    ).read(demoSessionProvider.notifier);
    notifier.postReflection('No thread');
    await tester.pump();
    expect(find.text('Thread'), findsNothing);
    expect(find.text('Reply'), findsNothing);
  });
}
