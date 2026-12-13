import 'dart:convert';
import 'dart:io';

import 'package:refuge_ps_server/src/crud/crud_gateway.dart';
import 'package:refuge_ps_server/src/crud/powersync_bearer.dart';
import 'package:serverpod/serverpod.dart';

/// `PUT`, `PATCH`, and `DELETE` `/api/crud/:table/:id` on the web server.
class CrudRoute extends Route {
  /// Creates the CRUD route.
  ///
  /// [verifier] defaults to a standalone HS256 check of `PS_JWK_K`.
  CrudRoute({
    required this.jwtKeyB64Url,
    this.database,
    CrudDatabaseTarget? databaseTarget,
    this.verifier = const Hs256PowerSyncBearer(),
    DateTime Function()? clock,
  }) : databaseTarget =
           databaseTarget ?? crudDatabaseTarget(Platform.environment),
       _clock = clock ?? DateTime.now,
       super(methods: const {.put, .patch, .delete});

  /// Base64url HMAC key, the same value as `PS_JWK_K`.
  final String jwtKeyB64Url;

  /// Injected executor. When null, writes use [databaseTarget].
  final CrudSql? database;

  /// Publication database CRUD writes. This is not the scaffold database.
  final CrudDatabaseTarget databaseTarget;

  /// Token check. Token mint can replace this without editing the route file.
  final PowerSyncBearerVerifier verifier;

  final DateTime Function() _clock;

  @override
  Future<Result> handleCall(Session session, Request request) async {
    final table = request.rawPathParameters[#table] ?? '';
    final id = request.rawPathParameters[#id] ?? '';
    final result = await receiveCrud(
      database: database ?? await connectCrudDatabase(databaseTarget),
      method: request.method.value,
      path: '/api/crud/$table/$id',
      authorization: request.headers.authorization?.headerValue,
      readBody: () => readCrudBody(
        request.read(maxLength: crudMaxBodyBytes),
      ),
      jwtKeyB64Url: jwtKeyB64Url,
      verifier: verifier,
      now: _clock(),
    );
    return Response(
      result.status,
      body: Body.fromString(jsonEncode(result.body), mimeType: MimeType.json),
    );
  }
}
