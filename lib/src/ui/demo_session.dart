import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../data/deterministic_id.dart';
import '../data/gateway_write.dart';
import '../features/feature_config.dart';
import '../spaces/feed_engagement.dart';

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
    required this.createdAt,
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

  /// UTC creation instant.
  final DateTime createdAt;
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
    required this.createdAt,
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

  /// UTC creation instant.
  final DateTime createdAt;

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
    required this.feedSort,
    required this.toneFilter,
    required this.careCounts,
    required this.careByUser,
    required this.savedIds,
    required this.composerSendInFlight,
    required this.threadSendInFlight,
    required this.openThreadReflectionId,
    required this.pendingCommentIds,
  });

  /// Empty session for Maya, online.
  static final initial = DemoSession(
    personaId: 'maya',
    offline: false,
    reflections: const [],
    comments: const [],
    messages: const [],
    crud: const [],
    feedSort: FeedSort.newest,
    toneFilter: ToneFilter.all,
    careCounts: const {},
    careByUser: const {},
    savedIds: const {},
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

  /// Active sort chip.
  final FeedSort feedSort;

  /// Active tone filter.
  final ToneFilter toneFilter;

  /// Care reaction counts per reflection id.
  final Map<String, int> careCounts;

  /// One reaction per user id -> reflection id.
  final Map<String, String> careByUser;

  /// Saved reflection ids for this persona.
  final Set<String> savedIds;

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
      createdAt: (n) => n.createdAt,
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
    FeedSort? feedSort,
    ToneFilter? toneFilter,
    Map<String, int>? careCounts,
    Map<String, String>? careByUser,
    Set<String>? savedIds,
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
      feedSort: feedSort ?? this.feedSort,
      toneFilter: toneFilter ?? this.toneFilter,
      careCounts: careCounts ?? this.careCounts,
      careByUser: careByUser ?? this.careByUser,
      savedIds: savedIds ?? this.savedIds,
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

/// Artificial latency for async send tests.
final feedAsyncDelayProvider = Provider<Duration>((ref) => Duration.zero);

/// Mutates [DemoSession] and records gateway writes for enabled tables only.
class DemoSessionNotifier extends Notifier<DemoSession> {
  @override
  DemoSession build() => DemoSession.initial;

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
    state = state.copyWith(offline: value);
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
    final next = Set<String>.from(state.savedIds);
    if (next.contains(reflectionId)) {
      next.remove(reflectionId);
    } else {
      next.add(reflectionId);
    }
    state = state.copyWith(savedIds: next);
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
  void postReflection(String body) {
    _commitReflection(body);
  }

  /// Inserts one reflection with send guard and optional latency.
  Future<void> postReflectionAsync(String body) async {
    if (state.composerSendInFlight) return;
    state = state.copyWith(composerSendInFlight: true);
    await _delay();
    _commitReflection(body);
    state = state.copyWith(composerSendInFlight: false);
  }

  void _commitReflection(String body) {
    const table = 'sanctuary_reflections';
    final config = ref.read(featureConfigProvider);
    if (!config.syncTables.contains(table)) return;
    final author = state.persona;
    final at = _nowUtc();
    final id = deterministicId(
      authorId: author.id,
      parentOrSpaceId: 'space-notes',
      body: body,
      at: at,
    );
    final note = ReflectionNote(
      id: id,
      authorId: author.id,
      authorName: author.label,
      spaceId: 'space-notes',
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
          if (entry.id != id) entry,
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
      if (comment.reflectionId == reflectionId) {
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
    state = state.copyWith(
      comments: [...state.comments, note],
      pendingCommentIds: pending
          ? {...state.pendingCommentIds, id}
          : state.pendingCommentIds,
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
        'created_at': note.createdAt.toIso8601String(),
      },
      comments: state.comments,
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
  }
}

/// Active local session.
final demoSessionProvider = NotifierProvider<DemoSessionNotifier, DemoSession>(
  DemoSessionNotifier.new,
);
