// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/src/feedback/about_tenant_dialog.dart';
import 'package:refuge_powersync_demo/src/feedback/feedback_models.dart';
import 'package:refuge_powersync_demo/src/feedback/vote_feedback_sheet.dart';
import 'package:refuge_powersync_demo/src/ui/refuge_theme.dart';

void main() {
  const tenantId = 'demo-tenant';
  const featureId = 'quiet-hours';

  VoteFeedbackStore seededStore() => VoteFeedbackStore.memory(
    features: const [
      FeatureVoteItem(
        id: featureId,
        title: 'Quiet hours',
        description: 'Mute alerts overnight.',
        voteCount: 0,
        hasVoted: false,
      ),
    ],
  );

  ProviderContainer containerFor({
    required VoteFeedbackStore store,
    required String voterId,
  }) => ProviderContainer(
    overrides: [
      voteFeedbackStoreProvider.overrideWithValue(store),
      voteFeedbackSessionProvider.overrideWithValue(
        VoteFeedbackSession(tenantId: tenantId, voterId: voterId),
      ),
    ],
  );

  Widget harness(ProviderContainer container, Widget home) =>
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: refugeTheme(.sage),
          home: Scaffold(body: home),
        ),
      );

  test('deterministic vote ids stay stable for the same voter and feature', () {
    final first = deterministicVoteId(
      tenantId: tenantId,
      featureId: featureId,
      voterId: 'guest-1',
    );
    final second = deterministicVoteId(
      tenantId: tenantId,
      featureId: featureId,
      voterId: 'guest-1',
    );
    expect(second, first);
    expect(
      first,
      matches(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      ),
    );
    expect(
      deterministicVoteId(
        tenantId: tenantId,
        featureId: featureId,
        voterId: 'guest-2',
      ),
      isNot(first),
    );
  });

  test('optional contact accepts blank, email, and phone', () {
    expect(validateOptionalContact(null), isNull);
    expect(validateOptionalContact(''), isNull);
    expect(validateOptionalContact('   '), isNull);
    expect(validateOptionalContact('hello@example.com'), isNull);
    expect(validateOptionalContact('+1 555 0100'), isNull);
  });

  test('optional contact rejects a malformed non-blank value', () {
    final error = validateOptionalContact('not-a-contact');
    expect(error, isNotNull);
    expect(error, contains('email'));
    expect(error, contains('phone'));
  });

  test('guest vote persists without inflating count on repeat or reload', () {
    final store = seededStore();
    final first = containerFor(store: store, voterId: 'guest-1');
    addTearDown(first.dispose);

    first.read(voteFeedbackProvider.notifier).castVote(featureId);
    first.read(voteFeedbackProvider.notifier).castVote(featureId);
    expect(
      first.read(voteFeedbackProvider).featureById(featureId).voteCount,
      1,
    );
    expect(
      first.read(voteFeedbackProvider).featureById(featureId).hasVoted,
      isTrue,
    );

    first.read(voteFeedbackProvider.notifier).toggleVote(featureId);
    first.read(voteFeedbackProvider.notifier).toggleVote(featureId);
    expect(
      first.read(voteFeedbackProvider).featureById(featureId).voteCount,
      1,
    );

    final reloaded = containerFor(store: store, voterId: 'guest-1');
    addTearDown(reloaded.dispose);
    reloaded.read(voteFeedbackProvider.notifier).castVote(featureId);
    expect(
      reloaded.read(voteFeedbackProvider).featureById(featureId).voteCount,
      1,
    );
    expect(
      reloaded.read(voteFeedbackProvider).featureById(featureId).hasVoted,
      isTrue,
    );
  });

  test('two members voting converge to the same tally', () async {
    final store = seededStore();
    final memberA = containerFor(store: store, voterId: 'member-a');
    final memberB = containerFor(store: store, voterId: 'member-b');
    addTearDown(memberA.dispose);
    addTearDown(memberB.dispose);

    await Future.wait([
      memberA.read(voteFeedbackProvider.notifier).castVote(featureId),
      memberB.read(voteFeedbackProvider.notifier).castVote(featureId),
    ]);
    memberA.read(voteFeedbackProvider.notifier).reload();
    memberB.read(voteFeedbackProvider.notifier).reload();

    expect(
      memberA.read(voteFeedbackProvider).featureById(featureId).voteCount,
      2,
    );
    expect(
      memberB.read(voteFeedbackProvider).featureById(featureId).voteCount,
      2,
    );
    expect(
      memberA.read(voteFeedbackProvider).featureById(featureId).hasVoted,
      isTrue,
    );
    expect(
      memberB.read(voteFeedbackProvider).featureById(featureId).hasVoted,
      isTrue,
    );
  });

  testWidgets(
    'invalid optional contact explains the problem and sends nothing',
    (tester) async {
      final store = seededStore();
      final container = containerFor(store: store, voterId: 'guest-1');
      addTearDown(container.dispose);

      await tester.pumpWidget(harness(container, const VoteFeedbackSheet()));
      await tester.enterText(
        find.byKey(const Key('feedback_message_field')),
        'Please add a calmer night mode.',
      );
      await tester.enterText(
        find.byKey(const Key('feedback_contact_field')),
        'not-a-contact',
      );
      await tester.tap(find.byKey(const Key('feedback_submit_button')));
      await tester.pump();

      expect(find.byKey(const Key('feedback_contact_error')), findsOneWidget);
      expect(find.textContaining('email'), findsWidgets);
      expect(find.byKey(const Key('feedback_success')), findsNothing);
      expect(container.read(voteFeedbackProvider).submittedFeedback, isEmpty);
      expect(store.submittedFeedback, isEmpty);
    },
  );

  testWidgets('About dialog renders the injected tenant name and build stamp', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: refugeTheme(.sage),
        home: const AboutTenantDialog(
          tenantName: 'Harbor House',
          buildStamp: 'qa-2026.12.19',
        ),
      ),
    );

    expect(find.byKey(const Key('about_tenant_dialog')), findsOneWidget);
    expect(find.text('Harbor House'), findsOneWidget);
    expect(find.textContaining('qa-2026.12.19'), findsOneWidget);
    expect(find.textContaining('Vote & Feedback'), findsOneWidget);
    expect(find.textContaining('Sanctuary'), findsNothing);
    expect(find.textContaining('@'), findsNothing);
  });
}
