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

/// A `POST /batch` stopped before later chunks were sent.
final class GatewayUploadException implements Exception {
  /// Creates a failure for HTTP [status].
  const GatewayUploadException(this.status);

  /// Status from the chunk that failed.
  final int status;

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
/// Each chunk is named `[uploadId]`, its index, and a hash of that chunk's
/// operations. An identical retry reuses those ids. A correction that changes
/// a chunk, including a chunk boundary, gets a new id, so a completed chunk
/// is not returned in place of the correction. An upload that needs more than
/// one request must pass [uploadId]. A single request may omit it, and the
/// server then hashes the caller and the operations.
List<Map<String, Object?>> planGatewayBatches(
  Iterable<GatewayWrite> writes, {
  String? uploadId,
}) {
  _requireUploadId(uploadId);
  final chunks = _chunkWrites(writes, uploadId: uploadId);
  if (chunks.length > 1 && uploadId == null) {
    throw ArgumentError.value(
      uploadId,
      'uploadId',
      'is required when an upload needs more than one request',
    );
  }
  _requireChunkIds(uploadId, chunks);
  return [
    for (var index = 0; index < chunks.length; index++)
      _batchBody(
        chunks[index],
        uploadId: _chunkUploadId(uploadId, index, chunks[index]),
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
      utf8.encode(jsonEncode([for (final write in writes) write.crudItem])),
    )
    .toString();

/// Server limit for one `uploadId`, including the chunk suffix.
const _uploadIdMax = 128;

void _requireChunkIds(String? uploadId, List<List<GatewayWrite>> chunks) {
  if (uploadId == null) return;
  for (var index = 0; index < chunks.length; index++) {
    final id = _chunkUploadId(uploadId, index, chunks[index]);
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
}) {
  final batches = <List<GatewayWrite>>[];
  final current = <GatewayWrite>[];
  for (final write in writes) {
    final next = [...current, write];
    final tooWide = next.length > gatewayBatchLimit;
    final tooBig =
        _batchBytes(
          next,
          uploadId: _chunkUploadId(uploadId, batches.length, next),
        ) >
        gatewayBatchMaxBytes;
    if (!tooWide && !tooBig) {
      current.add(write);
      continue;
    }
    final aloneIndex = current.isEmpty ? batches.length : batches.length + 1;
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
/// [postGatewayBatches] has no resume point, so that retry sends every chunk
/// again. The same bytes reuse each chunk id, so the server returns the saved
/// result and a newer title stays. A correction that changes a chunk's
/// operations gets a new id and is applied. A later upload passes a new
/// [uploadId].
/// An empty [writes] list posts nothing.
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
}) async {
  final planned = writes.toList();
  if (planned.isEmpty) return;
  final chunks = planGatewayBatches(planned, uploadId: uploadId);
  for (final body in chunks) {
    final status = await post(httpMethod: 'POST', path: '/batch', body: body);
    if (status != 200) throw GatewayUploadException(status);
  }
}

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
