import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Calm reasons a member can pick when reporting a reflection or comment.
enum ReportReason {
  /// The words feel unkind or unsafe.
  harmful('This feels harmful'),

  /// Repeated or unwanted posts.
  spam('This looks like spam'),

  /// Private details that should not be public.
  privacy('This shares private details'),

  /// Anything else, still without a free-text pile-on.
  somethingElse('Something else');

  const ReportReason(this.label);

  /// Plain-language choice shown in the report sheet.
  final String label;
}

/// What a report points at.
enum ReportedContentKind {
  /// A sanctuary reflection.
  reflection,

  /// A comment on a reflection.
  comment,
}

/// Where a member's own account sits. Nothing here erases server data.
enum AccountStanding {
  /// Visible and able to take part.
  active,

  /// Reversible hide of directory presence.
  paused,

  /// Member asked for deletion. Server erase stays out of this slice.
  deletionRequested,
}

/// One local report, queued for a later Serverpod moderation endpoint.
class ContentReport {
  /// Creates a report.
  const ContentReport({
    required this.id,
    required this.viewerId,
    required this.kind,
    required this.targetId,
    required this.authorId,
    required this.reason,
  });

  /// Stable id for an idempotent queue row.
  final String id;

  /// Member who filed the report.
  final String viewerId;

  /// Reflection or comment.
  final ReportedContentKind kind;

  /// Target row id.
  final String targetId;

  /// Author of the reported row.
  final String authorId;

  /// Chosen reason.
  final ReportReason reason;
}

/// A queued local write ready for Serverpod, with no network call.
class ModerationQueueEntry {
  /// Creates a queue row.
  const ModerationQueueEntry({
    required this.op,
    required this.table,
    required this.id,
  });

  /// `PUT` or `DELETE`.
  final String op;

  /// Future gateway table name.
  final String table;

  /// Row id.
  final String id;

  /// Inspector line, matching [CrudEntry.line].
  String get line => '$op $table';
}

/// Local moderation ledger for the signed-in demo personas.
class ModerationState {
  /// Creates a ledger.
  const ModerationState({
    this.reports = const [],
    this.blocks = const {},
    this.standing = const {},
    this.queue = const [],
    this.actionInFlight = false,
  });

  /// Reports filed on this device.
  final List<ContentReport> reports;

  /// Viewer id to the member ids they have blocked.
  final Map<String, Set<String>> blocks;

  /// Per-member account standing.
  final Map<String, AccountStanding> standing;

  /// Local queue, not yet uploaded.
  final List<ModerationQueueEntry> queue;

  /// True while pause, resume, or deletion confirm is submitting.
  final bool actionInFlight;

  /// Standing for [memberId], defaulting to active.
  AccountStanding standingFor(String memberId) =>
      standing[memberId] ?? AccountStanding.active;

  /// True when [viewerId] has blocked [authorId].
  bool hidesAuthor({required String viewerId, required String authorId}) =>
      viewerId != authorId && (blocks[viewerId]?.contains(authorId) ?? false);

  /// Members whose directory row should be hidden from everyone else.
  ///
  /// Paused and deletion-requested members stay out of other members'
  /// directories. The directory still shows the viewer's own row.
  Set<String> get pausedMemberIds => {
    for (final entry in standing.entries)
      if (entry.value == AccountStanding.paused ||
          entry.value == AccountStanding.deletionRequested)
        entry.key,
  };

  /// Copies with selective overrides.
  ModerationState copyWith({
    List<ContentReport>? reports,
    Map<String, Set<String>>? blocks,
    Map<String, AccountStanding>? standing,
    List<ModerationQueueEntry>? queue,
    bool? actionInFlight,
  }) => ModerationState(
    reports: reports ?? this.reports,
    blocks: blocks ?? this.blocks,
    standing: standing ?? this.standing,
    queue: queue ?? this.queue,
    actionInFlight: actionInFlight ?? this.actionInFlight,
  );
}

/// Latency for account-action spinner tests. Zero in the running demo.
final moderationDelayProvider = Provider<Duration>((ref) => Duration.zero);

/// Report, block, pause, and soft-delete ledger.
class ModerationNotifier extends Notifier<ModerationState> {
  @override
  ModerationState build() => const ModerationState();

  /// Records a report once per viewer, target, and reason.
  void reportContent({
    required String viewerId,
    required ReportedContentKind kind,
    required String targetId,
    required String authorId,
    required ReportReason reason,
  }) {
    final id = '$viewerId:${kind.name}:$targetId:${reason.name}';
    if (state.reports.any((report) => report.id == id)) return;
    final report = ContentReport(
      id: id,
      viewerId: viewerId,
      kind: kind,
      targetId: targetId,
      authorId: authorId,
      reason: reason,
    );
    state = state.copyWith(
      reports: [...state.reports, report],
      queue: [
        ...state.queue,
        ModerationQueueEntry(op: 'PUT', table: 'content_reports', id: id),
      ],
    );
  }

  /// Hides [authorId] from [viewerId] immediately. Does not delete rows.
  void blockMember({required String viewerId, required String authorId}) {
    if (viewerId == authorId) return;
    if (state.hidesAuthor(viewerId: viewerId, authorId: authorId)) return;
    final next = _mutableBlocks();
    next.putIfAbsent(viewerId, () => {}).add(authorId);
    final id = '$viewerId:$authorId';
    state = state.copyWith(
      blocks: next,
      queue: [
        ...state.queue,
        ModerationQueueEntry(op: 'PUT', table: 'member_blocks', id: id),
      ],
    );
  }

  /// Shows [authorId] to [viewerId] again.
  void unblockMember({required String viewerId, required String authorId}) {
    final current = state.blocks[viewerId];
    if (current == null || !current.contains(authorId)) return;
    final next = _mutableBlocks();
    next[viewerId]!.remove(authorId);
    final id = '$viewerId:$authorId';
    state = state.copyWith(
      blocks: next,
      queue: [
        ...state.queue,
        ModerationQueueEntry(op: 'DELETE', table: 'member_blocks', id: id),
      ],
    );
  }

  /// Pauses [memberId]. A second tap while in flight does nothing.
  Future<void> pauseAccount(String memberId) => _setStanding(
    memberId,
    AccountStanding.paused,
    when: (current) => current == AccountStanding.active,
  );

  /// Returns a paused account to active.
  Future<void> resumeAccount(String memberId) => _setStanding(
    memberId,
    AccountStanding.active,
    when: (current) => current == AccountStanding.paused,
  );

  /// Marks deletion requested. Does not erase reflections or call Admin.
  Future<void> requestAccountDeletion(String memberId) => _setStanding(
    memberId,
    AccountStanding.deletionRequested,
    when: (current) => current != AccountStanding.deletionRequested,
  );

  Future<void> _setStanding(
    String memberId,
    AccountStanding next, {
    required bool Function(AccountStanding current) when,
  }) async {
    if (state.actionInFlight) return;
    if (!when(state.standingFor(memberId))) return;
    state = state.copyWith(actionInFlight: true);
    final wait = ref.read(moderationDelayProvider);
    if (wait > Duration.zero) await Future<void>.delayed(wait);
    final standing = Map<String, AccountStanding>.from(state.standing);
    standing[memberId] = next;
    state = state.copyWith(
      standing: standing,
      actionInFlight: false,
      queue: [
        ...state.queue,
        ModerationQueueEntry(
          op: 'PUT',
          table: 'account_standings',
          id: memberId,
        ),
      ],
    );
  }

  Map<String, Set<String>> _mutableBlocks() => {
    for (final entry in state.blocks.entries) entry.key: {...entry.value},
  };
}

/// App-wide moderation ledger.
final moderationProvider =
    NotifierProvider<ModerationNotifier, ModerationState>(
      ModerationNotifier.new,
    );
