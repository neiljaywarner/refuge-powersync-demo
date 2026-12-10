import '../features/feature_config.dart';

/// One CRUD call the local queue should send to the Dart gateway.
class GatewayWrite {
  /// Creates a write.
  const GatewayWrite({required this.method, required this.path, this.body});

  /// `PUT`, `PATCH`, or `DELETE`.
  final String method;

  /// Path under the gateway, including the table and encoded id.
  final String path;

  /// JSON body for `PUT` or `PATCH`. Null for `DELETE`.
  final Map<String, Object?>? body;
}

/// Maps a local PowerSync op onto the gateway.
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
  final path = '/api/crud/$table/${Uri.encodeComponent(id)}';
  return switch (op.trim().toUpperCase()) {
    'DELETE' => GatewayWrite(method: 'DELETE', path: path),
    'PUT' => GatewayWrite(
      method: 'PUT',
      path: path,
      body: {...?opData, 'id': id},
    ),
    'PATCH' => GatewayWrite(
      method: 'PATCH',
      path: path,
      body: {...?opData, 'id': id},
    ),
    _ => throw ArgumentError.value(op, 'op', 'Unsupported CRUD op'),
  };
}
