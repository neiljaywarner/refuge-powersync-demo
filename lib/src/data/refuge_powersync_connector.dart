import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:powersync/powersync.dart' as ps;

import '../features/feature_config.dart';
import 'gateway_write.dart';

/// Base URLs pairing Serverpod endpoints with self-hosted PowerSync OE.
final class RefugeEndpointConfig {
  /// Creates an endpoint pair for auth/batch uploads and sync streaming.
  const RefugeEndpointConfig({
    required this.gatewayBaseUrl,
    required this.powerSyncUrl,
  });

  /// Serverpod origin serving `POST /api/auth/token` and `POST /batch`.
  final String gatewayBaseUrl;

  /// PowerSync Open Edition origin serving `/sync/stream`.
  final String powerSyncUrl;

  /// Reads `--dart-define=GATEWAY_BASE_URL` and `--dart-define=POWERSYNC_URL`,
  /// returning `null` when either URL is absent.
  static RefugeEndpointConfig? fromEnvironment() {
    const gateway = String.fromEnvironment('GATEWAY_BASE_URL');
    const powerSync = String.fromEnvironment('POWERSYNC_URL');
    if (gateway.isEmpty || powerSync.isEmpty) return null;
    return RefugeEndpointConfig(
      gatewayBaseUrl: gateway,
      powerSyncUrl: powerSync,
    );
  }
}

/// Record of a permanently rejected `POST /batch` operation cleared from `ps_crud`.
final class DeadLetterWrite {
  /// Creates a dead-letter entry for a rejected CRUD op.
  const DeadLetterWrite({
    required this.op,
    required this.table,
    required this.id,
    required this.status,
    required this.message,
    required this.recordedAt,
  });

  /// CRUD verb (`PUT`, `PATCH`, or `DELETE`).
  final String op;

  /// Target table name.
  final String table;

  /// Row id rejected by the server or local policy.
  final String id;

  /// Conclusive HTTP status (`400`, `403`, `409`, `413`, `422`), `400` for
  /// local policy, or `0` for a local store/stream/connection failure.
  final int status;

  /// Human-readable reason shown in logs and the sync inspector.
  final String message;

  /// UTC timestamp when the op was dead-lettered.
  final DateTime recordedAt;

  /// True when [status] is not an HTTP response (local SQLite/stream/connect).
  bool get isLocalError => status <= 0;

  /// Truncated [message] safe to render in the Sync inspector.
  String get inspectorMessage => sanitizeDeadLetterMessage(message);

  /// Concise line rendered in the demo Sync inspector.
  String get line {
    if (isLocalError) {
      final detail = inspectorMessage;
      final prefix = 'Local error $op $table ($id)';
      return detail.isEmpty ? prefix : '$prefix: $detail';
    }
    return 'Rejected ($status) $op $table ($id)';
  }
}

/// Maximum inspector characters kept from [DeadLetterWrite.message].
const deadLetterInspectorMessageLimit = 120;

/// Redacts credential-like tokens and truncates [raw] for inspector display.
String sanitizeDeadLetterMessage(String raw) {
  var text = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
  text = text.replaceAll(
    RegExp(r'Bearer\s+[A-Za-z0-9._\-+=/]+', caseSensitive: false),
    'Bearer [redacted]',
  );
  text = text.replaceAll(
    RegExp(r'eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+'),
    '[redacted-jwt]',
  );
  text = text.replaceAllMapped(
    RegExp(
      '["\']?(firebaseIdToken|idToken|access_token|refresh_token|authorization)'
      '["\']?\\s*[:=]\\s*["\']?[^"\',\\s}]+["\']?',
      caseSensitive: false,
    ),
    (match) => '${match[1]}=[redacted]',
  );
  if (text.length <= deadLetterInspectorMessageLimit) return text;
  return '${text.substring(0, deadLetterInspectorMessageLimit)}…';
}

/// Failure exchanging a Firebase ID token at `POST /api/auth/token`.
final class GatewayAuthException implements Exception {
  /// Creates a token exchange failure.
  const GatewayAuthException(this.statusCode, this.message);

  /// HTTP status code, or `401` when credentials are unavailable before upload.
  final int statusCode;

  /// Diagnostic summary without token values.
  final String message;

  @override
  String toString() => 'GatewayAuthException($statusCode): $message';
}

/// Broadcasts permanently rejected operations without storing them in `ps_crud`.
final class DeadLetterLog {
  final List<DeadLetterWrite> _entries = [];
  final StreamController<List<DeadLetterWrite>> _controller =
      StreamController<List<DeadLetterWrite>>.broadcast();

  /// Recorded dead-letter entries, oldest first.
  List<DeadLetterWrite> get entries => List.unmodifiable(_entries);

  /// Emits the updated list whenever a write is dead-lettered.
  Stream<List<DeadLetterWrite>> get stream => _controller.stream;

  /// Appends [entry] and notifies listeners if still open.
  void record(DeadLetterWrite entry) {
    _entries.add(entry);
    if (!_controller.isClosed) _controller.add(entries);
  }

  /// Releases the underlying stream controller.
  Future<void> dispose() => _controller.close();
}

final class _TxReplayState {
  const _TxReplayState({
    required this.confirmed,
    required this.uncertain,
    required this.writes,
    required this.unsent,
    required this.replayUncertainFirst,
  });

  final List<Map<String, Object?>> confirmed;
  final List<GatewayChunk> uncertain;
  final List<GatewayWrite> writes;
  final List<GatewayWrite> unsent;
  final bool replayUncertainFirst;
}

/// Connects `PowerSyncDatabase` to Serverpod `/api/auth/token` and `/batch`.
///
/// Transient errors (`5xx`, `408`, `401`, and transport failures) preserve the
/// exact `uploadId` / chunk state and rethrow so PowerSync retries. Conclusive
/// rejections (`400`, `403`, `409`, `413`, `422`) record dead letters and call
/// `tx.complete()` so a single rejected op never jams `ps_crud`.
class RefugePowerSyncConnector extends ps.PowerSyncBackendConnector {
  /// Creates a connector targeting [gatewayBaseUrl] and [powerSyncUrl].
  RefugePowerSyncConnector({
    required this.gatewayBaseUrl,
    required this.powerSyncUrl,
    required this.config,
    required Future<String?> Function() getFirebaseIdToken,
    http.Client? httpClient,
    void Function(DeadLetterWrite write)? onDeadLetter,
    DateTime Function()? clock,
    this.requestTimeout = const Duration(seconds: 15),
  }) : _getFirebaseIdToken = getFirebaseIdToken,
       _httpClient = httpClient ?? http.Client(),
       _ownsClient = httpClient == null,
       _onDeadLetter = onDeadLetter,
       _clock = clock ?? (() => DateTime.now().toUtc());

  /// Serverpod HTTP origin (`POST /api/auth/token`, `POST /batch`).
  final String gatewayBaseUrl;

  /// PowerSync Open Edition base URL.
  final String powerSyncUrl;

  /// Active module toggles gating allowed sync tables.
  final FeatureConfig config;

  /// Per-request HTTP timeout.
  final Duration requestTimeout;

  final Future<String?> Function() _getFirebaseIdToken;
  final http.Client _httpClient;
  final bool _ownsClient;
  final void Function(DeadLetterWrite write)? _onDeadLetter;
  final DateTime Function() _clock;
  final Map<String, _TxReplayState> _replays = {};

  Uri _endpoint(String path) {
    final trimmed = gatewayBaseUrl.endsWith('/')
        ? gatewayBaseUrl.substring(0, gatewayBaseUrl.length - 1)
        : gatewayBaseUrl;
    final suffix = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$trimmed$suffix');
  }

  @override
  Future<ps.PowerSyncCredentials?> fetchCredentials() async {
    final idToken = (await _getFirebaseIdToken())?.trim();
    if (idToken == null || idToken.isEmpty) return null;

    final response = await _httpClient
        .post(
          _endpoint('/api/auth/token'),
          headers: const {
            'content-type': 'application/json',
            'accept': 'application/json',
          },
          body: jsonEncode({'firebaseIdToken': idToken}),
        )
        .timeout(requestTimeout);

    if (response.statusCode != 200) {
      throw GatewayAuthException(
        response.statusCode,
        'POST /api/auth/token failed with HTTP ${response.statusCode}',
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const GatewayAuthException(502, 'Unexpected token response shape');
    }
    final token = decoded['token'];
    if (token is! String || token.isEmpty) {
      throw const GatewayAuthException(
        502,
        'Missing PowerSync JWT in token response',
      );
    }
    final user = decoded['user'];
    final userId = user is Map ? user['id'] as String? : null;

    return ps.PowerSyncCredentials(
      endpoint: powerSyncUrl,
      token: token,
      userId: userId,
      expiresAt: ps.PowerSyncCredentials.getExpiryDate(token),
    );
  }

  @override
  Future<void> uploadData(ps.PowerSyncDatabase database) async {
    final clientId = await database.getClientId();
    while (true) {
      final tx = await database.getNextCrudTransaction();
      if (tx == null) break;
      if (tx.crud.isEmpty) {
        await tx.complete();
        continue;
      }

      final txKey = tx.transactionId != null
          ? 'tx:${tx.transactionId}'
          : 'op:${tx.crud.first.clientId}';
      final replayKey = '$clientId:$txKey';
      final uploadId = _boundedUploadId(clientId, txKey);

      final planned = _planTransactionWrites(tx.crud, uploadId: uploadId);
      if (planned.isEmpty) {
        await tx.complete();
        continue;
      }

      await _uploadPlannedTransaction(
        replayKey: replayKey,
        uploadId: uploadId,
        planned: planned,
      );
      await tx.complete();
    }
  }

  List<GatewayWrite> _planTransactionWrites(
    List<ps.CrudEntry> crud, {
    required String uploadId,
  }) {
    final planned = <GatewayWrite>[];
    var currentChunk = <GatewayWrite>[];
    var chunkIndex = 0;

    for (final entry in crud) {
      try {
        final write = planGatewayWrite(
          op: entry.op.toJson(),
          table: entry.table,
          id: entry.id,
          opData: entry.opData,
          config: config,
        );
        // Validate serialized batch size with the same chunk index and upload ID
        // used at upload time so an oversized single op dead-letters instead of
        // throwing ArgumentError later and jamming ps_crud.
        final candidate = [...currentChunk, write];
        final committed = List<Map<String, Object?>>.filled(
          chunkIndex,
          const {},
        );
        try {
          final batches = planGatewayBatches(
            candidate,
            uploadId: uploadId,
            committed: committed,
          );
          if (batches.length - chunkIndex > 1) {
            chunkIndex += 1;
            currentChunk = [write];
          } else {
            currentChunk.add(write);
          }
          planned.add(write);
        } on ArgumentError catch (error) {
          _emitDeadLetter(
            op: entry.op.toJson(),
            table: entry.table,
            id: entry.id,
            status: 413,
            message: '$error',
          );
        }
      } on Object catch (error) {
        _emitDeadLetter(
          op: entry.op.toJson(),
          table: entry.table,
          id: entry.id,
          status: 400,
          message: '$error',
        );
      }
    }
    return planned;
  }

  Future<void> _uploadPlannedTransaction({
    required String replayKey,
    required String uploadId,
    required List<GatewayWrite> planned,
  }) async {
    var replay = _replays[replayKey];
    while (true) {
      final creds = await getCredentialsCached();
      if (creds == null || creds.token.isEmpty) {
        throw const GatewayAuthException(401, 'Not signed in for batch upload');
      }
      try {
        await postGatewayBatches(
          writes: replay?.writes ?? planned,
          uploadId: uploadId,
          confirmed: replay?.confirmed ?? const [],
          uncertain: replay?.uncertain ?? const [],
          unsent: replay?.unsent ?? const [],
          replayUncertainFirst: replay?.replayUncertainFirst ?? true,
          post: ({required httpMethod, required path, required body}) =>
              _postJson(
                token: creds.token,
                httpMethod: httpMethod,
                path: path,
                body: body,
              ),
        );
        _replays.remove(replayKey);
        return;
      } on GatewayUploadException catch (error) {
        if (!error.mayCorrect) {
          if (error.status == 401) invalidateCredentials();
          _replays[replayKey] = _TxReplayState(
            confirmed: error.confirmed,
            uncertain: error.uncertain,
            writes: error.pending,
            unsent: error.unsent,
            replayUncertainFirst: true,
          );
          rethrow;
        }
        for (final rejected in error.pending) {
          _emitDeadLetter(
            op: rejected.op,
            table: rejected.table,
            id: rejected.id,
            status: error.status,
            message: 'Server rejected batch op with HTTP ${error.status}',
          );
        }
        if (error.uncertain.isEmpty && error.unsent.isEmpty) {
          _replays.remove(replayKey);
          return;
        }
        // Keep remaining uncertain/unsent writes so transient errors on later
        // chunks never replay already-confirmed or dead-lettered items.
        replay = _TxReplayState(
          confirmed: error.confirmed,
          uncertain: error.uncertain,
          writes: const [],
          unsent: error.unsent,
          replayUncertainFirst: false,
        );
        _replays[replayKey] = replay;
      }
    }
  }

  Future<int> _postJson({
    required String token,
    required String httpMethod,
    required String path,
    required Map<String, Object?> body,
  }) async {
    if (httpMethod != 'POST') {
      throw UnsupportedError(
        'Expected POST for PowerSync batch upload, got $httpMethod',
      );
    }
    final response = await _httpClient
        .post(
          _endpoint(path),
          headers: {
            'authorization': 'Bearer $token',
            'content-type': 'application/json',
            'accept': 'application/json',
          },
          body: jsonEncode(body),
        )
        .timeout(requestTimeout);
    return response.statusCode;
  }

  void _emitDeadLetter({
    required String op,
    required String table,
    required String id,
    required int status,
    required String message,
  }) => _onDeadLetter?.call(
    DeadLetterWrite(
      op: op,
      table: table,
      id: id,
      status: status,
      message: message,
      recordedAt: _clock().toUtc(),
    ),
  );

  // Keeps `<uploadId>:<chunkIndex>:<sha256>` comfortably below the 128-char cap.
  static String _boundedUploadId(String clientId, String txKey) => sha256
      .convert(utf8.encode('$clientId:$txKey'))
      .toString()
      .substring(0, 32);

  /// Closes the owned HTTP client, if one was created internally.
  void close() {
    if (_ownsClient) _httpClient.close();
  }
}
