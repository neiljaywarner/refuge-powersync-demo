import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';

void main() {
  final clock = DateTime.utc(2026, 12, 6, 20, 31);

  ProviderContainer container(FeatureConfig config) {
    return ProviderContainer(
      overrides: [
        featureConfigProvider.overrideWithValue(config),
        demoClockProvider.overrideWithValue(clock),
      ],
    );
  }

  test('a double tap in one minute is one reflection and one crud row', () {
    final scope = container(FeatureConfig.communityOnly);
    addTearDown(scope.dispose);
    scope.read(demoSessionProvider.notifier).repeatReflection();

    final session = scope.read(demoSessionProvider);
    expect(session.reflections, hasLength(1));
    expect(session.reflections.single.body, 'A quiet note');
    expect(session.reflections.single.authorId, 'maya');
    expect(
      session.crud.where((entry) => entry.table == 'sanctuary_reflections'),
      hasLength(1),
    );
  });

  test('switching persona attributes the next note to that person', () {
    final scope = container(FeatureConfig.communityOnly);
    addTearDown(scope.dispose);
    final notifier = scope.read(demoSessionProvider.notifier);
    notifier.selectPersona('alex');
    notifier.repeatReflection();

    expect(scope.read(demoSessionProvider).reflections.single.authorId, 'alex');
  });

  test('comments off does not record a reply', () {
    final scope = container(
      const FeatureConfig(
        courses: false,
        community: true,
        directMessages: true,
        comments: false,
      ),
    );
    addTearDown(scope.dispose);
    final notifier = scope.read(demoSessionProvider.notifier);
    notifier.repeatReflection();
    notifier.addReply();

    final session = scope.read(demoSessionProvider);
    expect(session.comments, isEmpty);
    expect(
      session.crud.map((entry) => entry.table),
      isNot(contains('sanctuary_comments')),
    );
  });

  test('a reply nests under the reflection and lands in the inspector', () {
    final scope = container(FeatureConfig.communityOnly);
    addTearDown(scope.dispose);
    final notifier = scope.read(demoSessionProvider.notifier);
    notifier.repeatReflection();
    notifier.addReply();
    notifier.addReply();

    final session = scope.read(demoSessionProvider);
    expect(session.comments, hasLength(2));
    expect(session.comments.first.body, 'A nested reply');
    expect(session.comments.last.parentCommentId, session.comments.first.id);
    expect(session.comments.last.reflectionId, session.reflections.single.id);
    expect(
      session.crud.where((entry) => entry.table == 'sanctuary_comments'),
      hasLength(2),
    );
  });

  test('an enabled message module records one direct message', () {
    final scope = container(FeatureConfig.communityOnly);
    addTearDown(scope.dispose);
    final notifier = scope.read(demoSessionProvider.notifier);
    notifier.sendMessage();
    notifier.selectPersona('alex');
    notifier.sendMessage();

    final session = scope.read(demoSessionProvider);
    expect(session.messages, hasLength(3));
    expect(session.messages.first.body, 'Checking in before Sunday gathering.');
    expect(session.messages[1].body, 'Hello Alex');
    expect(session.messages.last.recipientId, 'maya');
    expect(session.messages.last.body, 'Hello Maya');
    expect(
      session.crud.where((entry) => entry.table == 'direct_messages'),
      hasLength(2),
    );
  });

  test(
    'replies stay scoped per reflection and default clock advances live',
    () {
      final scope = container(FeatureConfig.communityOnly);
      addTearDown(scope.dispose);
      final notifier = scope.read(demoSessionProvider.notifier);
      notifier.postReflection('First reflection');
      notifier.addReply();
      notifier.postReflection('Second reflection');
      notifier.addReply();

      final session = scope.read(demoSessionProvider);
      expect(session.reflections, hasLength(2));
      expect(session.comments, hasLength(2));
      expect(session.comments.last.reflectionId, session.reflections.last.id);
      expect(session.comments.last.parentCommentId, isNull);

      final unoverridden = ProviderContainer(
        overrides: [
          featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
        ],
      );
      addTearDown(unoverridden.dispose);
      expect(unoverridden.read(demoClockProvider), isNull);
      unoverridden
          .read(demoSessionProvider.notifier)
          .postReflection('Live note');
      expect(unoverridden.read(demoSessionProvider).reflections, hasLength(1));
    },
  );

  test('messages stay off when the module is off', () {
    final scope = container(FeatureConfig.communityWithoutDirectMessages);
    addTearDown(scope.dispose);
    scope.read(demoSessionProvider.notifier).sendMessage();

    final session = scope.read(demoSessionProvider);
    expect(session.messages, hasLength(1));
    expect(
      session.messages.single.body,
      'Checking in before Sunday gathering.',
    );
    expect(
      session.crud.map((entry) => entry.table),
      isNot(contains('direct_messages')),
    );
  });
}
