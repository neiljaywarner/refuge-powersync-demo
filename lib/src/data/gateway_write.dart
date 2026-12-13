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
/// [postGatewayBatches] for that input.
Map<String, Object?> planGatewayBatch(Iterable<GatewayWrite> writes) {
  final planned = writes.toList();
  if (planned.isEmpty) return {'crud': <Object?>[]};
  final batches = planGatewayBatches(planned);
  if (batches.length != 1) {
    throw ArgumentError('writes exceed one POST /batch');
  }
  return batches.single;
}

/// Splits [writes] into `POST /batch` bodies of at most [gatewayBatchLimit]
/// operations and [gatewayBatchMaxBytes] UTF-8 bytes.
List<Map<String, Object?>> planGatewayBatches(Iterable<GatewayWrite> writes) =>
    [for (final chunk in _chunkWrites(writes)) _batchBody(chunk)];

List<List<GatewayWrite>> _chunkWrites(Iterable<GatewayWrite> writes) {
  final batches = <List<GatewayWrite>>[];
  final current = <GatewayWrite>[];
  for (final write in writes) {
    final next = [...current, write];
    final tooWide = next.length > gatewayBatchLimit;
    final tooBig = _batchBytes(next) > gatewayBatchMaxBytes;
    if (!tooWide && !tooBig) {
      current.add(write);
      continue;
    }
    if (current.isEmpty || _batchBytes([write]) > gatewayBatchMaxBytes) {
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
/// PowerSync keeps the client transaction until the upload finishes, and
/// retries that whole transaction when the response is lost. These chunks
/// have no resume point, so the next attempt sends every chunk again. The
/// server stores each completed batch and returns that saved result, so the
/// resent chunk does not replace a newer row.
Future<void> postGatewayBatches({
  required Iterable<GatewayWrite> writes,
  required Future<int> Function({
    required String httpMethod,
    required String path,
    required Map<String, Object?> body,
  })
  post,
}) async {
  for (final chunk in _chunkWrites(writes)) {
    final status = await post(
      httpMethod: chunk.first.httpMethod,
      path: chunk.first.path,
      body: _batchBody(chunk),
    );
    if (status != 200) throw GatewayUploadException(status);
  }
}

Map<String, Object?> _batchBody(List<GatewayWrite> writes) => {
  'crud': [for (final write in writes) write.crudItem],
};

int _batchBytes(List<GatewayWrite> writes) =>
    utf8.encode(jsonEncode(_batchBody(writes))).length;
