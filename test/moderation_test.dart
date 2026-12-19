import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/src/features/member/member_profiles.dart';
import 'package:refuge_powersync_demo/src/moderation/moderation.dart';

void main() {
  test('report, block, and unblock stay local and idempotent', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(moderationProvider.notifier);

    notifier.reportContent(
      viewerId: 'maya',
      kind: ReportedContentKind.reflection,
      targetId: 'note-1',
      authorId: 'alex',
      reason: ReportReason.harmful,
    );
    notifier.reportContent(
      viewerId: 'maya',
      kind: ReportedContentKind.reflection,
      targetId: 'note-1',
      authorId: 'alex',
      reason: ReportReason.harmful,
    );
    notifier.blockMember(viewerId: 'maya', authorId: 'alex');
    notifier.blockMember(viewerId: 'maya', authorId: 'alex');

    final blocked = container.read(moderationProvider);
    expect(blocked.reports, hasLength(1));
    expect(blocked.reports.single.reason, ReportReason.harmful);
    expect(blocked.hidesAuthor(viewerId: 'maya', authorId: 'alex'), isTrue);
    expect(blocked.queue.map((row) => row.line), [
      'PUT content_reports',
      'PUT member_blocks',
    ]);

    notifier.unblockMember(viewerId: 'maya', authorId: 'alex');
    final open = container.read(moderationProvider);
    expect(open.hidesAuthor(viewerId: 'maya', authorId: 'alex'), isFalse);
    expect(open.queue.last.line, 'DELETE member_blocks');
  });

  test('pause hides directory listing and resume restores it', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(moderationProvider.notifier).pauseAccount('jordan');
    final paused = container.read(moderationProvider);
    expect(paused.standingFor('jordan'), AccountStanding.paused);

    final directory = MemberProfilesState.seed().directoryFor(
      'maya',
      hiddenIds: paused.pausedMemberIds,
    );
    expect(directory.map((row) => row.id), isNot(contains('jordan')));

    await container.read(moderationProvider.notifier).resumeAccount('jordan');
    final resumed = container.read(moderationProvider);
    expect(resumed.standingFor('jordan'), AccountStanding.active);
    expect(
      MemberProfilesState.seed()
          .directoryFor('maya', hiddenIds: resumed.pausedMemberIds)
          .map((row) => row.id),
      contains('jordan'),
    );
  });

  test(
    'paused member who requests deletion stays hidden from other directories',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(moderationProvider.notifier);
      await notifier.pauseAccount('jordan');
      await notifier.requestAccountDeletion('jordan');
      final state = container.read(moderationProvider);
      expect(state.standingFor('jordan'), AccountStanding.deletionRequested);
      expect(state.pausedMemberIds, contains('jordan'));

      final others = MemberProfilesState.seed().directoryFor(
        'maya',
        hiddenIds: state.pausedMemberIds,
      );
      expect(others.map((row) => row.id), isNot(contains('jordan')));

      final self = MemberProfilesState.seed().directoryFor(
        'jordan',
        hiddenIds: state.pausedMemberIds,
      );
      expect(self.map((row) => row.id), contains('jordan'));
    },
  );

  test(
    'soft-delete queues one standing row and ignores a second call',
    () async {
      final container = ProviderContainer(
        overrides: [
          moderationDelayProvider.overrideWithValue(
            const Duration(milliseconds: 30),
          ),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(moderationProvider.notifier);
      final first = notifier.requestAccountDeletion('maya');
      final second = notifier.requestAccountDeletion('maya');
      expect(container.read(moderationProvider).actionInFlight, isTrue);
      await Future.wait([first, second]);
      final state = container.read(moderationProvider);
      expect(state.standingFor('maya'), AccountStanding.deletionRequested);
      expect(state.actionInFlight, isFalse);
      expect(
        state.queue.where((row) => row.table == 'account_standings'),
        hasLength(1),
      );
    },
  );
}
