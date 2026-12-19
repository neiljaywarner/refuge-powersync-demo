import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_ui/refuge_ui.dart';

import '../data/deterministic_id.dart';
import '../data/gateway_write.dart';
import '../data/powersync_store.dart';
import '../data/refuge_powersync_connector.dart';
import '../features/feature_config.dart';
import '../spaces/feed_engagement.dart';
import '../tenant/tenant_pack.dart';

/// A fictional demo person. Handles stay inside the local gateway seed.
class DemoPerson {
  /// Creates a person.
  const DemoPerson(this.id, this.label);

  /// Gateway subject.
  final String id;

  /// Label shown on the persona switcher.
  final String label;
}

/// Maya, Alex, and Jordan.
const demoPeople = [
  DemoPerson('maya', 'Maya'),
  DemoPerson('alex', 'Alex'),
  DemoPerson('jordan', 'Jordan'),
];

/// One reflection in the local feed.
class ReflectionNote {
  /// Creates a reflection.
  const ReflectionNote({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.spaceId,
    required this.body,
    this.createdAt,
  });

  /// Deterministic client id.
  final String id;

  /// Author subject.
  final String authorId;

  /// Author label.
  final String authorName;

  /// Parent space.
  final String spaceId;

  /// Note text.
  final String body;

  /// UTC creation instant, or null for seeded/SQLite rows without timestamps.
  final DateTime? createdAt;
}

/// A comment hanging off a reflection, optionally under another comment.
class CommentNote {
  /// Creates a comment.
  const CommentNote({
    required this.id,
    required this.reflectionId,
    required this.parentCommentId,
    required this.authorId,
    required this.authorName,
    required this.body,
    this.createdAt,
    this.pending = false,
  });

  /// Deterministic client id.
  final String id;

  /// Reflection this comment belongs to.
  final String reflectionId;

  /// Parent comment when this reply is nested. Null for a top-level reply.
  final String? parentCommentId;

  /// Author subject.
  final String authorId;

  /// Author label.
  final String authorName;

  /// Comment text.
  final String body;

  /// UTC creation instant, or null for SQLite rows without timestamps.
  final DateTime? createdAt;

  /// True while the async write has not settled.
  final bool pending;

  /// Copies with selective overrides.
  CommentNote copyWith({bool? pending}) => CommentNote(
    id: id,
    reflectionId: reflectionId,
    parentCommentId: parentCommentId,
    authorId: authorId,
    authorName: authorName,
    body: body,
    createdAt: createdAt,
    pending: pending ?? this.pending,
  );
}

/// One direct message.
class DirectNote {
  /// Creates a message.
  const DirectNote({
    required this.id,
    required this.senderId,
    required this.recipientId,
    required this.body,
  });

  /// Deterministic client id.
  final String id;

  /// Sender subject.
  final String senderId;

  /// Recipient subject.
  final String recipientId;

  /// Message text.
  final String body;
}

/// One row in the sync inspector.
class CrudEntry {
  /// Creates an inspector row.
  const CrudEntry({required this.op, required this.table, required this.id});

  /// `PUT` or `DELETE`.
  final String op;

  /// Gateway table.
  final String table;

  /// Row id.
  final String id;

  /// Single line for the inspector.
  String get line => '$op $table';
}

/// Local demo state. Nothing here is a network call.
class DemoSession {
  /// Creates a session.
  const DemoSession({
    required this.personaId,
    required this.offline,
    required this.reflections,
    required this.comments,
    required this.messages,
    required this.crud,
    this.liveSyncState,
    this.livePendingCount = 0,
    this.deadLetters = const [],
    this.feedSort = FeedSort.newest,
    this.toneFilter = ToneFilter.all,
    this.careCounts = const {},
    this.careByUser = const {},
    this.savedIdsByPersona = const {},
    this.composerSendInFlight = false,
    this.threadSendInFlight = false,
    this.openThreadReflectionId,
    this.pendingCommentIds = const {},
  });

  /// Empty session for Maya, online.
  static final initial = DemoSession(
    personaId: 'maya',
    offline: false,
    reflections: const [],
    comments: const [],
    messages: const [
      DirectNote(
        id: 'dm-jordan',
        senderId: 'jordan',
        recipientId: 'maya',
        body: 'Checking in before Sunday gathering.',
      ),
    ],
    crud: const [],
    feedSort: FeedSort.newest,
    toneFilter: ToneFilter.all,
    careCounts: const {},
    careByUser: const {},
    savedIdsByPersona: const {},
    composerSendInFlight: false,
    threadSendInFlight: false,
    openThreadReflectionId: null,
    pendingCommentIds: const {},
  );

  /// Active persona id.
  final String personaId;

  /// True when the offline queue is held closed.
  final bool offline;

  /// Reflections, newest last.
  final List<ReflectionNote> reflections;

  /// Comments, including nested replies.
  final List<CommentNote> comments;

  /// Direct messages.
  final List<DirectNote> messages;

  /// Planned gateway writes.
  final List<CrudEntry> crud;

  /// Live connectivity state emitted by [SanctuarySyncStore], when attached.
  final SyncHealthState? liveSyncState;

  /// Live `ps_crud` pending count from [SanctuarySyncStore], when attached.
  final int livePendingCount;

  /// Permanent client errors dead-lettered and cleared from `ps_crud`.
  final List<DeadLetterWrite> deadLetters;

  /// Active sort chip.
  final FeedSort feedSort;

  /// Active tone filter.
  final ToneFilter toneFilter;

  /// Care reaction counts per reflection id.
  final Map<String, int> careCounts;

  /// One reaction per user id -> reflection id.
  final Map<String, String> careByUser;

  /// Saved reflection ids keyed by persona id.
  final Map<String, Set<String>> savedIdsByPersona;

  /// Saved reflection ids for the active persona.
  Set<String> get savedIds => savedIdsByPersona[personaId] ?? const {};

  /// Composer send guard.
  final bool composerSendInFlight;

  /// Thread reply send guard.
  final bool threadSendInFlight;

  /// Reflection id when a thread sheet is open.
  final String? openThreadReflectionId;

  /// Comments still flushing to the gateway.
  final Set<String> pendingCommentIds;

  /// Active person.
  DemoPerson get persona =>
      demoPeople.firstWhere((person) => person.id == personaId);

  /// Effective connectivity pill state combining manual offline toggle and live sync.
  SyncHealthState get effectiveSyncState =>
      offline ? .offline : (liveSyncState ?? .live);

  /// Effective queued operation count shown on the sync chip.
  int get effectivePendingCount =>
      liveSyncState != null ? livePendingCount : (offline ? crud.length : 0);

  /// Reflections after sort and tone filter.
  List<ReflectionNote> get visibleReflections {
    final filtered = reflections
        .where((note) => toneMatches(note.body, toneFilter))
        .toList();
    return sortReflections(
      filtered,
      feedSort,
      careCounts: careCounts,
      savedIds: savedIds,
      createdAt: (n) =>
          n.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      id: (n) => n.id,
    );
  }

  /// Copies the session, replacing the fields that changed.
  DemoSession copyWith({
    String? personaId,
    bool? offline,
    List<ReflectionNote>? reflections,
    List<CommentNote>? comments,
    List<DirectNote>? messages,
    List<CrudEntry>? crud,
    SyncHealthState? liveSyncState,
    bool clearLiveSyncState = false,
    int? livePendingCount,
    List<DeadLetterWrite>? deadLetters,
    FeedSort? feedSort,
    ToneFilter? toneFilter,
    Map<String, int>? careCounts,
    Map<String, String>? careByUser,
    Map<String, Set<String>>? savedIdsByPersona,
    bool? composerSendInFlight,
    bool? threadSendInFlight,
    String? openThreadReflectionId,
    bool clearThread = false,
    Set<String>? pendingCommentIds,
  }) {
    return DemoSession(
      personaId: personaId ?? this.personaId,
      offline: offline ?? this.offline,
      reflections: reflections ?? this.reflections,
      comments: comments ?? this.comments,
      messages: messages ?? this.messages,
      crud: crud ?? this.crud,
      liveSyncState: clearLiveSyncState
          ? null
          : (liveSyncState ?? this.liveSyncState),
      livePendingCount: livePendingCount ?? this.livePendingCount,
      deadLetters: deadLetters ?? this.deadLetters,
      feedSort: feedSort ?? this.feedSort,
      toneFilter: toneFilter ?? this.toneFilter,
      careCounts: careCounts ?? this.careCounts,
      careByUser: careByUser ?? this.careByUser,
      savedIdsByPersona: savedIdsByPersona ?? this.savedIdsByPersona,
      composerSendInFlight: composerSendInFlight ?? this.composerSendInFlight,
      threadSendInFlight: threadSendInFlight ?? this.threadSendInFlight,
      openThreadReflectionId: clearThread
          ? null
          : (openThreadReflectionId ?? this.openThreadReflectionId),
      pendingCommentIds: pendingCommentIds ?? this.pendingCommentIds,
    );
  }
}

/// Optional fixed clock override for tests. When null, each post reads
/// [DateTime.now] in UTC so minute buckets never go stale across a session.
final demoClockProvider = Provider<DateTime?>((ref) => null);

/// When true, the session starts with the offline queue held closed and
/// [DemoSessionNotifier] skips the startup [SanctuarySyncStore.connect] call.
final demoStartsOfflineProvider = Provider<bool>((ref) => false);

/// Artificial latency for async send tests.
final feedAsyncDelayProvider = Provider<Duration>((ref) => Duration.zero);

/// Mutates [DemoSession] and records gateway writes for enabled tables only.
class DemoSessionNotifier extends Notifier<DemoSession> {
  Future<void> _pendingWrites = Future<void>.value();
  final Set<String> _inFlightIds = {};
  var _disposed = false;

  /// Awaits queued asynchronous [SanctuarySyncStore] persistence writes.
  Future<void> flush() => _pendingWrites;

  @override
  DemoSession build() {
    _pendingWrites = Future<void>.value();
    _inFlightIds.clear();
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    final store = ref.watch(sanctuarySyncStoreProvider);
    final startsOffline = ref.watch(demoStartsOfflineProvider);
    if (store != null) _bindStore(store, connect: !startsOffline);
    if (store == null && ref.watch(applyTenantSeedProvider)) {
      return ref
          .watch(bundledTenantPackProvider)
          .seededSession()
          .copyWith(offline: startsOffline);
    }
    return DemoSession.initial.copyWith(
      offline: startsOffline,
      liveSyncState: store != null && startsOffline ? .offline : null,
      deadLetters: store?.currentDeadLetters ?? const [],
    );
  }

  void _bindStore(SanctuarySyncStore store, {required bool connect}) {
    void recordError(Object error) {
      if (_disposed) return;
      state = state.copyWith(
        deadLetters: [
          ...state.deadLetters,
          DeadLetterWrite(
            op: 'STORE',
            table: 'sqlite',
            id: 'stream',
            status: 0,
            message: '$error',
            recordedAt: _nowUtc(),
          ),
        ],
      );
    }

    final subscriptions = <StreamSubscription<Object?>>[
      store.watchReflections().listen((items) {
        if (_disposed) return;
        final merged = [
          ...items,
          for (final opt in state.reflections)
            if (_inFlightIds.contains(opt.id) &&
                items.every((item) => item.id != opt.id))
              opt,
        ];
        state = state.copyWith(reflections: merged);
      }, onError: (Object error, StackTrace _) => recordError(error)),
      store.watchComments().listen((items) {
        if (_disposed) return;
        final merged = [
          ...items,
          for (final opt in state.comments)
            if (_inFlightIds.contains(opt.id) &&
                items.every((item) => item.id != opt.id))
              opt,
        ];
        state = state.copyWith(comments: merged);
      }, onError: (Object error, StackTrace _) => recordError(error)),
      store.watchMessages().listen((items) {
        if (_disposed) return;
        final merged = [
          ...items,
          for (final opt in state.messages)
            if (_inFlightIds.contains(opt.id) &&
                items.every((item) => item.id != opt.id))
              opt,
        ];
        state = state.copyWith(messages: merged);
      }, onError: (Object error, StackTrace _) => recordError(error)),
      store.watchHealth().listen((health) {
        if (!_disposed) state = state.copyWith(liveSyncState: health);
      }, onError: (Object error, StackTrace _) => recordError(error)),
      store.watchPendingCount().listen((count) {
        if (!_disposed) state = state.copyWith(livePendingCount: count);
      }, onError: (Object error, StackTrace _) => recordError(error)),
      store.watchDeadLetters().listen((entries) {
        if (!_disposed) state = state.copyWith(deadLetters: entries);
      }, onError: (Object error, StackTrace _) => recordError(error)),
    ];
    ref.onDispose(() {
      for (final sub in subscriptions) {
        unawaited(sub.cancel());
      }
    });
    if (connect) unawaited(_connectStore(store));
  }

  Future<void> _connectStore(SanctuarySyncStore store) async {
    try {
      await store.connect();
    } on Object catch (error) {
      if (_disposed) return;
      state = state.copyWith(
        liveSyncState: .offline,
        deadLetters: [
          ...state.deadLetters,
          DeadLetterWrite(
            op: 'CONNECT',
            table: 'powersync',
            id: 'connection',
            status: 0,
            message: '$error',
            recordedAt: _nowUtc(),
          ),
        ],
      );
    }
  }

  DateTime _nowUtc() => ref.read(demoClockProvider) ?? DateTime.now().toUtc();

  Future<void> _delay() async {
    final wait = ref.read(feedAsyncDelayProvider);
    if (wait > Duration.zero) await Future<void>.delayed(wait);
  }

  /// Selects Maya, Alex, or Jordan.
  void selectPersona(String id) {
    state = state.copyWith(personaId: id);
  }

  /// Opens or closes the offline queue.
  void setOffline({required bool value}) {
    final store = ref.read(sanctuarySyncStoreProvider);
    state = state.copyWith(
      offline: value,
      liveSyncState: store == null ? null : (value ? .offline : .syncing),
      clearLiveSyncState: store == null,
    );
    if (store != null) {
      unawaited(_toggleConnection(store, offline: value));
    }
  }

  Future<void> _toggleConnection(
    SanctuarySyncStore store, {
    required bool offline,
  }) async {
    try {
      await (offline ? store.disconnect() : store.connect());
    } on Object catch (error) {
      if (_disposed) return;
      state = state.copyWith(
        liveSyncState: .offline,
        deadLetters: [
          ...state.deadLetters,
          DeadLetterWrite(
            op: offline ? 'DISCONNECT' : 'CONNECT',
            table: 'powersync',
            id: 'connection',
            status: 0,
            message: '$error',
            recordedAt: _nowUtc(),
          ),
        ],
      );
    }
  }

  void setFeedSort(FeedSort sort) => state = state.copyWith(feedSort: sort);

  void setToneFilter(ToneFilter filter) =>
      state = state.copyWith(toneFilter: filter);

  void toggleCare(String reflectionId) {
    final toggled = toggleCareReaction(
      counts: state.careCounts,
      mineByUser: state.careByUser,
      userId: state.personaId,
      reflectionId: reflectionId,
    );
    state = state.copyWith(
      careCounts: toggled.counts,
      careByUser: toggled.mineByUser,
    );
  }

  void toggleSaved(String reflectionId) {
    final personaId = state.personaId;
    final byPersona = state.savedIdsByPersona.map(
      (key, value) => MapEntry(key, Set<String>.from(value)),
    );
    final next = Set<String>.from(byPersona[personaId] ?? {});
    if (next.contains(reflectionId)) {
      next.remove(reflectionId);
    } else {
      next.add(reflectionId);
    }
    byPersona[personaId] = next;
    state = state.copyWith(savedIdsByPersona: byPersona);
  }

  void openThread(String reflectionId) {
    state = state.copyWith(openThreadReflectionId: reflectionId);
  }

  void closeThread() => state = state.copyWith(clearThread: true);

  /// Posts the same note twice. The second call replaces the first.
  void repeatReflection() {
    postReflection('A quiet note');
    postReflection('A quiet note');
  }

  /// Inserts or replaces one reflection synchronously.
  void postReflection(String body, {String? spaceId}) {
    _commitReflection(body, spaceId: spaceId);
  }

  /// Inserts one reflection with send guard and optional latency.
  Future<void> postReflectionAsync(String body, {String? spaceId}) async {
    if (state.composerSendInFlight) return;
    final author = state.persona;
    state = state.copyWith(composerSendInFlight: true);
    await _delay();
    _commitReflection(body, author: author, spaceId: spaceId);
    state = state.copyWith(composerSendInFlight: false);
  }

  void _commitReflection(String body, {DemoPerson? author, String? spaceId}) {
    const table = 'sanctuary_reflections';
    final config = ref.read(featureConfigProvider);
    if (!config.syncTables.contains(table)) return;
    final who = author ?? state.persona;
    final at = _nowUtc();
    final targetSpaceId = spaceId ?? 'space-notes';
    final id = deterministicId(
      authorId: who.id,
      parentOrSpaceId: targetSpaceId,
      body: body,
      at: at,
    );
    final note = ReflectionNote(
      id: id,
      authorId: who.id,
      authorName: who.label,
      spaceId: targetSpaceId,
      body: body.trim(),
      createdAt: at,
    );
    _put(
      config: config,
      table: table,
      id: id,
      data: {
        'space_id': note.spaceId,
        'author_id': note.authorId,
        'author_name': note.authorName,
        'body': note.body,
        'created_at': at.toIso8601String(),
      },
      reflections: [
        for (final existing in state.reflections)
          if (existing.id != id) existing,
        note,
      ],
      persist: (store) => store.upsertReflection(note, createdAt: _nowUtc()),
    );
  }

  /// Removes the author's reflection and records `DELETE`.
  void deleteReflection(String id) {
    final note = state.reflections.where((r) => r.id == id).firstOrNull;
    if (note == null || note.authorId != state.personaId) return;
    const table = 'sanctuary_reflections';
    final config = ref.read(featureConfigProvider);
    if (!config.syncTables.contains(table)) return;
    final delete = planGatewayWrite(
      op: 'DELETE',
      table: table,
      id: id,
      config: config,
    );
    final childCommentIds = {
      for (final comment in state.comments)
        if (comment.reflectionId == id) comment.id,
    };
    const commentsTable = 'sanctuary_comments';
    state = state.copyWith(
      reflections: [
        for (final existing in state.reflections)
          if (existing.id != id) existing,
      ],
      comments: [
        for (final comment in state.comments)
          if (comment.reflectionId != id) comment,
      ],
      crud: [
        for (final entry in state.crud)
          if (entry.id != id &&
              !(entry.table == commentsTable &&
                  childCommentIds.contains(entry.id)))
            entry,
        CrudEntry(op: delete.method, table: table, id: id),
      ],
    );
  }

  /// Adds one nested reply under the latest reflection.
  void addReply() {
    if (state.reflections.isEmpty) return;
    _commitComment(
      reflectionId: state.reflections.last.id,
      body: 'A nested reply',
      pending: false,
    );
  }

  /// Async reply with pending state until the delay completes.
  Future<void> postCommentAsync({
    required String reflectionId,
    required String body,
  }) async {
    if (state.threadSendInFlight) return;
    state = state.copyWith(threadSendInFlight: true);
    final id = _commitComment(
      reflectionId: reflectionId,
      body: body,
      pending: true,
    );
    if (id == null) {
      state = state.copyWith(threadSendInFlight: false);
      return;
    }
    await _delay();
    final comments = [
      for (final existing in state.comments)
        if (existing.id == id) existing.copyWith(pending: false) else existing,
    ];
    final pending = Set<String>.from(state.pendingCommentIds)..remove(id);
    state = state.copyWith(
      comments: comments,
      threadSendInFlight: false,
      pendingCommentIds: pending,
    );
    _flushComment(id);
  }

  String? _commitComment({
    required String reflectionId,
    required String body,
    required bool pending,
  }) {
    const table = 'sanctuary_comments';
    final config = ref.read(featureConfigProvider);
    if (!config.showsComments || !config.syncTables.contains(table)) {
      return null;
    }
    final reflection = state.reflections
        .where((r) => r.id == reflectionId)
        .firstOrNull;
    if (reflection == null) return null;
    String? parent;
    for (final comment in state.comments.reversed) {
      if (comment.reflectionId == reflectionId && !comment.pending) {
        parent = comment.id;
        break;
      }
    }
    final author = state.persona;
    final at = _nowUtc();
    final id = deterministicId(
      authorId: author.id,
      parentOrSpaceId: parent ?? reflectionId,
      body: body,
      at: at,
    );
    final note = CommentNote(
      id: id,
      reflectionId: reflectionId,
      parentCommentId: parent,
      authorId: author.id,
      authorName: author.label,
      body: body.trim(),
      createdAt: at,
      pending: pending,
    );
    final pendingIds = pending
        ? {...state.pendingCommentIds, id}
        : (Set<String>.from(state.pendingCommentIds)..remove(id));
    state = state.copyWith(
      comments: [
        for (final existing in state.comments)
          if (existing.id != id) existing,
        note,
      ],
      pendingCommentIds: pendingIds,
    );
    if (!pending) _flushComment(id);
    return id;
  }

  void _flushComment(String id) {
    const table = 'sanctuary_comments';
    final config = ref.read(featureConfigProvider);
    final note = state.comments.where((c) => c.id == id).firstOrNull;
    if (note == null) return;
    _put(
      config: config,
      table: table,
      id: id,
      data: {
        'reflection_id': note.reflectionId,
        'parent_comment_id': note.parentCommentId,
        'author_id': note.authorId,
        'author_name': note.authorName,
        'body': note.body,
        'created_at': (note.createdAt ?? _nowUtc()).toIso8601String(),
      },
      comments: [
        for (final existing in state.comments)
          if (existing.id != id) existing,
        note,
      ],
      persist: (store) => store.upsertComment(note, createdAt: _nowUtc()),
    );
  }

  /// Sends one direct message when that module is on.
  void sendMessage() {
    const table = 'direct_messages';
    final config = ref.read(featureConfigProvider);
    if (!config.messagesEnabled || !config.syncTables.contains(table)) return;
    final author = state.persona;
    final recipient = author.id == 'alex'
        ? demoPeople.firstWhere((person) => person.id == 'maya')
        : demoPeople.firstWhere((person) => person.id == 'alex');
    final body = 'Hello ${recipient.label}';
    final id = deterministicId(
      authorId: author.id,
      parentOrSpaceId: recipient.id,
      body: body,
      at: _nowUtc(),
    );
    final note = DirectNote(
      id: id,
      senderId: author.id,
      recipientId: recipient.id,
      body: body,
    );
    _put(
      config: config,
      table: table,
      id: id,
      data: {
        'sender_id': author.id,
        'recipient_id': recipient.id,
        'sender_name': author.label,
        'body': body,
      },
      messages: [
        for (final existing in state.messages)
          if (existing.id != id) existing,
        note,
      ],
      persist: (store) => store.upsertMessage(
        note,
        senderName: author.label,
        createdAt: _nowUtc(),
      ),
    );
  }

  void recordCrud({
    required String op,
    required String table,
    required String id,
  }) {
    state = state.copyWith(
      crud: [
        for (final entry in state.crud)
          if (entry.id != id) entry,
        CrudEntry(op: op.toUpperCase(), table: table, id: id),
      ],
    );
  }

  void _put({
    required FeatureConfig config,
    required String table,
    required String id,
    required Map<String, Object?> data,
    List<ReflectionNote>? reflections,
    List<CommentNote>? comments,
    List<DirectNote>? messages,
    Future<void> Function(SanctuarySyncStore store)? persist,
  }) {
    final write = planGatewayWrite(
      op: 'PUT',
      table: table,
      id: id,
      opData: data,
      config: config,
    );
    state = state.copyWith(
      reflections: reflections,
      comments: comments,
      messages: messages,
      crud: [
        for (final entry in state.crud)
          if (entry.id != id) entry,
        CrudEntry(op: write.method, table: table, id: id),
      ],
    );
    final store = ref.read(sanctuarySyncStoreProvider);
    if (store != null && persist != null) {
      final previous = _pendingWrites;
      _inFlightIds.add(id);
      Future<void> run() async {
        try {
          await previous;
        } on Object {
          // Keep later persistence writes ordered even if an earlier write threw.
        }
        try {
          await persist(store);
        } on Object catch (error) {
          if (_disposed) return;
          state = state.copyWith(
            deadLetters: [
              ...state.deadLetters,
              DeadLetterWrite(
                op: write.method,
                table: table,
                id: id,
                status: 0,
                message: '$error',
                recordedAt: _nowUtc(),
              ),
            ],
          );
        } finally {
          _inFlightIds.remove(id);
        }
      }

      final next = run();
      _pendingWrites = next;
      unawaited(next);
    }
  }
}

/// Active local session.
final demoSessionProvider = NotifierProvider<DemoSessionNotifier, DemoSession>(
  DemoSessionNotifier.new,
);
