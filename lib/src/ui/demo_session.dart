import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../data/deterministic_id.dart';
import '../data/gateway_write.dart';
import '../features/feature_config.dart';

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
  });

  /// Empty session for Maya, online.
  static const initial = DemoSession(
    personaId: 'maya',
    offline: false,
    reflections: [],
    comments: [],
    messages: [],
    crud: [],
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

  /// Active person.
  DemoPerson get persona =>
      demoPeople.firstWhere((person) => person.id == personaId);

  /// Copies the session, replacing the fields that changed.
  DemoSession copyWith({
    String? personaId,
    bool? offline,
    List<ReflectionNote>? reflections,
    List<CommentNote>? comments,
    List<DirectNote>? messages,
    List<CrudEntry>? crud,
  }) {
    return DemoSession(
      personaId: personaId ?? this.personaId,
      offline: offline ?? this.offline,
      reflections: reflections ?? this.reflections,
      comments: comments ?? this.comments,
      messages: messages ?? this.messages,
      crud: crud ?? this.crud,
    );
  }
}

/// Optional fixed clock override for tests. When null, each post reads
/// [DateTime.now] in UTC so minute buckets never go stale across a session.
final demoClockProvider = Provider<DateTime?>((ref) => null);

/// Mutates [DemoSession] and records gateway writes for enabled tables only.
class DemoSessionNotifier extends Notifier<DemoSession> {
  @override
  DemoSession build() => DemoSession.initial;

  DateTime _nowUtc() => ref.read(demoClockProvider) ?? DateTime.now().toUtc();

  /// Selects Maya, Alex, or Jordan.
  void selectPersona(String id) {
    state = state.copyWith(personaId: id);
  }

  /// Keeps the inspector aligned when another module records a gateway row.
  void recordCrud({
    required String op,
    required String table,
    required String id,
  }) {
    state = state.copyWith(
      crud: [
        for (final entry in state.crud)
          if (entry.id != id) entry,
        CrudEntry(op: op, table: table, id: id),
      ],
    );
  }

  /// Opens or closes the offline queue.
  void setOffline({required bool value}) {
    state = state.copyWith(offline: value);
  }

  /// Posts the same note twice. The second call replaces the first.
  void repeatReflection() {
    postReflection('A quiet note');
    postReflection('A quiet note');
  }

  /// Inserts or replaces one reflection.
  void postReflection(String body) {
    const table = 'sanctuary_reflections';
    final config = ref.read(featureConfigProvider);
    if (!config.syncTables.contains(table)) return;
    final author = state.persona;
    final id = deterministicId(
      authorId: author.id,
      parentOrSpaceId: 'space-notes',
      body: body,
      at: _nowUtc(),
    );
    final note = ReflectionNote(
      id: id,
      authorId: author.id,
      authorName: author.label,
      spaceId: 'space-notes',
      body: body.trim(),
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
      },
      reflections: [
        for (final existing in state.reflections)
          if (existing.id != id) existing,
        note,
      ],
    );
  }

  /// Adds one nested reply under the latest reflection.
  void addReply() {
    const table = 'sanctuary_comments';
    final config = ref.read(featureConfigProvider);
    if (!config.showsComments || state.reflections.isEmpty) return;
    if (!config.syncTables.contains(table)) return;
    final reflection = state.reflections.last;
    String? parent;
    for (final comment in state.comments.reversed) {
      if (comment.reflectionId == reflection.id) {
        parent = comment.id;
        break;
      }
    }
    final author = state.persona;
    const body = 'A nested reply';
    final id = deterministicId(
      authorId: author.id,
      parentOrSpaceId: parent ?? reflection.id,
      body: body,
      at: _nowUtc(),
    );
    final note = CommentNote(
      id: id,
      reflectionId: reflection.id,
      parentCommentId: parent,
      authorId: author.id,
      authorName: author.label,
      body: body,
    );
    _put(
      config: config,
      table: table,
      id: id,
      data: {
        'reflection_id': reflection.id,
        'parent_comment_id': parent,
        'author_id': author.id,
        'author_name': author.label,
        'body': body,
      },
      comments: [
        for (final existing in state.comments)
          if (existing.id != id) existing,
        note,
      ],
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
