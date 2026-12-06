import '../features/feature_config.dart';

/// One CRUD call the local queue should send to the Dart gateway.
class GatewayWrite {
  /// Creates a write.
  const GatewayWrite({required this.method, required this.path, this.body});

  /// `PUT` or `DELETE`.
  final String method;

  /// Path under the gateway, including the table and id.
  final String path;

  /// JSON body for a put. Null for a delete.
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
  final path = '/api/crud/$table/$id';
  if (op == 'DELETE') {
    return GatewayWrite(method: 'DELETE', path: path);
  }
  return GatewayWrite(method: 'PUT', path: path, body: {...?opData, 'id': id});
}
