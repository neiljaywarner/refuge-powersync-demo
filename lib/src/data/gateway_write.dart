import 'dart:convert';

import '../features/feature_config.dart';

/// One local PowerSync op, posted as a single-item `POST /batch`.
class GatewayWrite {
  /// Creates a write.
  const GatewayWrite({
    required this.op,
    required this.table,
    required this.id,
    this.opData,
  });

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
/// Throws [ArgumentError] when [writes] need more than one request. Use
/// [postGatewayBatches] for that input. [uploadId] is the caller's name for
/// this attempt. A retry passes the same value.
Map<String, Object?> planGatewayBatch(
  Iterable<GatewayWrite> writes, {
  String? uploadId,
}) {
  final planned = writes.toList();
  if (planned.isEmpty) return {'crud': <Object?>[]};
  final batches = planGatewayBatches(planned, uploadId: uploadId);
  if (batches.length != 1) {
    throw ArgumentError('writes exceed one POST /batch');
  }
  return batches.single;
}

/// Splits [writes] into `POST /batch` bodies of at most [gatewayBatchLimit]
/// operations and [gatewayBatchMaxBytes] UTF-8 bytes.
///
/// Each chunk is named `[uploadId]` plus its index when [uploadId] is set, so
/// a retry of this attempt names the same chunks. Omit it and the server
/// hashes the operations instead.
List<Map<String, Object?>> planGatewayBatches(
  Iterable<GatewayWrite> writes, {
  String? uploadId,
}) {
  _requireUploadId(uploadId);
  final chunks = _chunkWrites(writes, uploadId: uploadId);
  return [
    for (var index = 0; index < chunks.length; index++)
      _batchBody(chunks[index], uploadId: _chunkUploadId(uploadId, index)),
  ];
}

void _requireUploadId(String? uploadId) {
  if (uploadId != null && uploadId.isEmpty) {
    throw ArgumentError.value(uploadId, 'uploadId', 'must not be empty');
  }
}

String? _chunkUploadId(String? uploadId, int index) =>
    uploadId == null ? null : '$uploadId:$index';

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
        _batchBytes(next, uploadId: _chunkUploadId(uploadId, batches.length)) >
        gatewayBatchMaxBytes;
    if (!tooWide && !tooBig) {
      current.add(write);
      continue;
    }
    final aloneIndex = current.isEmpty ? batches.length : batches.length + 1;
    if (current.isEmpty ||
        _batchBytes([write], uploadId: _chunkUploadId(uploadId, aloneIndex)) >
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
/// still calls per-row `/api/crud/{table}/{id}`. A future connector should
/// pass the PowerSync transaction id as [uploadId] and reuse it when the
/// response is lost. [postGatewayBatches] has no resume point, so that retry
/// sends every chunk again. The same [uploadId] makes the server return each
/// chunk's saved result, and a newer title stays. A later transaction passes
/// a new [uploadId], so the same operations run again after the data changes.
///
/// Omitting [uploadId] asks the server to hash the caller and the operations.
/// A later identical body is then the same upload: it does not restore the
/// original title, and it does not replace a newer one.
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
  final chunks = planGatewayBatches(writes, uploadId: uploadId);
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
