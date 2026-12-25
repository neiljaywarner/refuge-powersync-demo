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
    expect(validateOptionalContact('(555) 010-0123'), isNull);
  });

  test('optional contact rejects a malformed non-blank value', () {
    final error = validateOptionalContact('not-a-contact');
    expect(error, isNotNull);
    expect(error, contains('email'));
    expect(error, contains('phone'));
  });

  test('optional contact rejects punctuation-only phone strings', () {
    expect(validateOptionalContact('1------'), isNotNull);
    expect(validateOptionalContact('12-34'), isNotNull);
    expect(isValidPhoneContact('1------'), isFalse);
    expect(isValidPhoneContact('+1 555 0100'), isTrue);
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

  testWidgets(
    'About dialog stays overflow-free on a small phone with enlarged text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: refugeTheme(.sage),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(3)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showAboutTenantDialog(
                  context,
                  tenantName: 'Harbor House',
                  buildStamp: 'qa-2026.12.19',
                ),
                child: const Text('Open about'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open about'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('about_tenant_dialog')), findsOneWidget);
      expect(find.byKey(const Key('about_build_stamp')), findsOneWidget);
      expect(find.textContaining('home screen'), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);

      await tester.drag(
        find.byKey(const Key('about_tenant_dialog')),
        const Offset(0, -120),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Close'), findsOneWidget);
    },
  );

  test(
    're-submit clears the stale error for a field that is now valid',
    () async {
      final store = seededStore();
      final container = containerFor(store: store, voterId: 'guest-1');
      addTearDown(container.dispose);
      final notifier = container.read(voteFeedbackProvider.notifier);

      expect(
        await notifier.submitFeedback(
          message: 'Please add a calmer night mode.',
          optionalContact: 'not-a-contact',
        ),
        isFalse,
      );
      expect(container.read(voteFeedbackProvider).contactError, isNotNull);
      expect(container.read(voteFeedbackProvider).messageError, isNull);

      expect(
        await notifier.submitFeedback(
          message: '   ',
          optionalContact: 'hello@example.com',
        ),
        isFalse,
      );
      expect(container.read(voteFeedbackProvider).contactError, isNull);
      expect(container.read(voteFeedbackProvider).messageError, isNotNull);

      expect(
        await notifier.submitFeedback(message: '', optionalContact: '1------'),
        isFalse,
      );
      expect(container.read(voteFeedbackProvider).contactError, isNotNull);
      expect(container.read(voteFeedbackProvider).messageError, isNotNull);
      expect(store.submittedFeedback, isEmpty);
    },
  );

  testWidgets(
    'correcting contact then sending a blank note drops the old error',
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
        '1------',
      );
      await tester.tap(find.byKey(const Key('feedback_submit_button')));
      await tester.pump();

      expect(find.byKey(const Key('feedback_contact_error')), findsOneWidget);
      expect(find.byKey(const Key('feedback_message_error')), findsNothing);

      await tester.enterText(
        find.byKey(const Key('feedback_message_field')),
        '',
      );
      await tester.enterText(
        find.byKey(const Key('feedback_contact_field')),
        '+1 555 0100',
      );
      await tester.tap(find.byKey(const Key('feedback_submit_button')));
      await tester.pump();

      expect(find.byKey(const Key('feedback_contact_error')), findsNothing);
      expect(find.byKey(const Key('feedback_message_error')), findsOneWidget);
      expect(store.submittedFeedback, isEmpty);
    },
  );

  test('shared store snapshots hide another session private notes', () async {
    final store = seededStore();
    final memberA = containerFor(store: store, voterId: 'member-a');
    final memberB = containerFor(store: store, voterId: 'member-b');
    addTearDown(memberA.dispose);
    addTearDown(memberB.dispose);

    expect(
      await memberA
          .read(voteFeedbackProvider.notifier)
          .submitFeedback(
            message: 'Member A private note',
            optionalContact: 'a@example.com',
          ),
      isTrue,
    );
    memberB.read(voteFeedbackProvider.notifier).reload();

    expect(
      memberA.read(voteFeedbackProvider).submittedFeedback.single.message,
      'Member A private note',
    );
    expect(memberB.read(voteFeedbackProvider).submittedFeedback, isEmpty);
    expect(store.submittedFeedback, hasLength(1));
    expect(
      store
          .submittedFeedbackFor(
            const VoteFeedbackSession(tenantId: tenantId, voterId: 'member-a'),
          )
          .single
          .optionalContact,
      'a@example.com',
    );
    expect(
      memberA.read(voteFeedbackProvider).successMessage,
      contains('this device'),
    );
    expect(
      memberA.read(voteFeedbackProvider).successMessage,
      isNot(contains('sent')),
    );
  });

  test(
    'resetSession clears one voter without touching the other session',
    () async {
      final store = seededStore();
      const sessionA = VoteFeedbackSession(
        tenantId: tenantId,
        voterId: 'member-a',
      );
      const sessionB = VoteFeedbackSession(
        tenantId: tenantId,
        voterId: 'member-b',
      );
      final memberA = containerFor(store: store, voterId: 'member-a');
      final memberB = containerFor(store: store, voterId: 'member-b');
      addTearDown(memberA.dispose);
      addTearDown(memberB.dispose);

      await memberA.read(voteFeedbackProvider.notifier).castVote(featureId);
      await memberB.read(voteFeedbackProvider.notifier).castVote(featureId);
      await memberA
          .read(voteFeedbackProvider.notifier)
          .submitFeedback(message: 'A note');
      await memberB
          .read(voteFeedbackProvider.notifier)
          .submitFeedback(message: 'B note');

      store.resetSession(sessionA);
      memberA.read(voteFeedbackProvider.notifier).reload();
      memberB.read(voteFeedbackProvider.notifier).reload();

      expect(
        memberA.read(voteFeedbackProvider).featureById(featureId).voteCount,
        1,
      );
      expect(
        memberA.read(voteFeedbackProvider).featureById(featureId).hasVoted,
        isFalse,
      );
      expect(memberA.read(voteFeedbackProvider).submittedFeedback, isEmpty);
      expect(
        memberB.read(voteFeedbackProvider).featureById(featureId).hasVoted,
        isTrue,
      );
      expect(
        memberB.read(voteFeedbackProvider).submittedFeedback.single.message,
        'B note',
      );
      expect(store.submittedFeedbackFor(sessionB), hasLength(1));

      store.reset();
      memberA.read(voteFeedbackProvider.notifier).reload();
      memberB.read(voteFeedbackProvider.notifier).reload();
      expect(
        memberB.read(voteFeedbackProvider).featureById(featureId).voteCount,
        0,
      );
      expect(store.submittedFeedback, isEmpty);
      expect(memberB.read(voteFeedbackProvider).submittedFeedback, isEmpty);
    },
  );

  test(
    'switching session mid-flight never stores feedback under the new session',
    () async {
      final store = seededStore();
      const sessionA = VoteFeedbackSession(
        tenantId: tenantId,
        voterId: 'member-a',
      );
      const sessionB = VoteFeedbackSession(
        tenantId: tenantId,
        voterId: 'member-b',
      );
      final activeSession = StateProvider<VoteFeedbackSession>((_) => sessionA);
      final container = ProviderContainer(
        overrides: [
          voteFeedbackStoreProvider.overrideWithValue(store),
          voteFeedbackSessionProvider.overrideWith(
            (ref) => ref.watch(activeSession),
          ),
        ],
      );
      addTearDown(container.dispose);

      final submission = container
          .read(voteFeedbackProvider.notifier)
          .submitFeedback(message: 'Session A note');
      container.read(activeSession.notifier).state = sessionB;
      container.read(voteFeedbackProvider);

      expect(await submission, isFalse);
      expect(store.submittedFeedbackFor(sessionB), isEmpty);
      expect(store.submittedFeedback, isEmpty);
      expect(container.read(voteFeedbackProvider).submittedFeedback, isEmpty);
    },
  );

  test(
    'disposing the container mid-flight cancels submitFeedback without throwing',
    () async {
      final store = seededStore();
      final container = containerFor(store: store, voterId: 'member-a');

      final submission = container
          .read(voteFeedbackProvider.notifier)
          .submitFeedback(message: 'In-flight note');
      container.dispose();

      expect(await submission, isFalse);
      expect(store.submittedFeedback, isEmpty);
    },
  );

  test('VoteFeedbackSession compares by tenantId and voterId value', () {
    final first = VoteFeedbackSession(tenantId: tenantId, voterId: 'member-a');
    final equal = VoteFeedbackSession(tenantId: tenantId, voterId: 'member-a');
    final other = VoteFeedbackSession(tenantId: tenantId, voterId: 'member-b');

    expect(first, equals(equal));
    expect(first.hashCode, equals(equal.hashCode));
    expect(first, isNot(equals(other)));
  });
}
