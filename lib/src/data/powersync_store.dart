import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:powersync/powersync.dart' as ps;
import 'package:refuge_ui/refuge_ui.dart';

import '../features/feature_config.dart';
import '../ui/demo_session.dart';
import 'powersync_schema.dart';
import 'refuge_powersync_connector.dart';

/// Runs [initialize] and closes the underlying SQLite pool via [closePool] if
/// initialization throws, so a subsequent retry never leaks an open pool (`#190`).
Future<void> initializeWithCleanup({
  required Future<void> Function() initialize,
  required Future<void> Function() closePool,
}) async {
  try {
    await initialize();
  } catch (_) {
    try {
      await closePool();
    } catch (_) {
      // Best-effort cleanup; always preserve the original initialization error.
    }
    rethrow;
  }
}

/// Read-only view of one fellowship space synced from `sanctuary_spaces`.
final class SpaceSummary {
  /// Creates a space summary.
  const SpaceSummary({
    required this.id,
    required this.slug,
    required this.title,
    required this.description,
    required this.sortOrder,
  });

  /// Row id.
  final String id;

  /// URL-friendly space slug.
  final String slug;

  /// Display title.
  final String title;

  /// Short description.
  final String description;

  /// Ascending display order.
  final int sortOrder;
}

/// Reactive SQLite-backed store bridging `PowerSyncDatabase` and UI state.
abstract interface class SanctuarySyncStore {
  /// Reactive list of fellowship spaces ordered by `sort_order`.
  Stream<List<SpaceSummary>> watchSpaces();

  /// Reactive list of reflections in chronological order.
  Stream<List<ReflectionNote>> watchReflections();

  /// Reactive list of reflection comments in chronological order.
  Stream<List<CommentNote>> watchComments();

  /// Reactive list of direct messages in chronological order.
  Stream<List<DirectNote>> watchMessages();

  /// Reactive connectivity state mapped to `LiveSyncStatusChip`.
  Stream<SyncHealthState> watchHealth();

  /// Reactive count of queued local mutations in `ps_crud`.
  Stream<int> watchPendingCount();

  /// Permanently rejected operations cleared from `ps_crud`.
  Stream<List<DeadLetterWrite>> watchDeadLetters();

  /// Current dead-letter list snapshot.
  List<DeadLetterWrite> get currentDeadLetters;

  /// Connects to PowerSync OE using the configured backend connector.
  Future<void> connect();

  /// Disconnects from PowerSync OE while keeping local SQLite edits intact.
  Future<void> disconnect();

  /// Inserts or replaces [note] inside local SQLite (`sanctuary_reflections`).
  Future<void> upsertReflection(ReflectionNote note, {DateTime? createdAt});

  /// Inserts or replaces [comment] inside local SQLite (`sanctuary_comments`).
  Future<void> upsertComment(CommentNote comment, {DateTime? createdAt});

  /// Inserts or replaces [message] inside local SQLite (`direct_messages`).
  Future<void> upsertMessage(
    DirectNote message, {
    required String senderName,
    DateTime? createdAt,
  });

  /// Closes the underlying database and any owned resources.
  Future<void> close();
}

/// Real `package:powersync` implementation using `PowerSyncDatabase` + SQLite `watch`.
class LivePowerSyncStore implements SanctuarySyncStore {
  /// Wraps an initialized [database] paired with [connector].
  LivePowerSyncStore({
    required this.database,
    required this.connector,
    required this.config,
    DeadLetterLog? deadLetters,
  }) : deadLetters = deadLetters ?? DeadLetterLog();

  /// Opens a persistent database file at [path] for [endpoints] and [config].
  ///
  /// Awaits [ps.PowerSyncDatabase.initialize] before returning so callers can
  /// subscribe to SQLite `watch` streams without racing an unopened database.
  /// If initialization fails, closes the underlying SQLite pool before rethrowing
  /// so retries never leak a duplicate pool on the same file (`#190`).
  static Future<LivePowerSyncStore> open({
    required String path,
    required RefugeEndpointConfig endpoints,
    required FeatureConfig config,
    required Future<String?> Function() getFirebaseIdToken,
    DeadLetterLog? deadLetters,
  }) async {
    final log = deadLetters ?? DeadLetterLog();
    final db = ps.PowerSyncDatabase(schema: schemaFor(config), path: path);
    await initializeWithCleanup(
      initialize: db.initialize,
      closePool: db.database.close,
    );
    final connector = RefugePowerSyncConnector(
      gatewayBaseUrl: endpoints.gatewayBaseUrl,
      powerSyncUrl: endpoints.powerSyncUrl,
      config: config,
      getFirebaseIdToken: getFirebaseIdToken,
      onDeadLetter: log.record,
    );
    return LivePowerSyncStore(
      database: db,
      connector: connector,
      config: config,
      deadLetters: log,
    );
  }

  /// Active PowerSync SQLite database.
  final ps.PowerSyncDatabase database;

  /// Backend connector handling `/api/auth/token` and transactional `/batch`.
  final RefugePowerSyncConnector connector;

  /// Enabled modules determining which SQLite tables exist in the schema.
  final FeatureConfig config;

  /// Log capturing permanently rejected operations removed from `ps_crud`.
  final DeadLetterLog deadLetters;

  @override
  List<DeadLetterWrite> get currentDeadLetters => deadLetters.entries;

  @override
  Stream<List<DeadLetterWrite>> watchDeadLetters() => deadLetters.stream;

  @override
  Stream<SyncHealthState> watchHealth() => (() async* {
    yield syncHealthFromStatus(database.currentStatus);
    yield* database.statusStream.map(syncHealthFromStatus);
  })().distinct();

  /// Maps PowerSync SDK [ps.SyncStatus] onto shared [SyncHealthState] UI chrome.
  static SyncHealthState syncHealthFromStatus(ps.SyncStatus status) =>
      syncHealthFor(
        connected: status.connected,
        connecting: status.connecting,
        uploading: status.uploading,
        downloading: status.downloading,
      );

  /// Maps connectivity booleans onto shared [SyncHealthState] UI chrome.
  static SyncHealthState syncHealthFor({
    required bool connected,
    required bool connecting,
    required bool uploading,
    required bool downloading,
  }) {
    if (connecting || uploading || downloading) return .syncing;
    return connected ? .live : .offline;
  }

  @override
  Stream<int> watchPendingCount() => database
      .watch(
        'SELECT count(*) AS count FROM ps_crud',
        triggerOnTables: const ['ps_crud'],
      )
      .map((rows) => rows.isEmpty ? 0 : (rows.first['count'] as int?) ?? 0);

  @override
  Stream<List<SpaceSummary>> watchSpaces() {
    const table = 'sanctuary_spaces';
    if (!config.syncTables.contains(table)) {
      return Stream.value(const []);
    }
    return database
        .watch(
          'SELECT id, slug, title, description, sort_order '
          'FROM $table ORDER BY sort_order ASC, id ASC',
          triggerOnTables: const [table],
        )
        .map(
          (rows) => [
            for (final row in rows)
              SpaceSummary(
                id: row['id'] as String,
                slug: row['slug'] as String,
                title: row['title'] as String,
                description: (row['description'] as String?) ?? '',
                sortOrder: (row['sort_order'] as int?) ?? 0,
              ),
          ],
        );
  }

  @override
  Stream<List<ReflectionNote>> watchReflections() {
    const table = 'sanctuary_reflections';
    if (!config.syncTables.contains(table)) {
      return Stream.value(const []);
    }
    return database
        .watch(
          'SELECT id, space_id, author_id, author_name, body '
          'FROM $table ORDER BY created_at ASC, id ASC',
          triggerOnTables: const [table],
        )
        .map(
          (rows) => [
            for (final row in rows)
              ReflectionNote(
                id: row['id'] as String,
                spaceId: row['space_id'] as String,
                authorId: row['author_id'] as String,
                authorName: row['author_name'] as String,
                body: row['body'] as String,
              ),
          ],
        );
  }

  @override
  Stream<List<CommentNote>> watchComments() {
    const table = 'sanctuary_comments';
    if (!config.syncTables.contains(table)) {
      return Stream.value(const []);
    }
    return database
        .watch(
          'SELECT id, reflection_id, parent_comment_id, author_id, author_name, body '
          'FROM $table ORDER BY created_at ASC, id ASC',
          triggerOnTables: const [table],
        )
        .map(
          (rows) => [
            for (final row in rows)
              CommentNote(
                id: row['id'] as String,
                reflectionId: row['reflection_id'] as String,
                parentCommentId: row['parent_comment_id'] as String?,
                authorId: row['author_id'] as String,
                authorName: row['author_name'] as String,
                body: row['body'] as String,
              ),
          ],
        );
  }

  @override
  Stream<List<DirectNote>> watchMessages() {
    const table = 'direct_messages';
    if (!config.syncTables.contains(table)) {
      return Stream.value(const []);
    }
    return database
        .watch(
          'SELECT id, sender_id, recipient_id, body '
          'FROM $table ORDER BY created_at ASC, id ASC',
          triggerOnTables: const [table],
        )
        .map(
          (rows) => [
            for (final row in rows)
              DirectNote(
                id: row['id'] as String,
                senderId: row['sender_id'] as String,
                recipientId: row['recipient_id'] as String,
                body: row['body'] as String,
              ),
          ],
        );
  }

  @override
  Future<void> connect() => database.connect(connector: connector);

  @override
  Future<void> disconnect() => database.disconnect();

  @override
  Future<void> upsertReflection(
    ReflectionNote note, {
    DateTime? createdAt,
  }) async {
    const table = 'sanctuary_reflections';
    if (!config.syncTables.contains(table)) return;
    final stamp = (createdAt ?? DateTime.now().toUtc()).toIso8601String();
    await database.execute(
      'INSERT OR REPLACE INTO $table '
      '(id, space_id, author_id, author_name, body, created_at) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      [note.id, note.spaceId, note.authorId, note.authorName, note.body, stamp],
    );
  }

  @override
  Future<void> upsertComment(CommentNote comment, {DateTime? createdAt}) async {
    const table = 'sanctuary_comments';
    if (!config.syncTables.contains(table)) return;
    final stamp = (createdAt ?? DateTime.now().toUtc()).toIso8601String();
    await database.execute(
      'INSERT OR REPLACE INTO $table '
      '(id, reflection_id, parent_comment_id, author_id, author_name, body, created_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      [
        comment.id,
        comment.reflectionId,
        comment.parentCommentId,
        comment.authorId,
        comment.authorName,
        comment.body,
        stamp,
      ],
    );
  }

  @override
  Future<void> upsertMessage(
    DirectNote message, {
    required String senderName,
    DateTime? createdAt,
  }) async {
    const table = 'direct_messages';
    if (!config.syncTables.contains(table)) return;
    final stamp = (createdAt ?? DateTime.now().toUtc()).toIso8601String();
    await database.execute(
      'INSERT OR REPLACE INTO $table '
      '(id, sender_id, recipient_id, sender_name, body, created_at) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      [
        message.id,
        message.senderId,
        message.recipientId,
        senderName,
        message.body,
        stamp,
      ],
    );
  }

  @override
  Future<void> close() async {
    connector.close();
    await deadLetters.dispose();
    await database.close();
  }
}

/// Store opened by [RefugeBootstrapApp] in the root [ProviderScope].
///
/// Riverpod 2 mounts providers without `dependencies` on the root container, so
/// bootstrap writes the live store here instead of a nested [ProviderScope].
final bootstrappedSanctuarySyncStoreProvider =
    StateProvider<SanctuarySyncStore?>((ref) => null);

/// Optional SQLite-backed PowerSync store; defaults to `null` for fast offline
/// widget tests until configured via `--dart-define` or test overrides.
final sanctuarySyncStoreProvider = Provider<SanctuarySyncStore?>(
  (ref) => ref.watch(bootstrappedSanctuarySyncStoreProvider),
);
