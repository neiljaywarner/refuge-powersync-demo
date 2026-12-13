import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../features/feature_config.dart';

/// One local PowerSync op, posted as a single-item `POST /batch`.
class GatewayWrite {
  /// Creates a write. [opData] is deep-copied so a later change to the
  /// caller's maps or lists cannot resize a chunk that was already planned.
  GatewayWrite({
    required this.op,
    required this.table,
    required this.id,
    Map<String, Object?>? opData,
  }) : opData = _snapshot(opData);

  /// `PUT`, `PATCH`, or `DELETE`.
  final String op;

  /// Allowlisted table.
  final String table;

  /// Row id. Sent as JSON, not as a path segment.
  final String id;

  /// Column values for `PUT` or `PATCH`. Null for `DELETE`.
  final Map<String, Object?>? opData;

  /// CRUD verb. The local inspector records this. HTTP uploads use [httpMethod].
  String get method => op;

  /// Uploads are one `POST`.
  String get httpMethod => 'POST';

  /// Batch upload path.
  String get path => '/batch';

  /// `{"crud": [ ... ]}` body for this one operation.
  Map<String, Object?> get body => {
    'crud': [crudItem],
  };

  /// One item of a `crud` array.
  Map<String, Object?> get crudItem => {
    'op': op,
    'table': table,
    'id': id,
    if (opData != null) 'opData': opData,
  };
}

/// Maps a local PowerSync op onto `POST /batch`.
///
/// Tables that the active [config] does not sync are refused.
GatewayWrite planGatewayWrite({
  required String op,
  required String table,
  required String id,
  Map<String, Object?>? opData,
  required FeatureConfig config,
}) {
  if (!config.syncTables.contains(table)) {
    throw StateError('$table is not enabled');
  }
  if (id.isEmpty) {
    throw ArgumentError.value(id, 'id', 'Row id must not be empty');
  }
  return switch (op.trim().toUpperCase()) {
    'DELETE' => GatewayWrite(op: 'DELETE', table: table, id: id),
    'PUT' => GatewayWrite(
      op: 'PUT',
      table: table,
      id: id,
      opData: opData ?? const {},
    ),
    'PATCH' => GatewayWrite(
      op: 'PATCH',
      table: table,
      id: id,
      opData: opData ?? const {},
    ),
    _ => throw ArgumentError.value(op, 'op', 'Unsupported CRUD op'),
  };
}

/// Most operations one `POST /batch` accepts. Matches the server limit.
const gatewayBatchLimit = 50;

/// Largest JSON body one `POST /batch` accepts. Matches the server limit.
const gatewayBatchMaxBytes = 64 * 1024;

/// One chunk whose body must be posted again unchanged.
///
/// [writes] are the operations in [body]. A later conclusive rejection can
/// replan those writes. A confirmed chunk leaves [writes] empty.
final class GatewayChunk {
  /// Creates a replay chunk.
  const GatewayChunk({required this.body, this.writes = const []});

  /// The exact `POST /batch` body, including its upload id.
  final Map<String, Object?> body;

  /// Operations in [body]. Empty when the chunk already returned 200.
  final List<GatewayWrite> writes;
}

/// A `POST /batch` stopped before every chunk was confirmed.
///
/// [confirmed] returned 200. [uncertain] were sent, but a 5xx status, a
/// transport error, or an auth failure is not proof they were rolled back.
/// Replay those bodies unchanged. [pending] may be replanned only when
/// [mayCorrect] is true: the server conclusively rejected that chunk (400,
/// 403, 409, 413, or 422). [unsent] were never posted. Pass
/// `replayUncertainFirst: !mayCorrect` on the next call so a correction is
/// posted before any uncertain chunk that follows it, and [unsent] stays last.
final class GatewayUploadException implements Exception {
  /// Creates a failure for HTTP [status].
  const GatewayUploadException(
    this.status, {
    this.confirmed = const [],
    this.uncertain = const [],
    this.pending = const [],
    this.unsent = const [],
    this.mayCorrect = false,
    this.cause,
  });

  /// Status from the chunk that failed. `0` means [post] threw.
  final int status;

  /// Bodies that returned 200, in order.
  final List<Map<String, Object?>> confirmed;

  /// Bodies to replay unchanged. Their outcome is still unknown.
  final List<GatewayChunk> uncertain;

  /// Writes to replan when [mayCorrect] is true. This is the rejected chunk
  /// when an uncertain body is later rejected, and it is posted before
  /// [uncertain] on the next call.
  final List<GatewayWrite> pending;

  /// Writes that were never sent. Posted after confirmed, uncertain, and
  /// [pending].
  final List<GatewayWrite> unsent;

  /// True when the server conclusively rejected the chunk.
  final bool mayCorrect;

  /// Transport failure from the post, when [status] is `0`.
  final Object? cause;

  @override
  String toString() => 'GatewayUploadException: $status';
}

/// Joins planned writes into one `POST /batch` body.
///
/// Throws [ArgumentError] when [writes] is empty or needs more than one
/// request. Use [postGatewayBatches] for a longer list. [uploadId] names this
/// attempt. A retry passes the same value. An empty list is not a body
/// `POST /batch` accepts.
Map<String, Object?> planGatewayBatch(
  Iterable<GatewayWrite> writes, {
  String? uploadId,
}) {
  final planned = writes.toList();
  if (planned.isEmpty) {
    throw ArgumentError.value(
      writes,
      'writes',
      'at least one operation is required',
    );
  }
  final batches = planGatewayBatches(planned, uploadId: uploadId);
  if (batches.length != 1) {
    throw ArgumentError('writes exceed one POST /batch');
  }
  return batches.single;
}

/// Splits [writes] into `POST /batch` bodies of at most [gatewayBatchLimit]
/// operations and [gatewayBatchMaxBytes] UTF-8 bytes.
///
/// Each new chunk is named `[uploadId]`, its index, and a hash of that
/// chunk's operations. [committed] bodies are kept first, with their original
/// ids. [writes] is only the rejected chunk and the unsent suffix, so a
/// correction cannot give a completed chunk a new receipt. An identical
/// retry of [writes] reuses the new ids. An upload that needs more than one
/// request must pass [uploadId]. A single request may omit it, and the
/// server then hashes the caller and the operations.
List<Map<String, Object?>> planGatewayBatches(
  Iterable<GatewayWrite> writes, {
  String? uploadId,
  List<Map<String, Object?>> committed = const [],
}) {
  _requireUploadId(uploadId);
  final start = committed.length;
  final chunks = _chunkWrites(writes, uploadId: uploadId, startIndex: start);
  if (start + chunks.length > 1 && uploadId == null) {
    throw ArgumentError.value(
      uploadId,
      'uploadId',
      'is required when an upload needs more than one request',
    );
  }
  _requireChunkIds(uploadId, chunks, startIndex: start);
  return [
    ...committed,
    for (var index = 0; index < chunks.length; index++)
      _batchBody(
        chunks[index],
        uploadId: _chunkUploadId(uploadId, start + index, chunks[index]),
      ),
  ];
}

void _requireUploadId(String? uploadId) {
  if (uploadId != null && uploadId.isEmpty) {
    throw ArgumentError.value(uploadId, 'uploadId', 'must not be empty');
  }
}

String? _chunkUploadId(
  String? uploadId,
  int index,
  List<GatewayWrite> writes,
) => uploadId == null ? null : '$uploadId:$index:${_chunkFingerprint(writes)}';

String _chunkFingerprint(List<GatewayWrite> writes) => sha256
    .convert(
      utf8.encode(
        jsonEncode(
          _canonicalJson([for (final write in writes) write.crudItem]),
        ),
      ),
    )
    .toString();

/// Map keys are sorted so object order does not change the id. Lists stay
/// in order, including the order of operations.
Object? _canonicalJson(Object? value) {
  if (value is Map) {
    final keys = [for (final key in value.keys) '$key']..sort();
    return {for (final key in keys) key: _canonicalJson(value[key])};
  }
  if (value is List) {
    return [for (final item in value) _canonicalJson(item)];
  }
  return value;
}

/// Server limit for one `uploadId`, including the chunk suffix.
const _uploadIdMax = 128;

void _requireChunkIds(
  String? uploadId,
  List<List<GatewayWrite>> chunks, {
  int startIndex = 0,
}) {
  if (uploadId == null) return;
  for (var index = 0; index < chunks.length; index++) {
    final id = _chunkUploadId(uploadId, startIndex + index, chunks[index]);
    if (id != null && id.length > _uploadIdMax) {
      throw ArgumentError.value(
        uploadId,
        'uploadId',
        'is too long once the chunk suffix is added',
      );
    }
  }
}

List<List<GatewayWrite>> _chunkWrites(
  Iterable<GatewayWrite> writes, {
  String? uploadId,
  int startIndex = 0,
}) {
  final batches = <List<GatewayWrite>>[];
  final current = <GatewayWrite>[];
  for (final write in writes) {
    final next = [...current, write];
    final tooWide = next.length > gatewayBatchLimit;
    final tooBig =
        _batchBytes(
          next,
          uploadId: _chunkUploadId(uploadId, startIndex + batches.length, next),
        ) >
        gatewayBatchMaxBytes;
    if (!tooWide && !tooBig) {
      current.add(write);
      continue;
    }
    final aloneIndex =
        startIndex + (current.isEmpty ? batches.length : batches.length + 1);
    if (current.isEmpty ||
        _batchBytes([
              write,
            ], uploadId: _chunkUploadId(uploadId, aloneIndex, [write])) >
            gatewayBatchMaxBytes) {
      throw ArgumentError.value(
        write.id,
        'writes',
        'operation exceeds the batch body limit',
      );
    }
    batches.add([...current]);
    current
      ..clear()
      ..add(write);
  }
  if (current.isNotEmpty) batches.add([...current]);
  return batches;
}

/// Posts each chunk with [GatewayWrite.httpMethod] and [GatewayWrite.path].
///
/// This repo has no PowerSync `uploadData` connector. The demo session only
/// records [GatewayWrite.method] locally, and `tool/verify_powersync.dart`
/// still calls per-row `/api/crud/{table}/{id}`. A connector should pass
/// [uploadId] and reuse it when the response is lost. A PowerSync transaction
/// id is a local counter. It repeats on another device and after a database
/// reset, so use an id that includes the local database identity, or store a
/// unique id with the queued work. The server namespaces that id by the
/// authenticated user. These tables have no tenant id.
///
/// A non-200 response throws [GatewayUploadException]. Pass [confirmed],
/// [uncertain], and [unsent] back unchanged. Pass [pending] as [writes], and
/// set [replayUncertainFirst] to `!mayCorrect`. A 401 or a transport error
/// leaves an uncertain chunk uncertain. A conclusive rejection exposes that
/// chunk's writes and keeps the confirmed prefix. Replanning a confirmed
/// chunk would mint a new id and could overwrite a newer edit.
/// An empty [writes] list posts nothing when [confirmed] and [uncertain] are
/// also empty.
///
/// Omitting [uploadId] is only valid for one request. The server then hashes
/// the caller and the operations. A later identical body is the same upload:
/// it does not restore the original title, and it does not replace a newer
/// one. An upload split across requests must pass [uploadId] so each chunk,
/// including a repeated body, has its own receipt.
Future<void> postGatewayBatches({
  required Iterable<GatewayWrite> writes,
  required Future<int> Function({
    required String httpMethod,
    required String path,
    required Map<String, Object?> body,
  })
  post,
  String? uploadId,
  List<Map<String, Object?>> confirmed = const [],
  List<GatewayChunk> uncertain = const [],
  List<GatewayWrite> unsent = const [],
  bool replayUncertainFirst = true,
}) async {
  final pending = writes.toList();
  final rest = unsent.toList();
  if (pending.isEmpty &&
      rest.isEmpty &&
      confirmed.isEmpty &&
      uncertain.isEmpty) {
    return;
  }
  final accepted = await _replayConfirmed(
    post,
    confirmed: confirmed,
    uncertain: uncertain,
    pending: pending,
    unsent: rest,
  );
  if (replayUncertainFirst) {
    await _replayUncertain(
      post,
      accepted: accepted,
      uncertain: uncertain,
      pending: pending,
      unsent: rest,
    );
    await _postFresh(
      post,
      uploadId: uploadId,
      accepted: accepted,
      pending: pending,
      start: accepted.length,
    );
  } else {
    await _postFresh(
      post,
      uploadId: uploadId,
      accepted: accepted,
      pending: pending,
      start: accepted.length,
      trailing: uncertain,
      unsent: rest,
    );
    await _replayUncertain(
      post,
      accepted: accepted,
      uncertain: uncertain,
      pending: const [],
      unsent: rest,
    );
  }
  await _postFresh(
    post,
    uploadId: uploadId,
    accepted: accepted,
    pending: rest,
    start: accepted.length,
  );
}

Future<List<Map<String, Object?>>> _replayConfirmed(
  Future<int> Function({
    required String httpMethod,
    required String path,
    required Map<String, Object?> body,
  })
  post, {
  required List<Map<String, Object?>> confirmed,
  required List<GatewayChunk> uncertain,
  required List<GatewayWrite> pending,
  required List<GatewayWrite> unsent,
}) async {
  final accepted = <Map<String, Object?>>[];
  for (final body in confirmed) {
    final int status;
    try {
      status = await _postChunk(post, body);
    } on Object catch (error) {
      throw GatewayUploadException(
        0,
        confirmed: confirmed,
        uncertain: uncertain,
        pending: pending,
        unsent: unsent,
        cause: error,
      );
    }
    if (status != 200) {
      throw GatewayUploadException(
        status,
        confirmed: confirmed,
        uncertain: uncertain,
        pending: pending,
        unsent: unsent,
      );
    }
    accepted.add(body);
  }
  return accepted;
}

Future<void> _replayUncertain(
  Future<int> Function({
    required String httpMethod,
    required String path,
    required Map<String, Object?> body,
  })
  post, {
  required List<Map<String, Object?>> accepted,
  required List<GatewayChunk> uncertain,
  required List<GatewayWrite> pending,
  required List<GatewayWrite> unsent,
}) async {
  for (var index = 0; index < uncertain.length; index++) {
    final chunk = uncertain[index];
    final int status;
    try {
      status = await _postChunk(post, chunk.body);
    } on Object catch (error) {
      throw GatewayUploadException(
        0,
        confirmed: accepted,
        uncertain: uncertain.skip(index).toList(),
        pending: pending,
        unsent: unsent,
        cause: error,
      );
    }
    if (status == 200) {
      accepted.add(chunk.body);
      continue;
    }
    final later = uncertain.skip(index + 1).toList();
    if (_conclusiveRejection(status)) {
      throw GatewayUploadException(
        status,
        confirmed: [...accepted],
        uncertain: later,
        pending: later.isEmpty ? [...chunk.writes, ...pending] : chunk.writes,
        unsent: later.isEmpty ? unsent : [...pending, ...unsent],
        mayCorrect: true,
      );
    }
    throw GatewayUploadException(
      status,
      confirmed: [...accepted],
      uncertain: uncertain.skip(index).toList(),
      pending: pending,
      unsent: unsent,
    );
  }
}

Future<void> _postFresh(
  Future<int> Function({
    required String httpMethod,
    required String path,
    required Map<String, Object?> body,
  })
  post, {
  required String? uploadId,
  required List<Map<String, Object?>> accepted,
  required List<GatewayWrite> pending,
  required int start,
  List<GatewayChunk> trailing = const [],
  List<GatewayWrite> unsent = const [],
}) async {
  if (pending.isEmpty) return;
  final groups = _chunkWrites(pending, uploadId: uploadId, startIndex: start);
  final planned = planGatewayBatches(
    pending,
    uploadId: uploadId,
    committed: accepted,
  );
  final fresh = planned.skip(accepted.length).toList();
  var offset = 0;
  for (var index = 0; index < groups.length; index++) {
    final group = groups[index];
    final body = fresh[index];
    final int status;
    try {
      status = await _postChunk(post, body);
    } on Object catch (error) {
      throw GatewayUploadException(
        0,
        confirmed: [...accepted],
        uncertain: [
          GatewayChunk(body: body, writes: group),
          ...trailing,
        ],
        unsent: [...pending.skip(offset + group.length), ...unsent],
        cause: error,
      );
    }
    if (status != 200) {
      final correct = _conclusiveRejection(status);
      throw GatewayUploadException(
        status,
        confirmed: [...accepted],
        uncertain: correct
            ? trailing
            : [GatewayChunk(body: body, writes: group), ...trailing],
        pending: correct ? group : const [],
        unsent: correct
            ? [...pending.skip(offset + group.length), ...unsent]
            : unsent,
        mayCorrect: correct,
      );
    }
    accepted.add(body);
    offset += group.length;
  }
}

Future<int> _postChunk(
  Future<int> Function({
    required String httpMethod,
    required String path,
    required Map<String, Object?> body,
  })
  post,
  Map<String, Object?> body,
) => post(httpMethod: 'POST', path: '/batch', body: body);

/// A response that will not change if the same body is sent again.
///
/// 401 and 408 are not in this set. An expired token or a timeout does not
/// prove the chunk was rolled back.
bool _conclusiveRejection(int status) =>
    status == 400 ||
    status == 403 ||
    status == 409 ||
    status == 413 ||
    status == 422;

Map<String, Object?> _batchBody(
  List<GatewayWrite> writes, {
  String? uploadId,
}) => {
  'uploadId': ?uploadId,
  'crud': [for (final write in writes) write.crudItem],
};

int _batchBytes(List<GatewayWrite> writes, {String? uploadId}) =>
    utf8.encode(jsonEncode(_batchBody(writes, uploadId: uploadId))).length;

Map<String, Object?>? _snapshot(Map<String, Object?>? value) =>
    value == null ? null : _snapshotMap(value);

Map<String, Object?> _snapshotMap(Map<dynamic, dynamic> value) =>
    Map<String, Object?>.unmodifiable({
      for (final entry in value.entries)
        '${entry.key}': _snapshotValue(entry.value),
    });

Object? _snapshotValue(Object? value) => switch (value) {
  Map() => _snapshotMap(value),
  List() => List<Object?>.unmodifiable([
    for (final item in value) _snapshotValue(item),
  ]),
  _ => value,
};
