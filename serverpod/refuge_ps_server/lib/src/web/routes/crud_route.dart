import 'dart:convert';

import 'package:refuge_ps_server/src/crud/crud_endpoint.dart';
import 'package:serverpod/serverpod.dart';

/// `PUT` and `DELETE` `/api/crud/:table/:id` on the web server.
class CrudRoute extends Route {
  CrudRoute({
    required this.jwtKeyB64Url,
    this.store,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       super(methods: const {Method.put, Method.delete});

  final String jwtKeyB64Url;
  final MemoryCrudStore? store;
  final DateTime Function() _clock;
  final MemoryCrudStore _ownedStore = MemoryCrudStore();

  @override
  Future<Result> handleCall(Session session, Request request) async {
    final table = request.rawPathParameters[#table];
    final id = request.rawPathParameters[#id];
    final method = request.method == Method.delete ? 'DELETE' : 'PUT';
    final result = handleCrud(
      method: method,
      path: '/api/crud/$table/$id',
      authorization: request.headers.authorization?.headerValue,
      rawBody: await request.readAsString(),
      store: store ?? _ownedStore,
      jwtKeyB64Url: jwtKeyB64Url,
      now: _clock(),
    );
    return Response(
      result.status,
      body: Body.fromString(jsonEncode(result.body), mimeType: MimeType.json),
    );
  }
}
