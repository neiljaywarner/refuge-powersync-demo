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

  /// CRUD verb. The local inspector records this, not the HTTP method.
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

/// Joins planned writes into one `POST /batch` body.
Map<String, Object?> planGatewayBatch(Iterable<GatewayWrite> writes) => {
  'crud': [for (final write in writes) write.crudItem],
};
