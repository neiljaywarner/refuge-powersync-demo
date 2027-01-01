import 'dart:convert';
import 'dart:io';

import 'package:refuge_ps_server/src/auth/demo_token.dart';
import 'package:refuge_ps_server/src/crud/crud_gateway.dart';
import 'package:refuge_ps_server/src/crud/powersync_bearer.dart';
import 'package:serverpod/serverpod.dart';

/// `POST /batch` on the web server.
class CrudRoute extends Route {
  /// Creates the batch upload route.
  ///
  /// [verifier] defaults to a standalone HS256 check of `PS_JWK_K`.
  CrudRoute({
    required this.jwtKeyB64Url,
    this.database,
    CrudDatabaseTarget? databaseTarget,
    this.verifier = const Hs256PowerSyncBearer(),
    DateTime Function()? clock,
    bool? demoWritesEnabled,
  }) : demoWritesEnabled =
           demoWritesEnabled ?? preProdDemoEnabled(Platform.environment[preProdDemoFlag]),
       databaseTarget = database == null
           ? databaseTarget ?? crudDatabaseTarget(Platform.environment)
           : databaseTarget,
       _clock = clock ?? DateTime.now,
       super(methods: const {.post});

  /// Base64url HMAC key, the same value as `PS_JWK_K`.
  final String jwtKeyB64Url;

  /// Injected executor. When null, writes use [databaseTarget].
  final CrudSql? database;

  /// Publication database CRUD writes. This is not the scaffold database.
  ///
  /// Null when [database] is injected, so constructing the route does not
  /// read `DATABASE_PASSWORD`.
  final CrudDatabaseTarget? databaseTarget;

  /// Token check. Token mint can replace this without editing the route file.
  final PowerSyncBearerVerifier verifier;

  final DateTime Function() _clock;

  /// Whether demo sessions may write their own Belong rows.
  ///
  /// Defaults to `ALLOW_PREPROD_DEMO=true` in the process environment, the
  /// same flag that enables `POST /api/auth/demo-token`.
  final bool demoWritesEnabled;

  @override
  Future<Result> handleCall(Session session, Request request) async {
    final executor = database;
    final target = databaseTarget;
    final result = await receiveBatch(
      database:
          executor ??
          await connectCrudDatabase(
            target ?? (throw StateError('DATABASE_PASSWORD is required')),
          ),
      authorization: request.headers.authorization?.headerValue,
      readBody: () => readCrudBody(
        request.read(maxLength: crudMaxBodyBytes),
      ),
      jwtKeyB64Url: jwtKeyB64Url,
      verifier: verifier,
      clock: _clock,
      demoWritesEnabled: demoWritesEnabled,
    );
    final challenge = crudAuthenticateHeader(result.status);
    return Response(
      result.status,
      body: Body.fromString(jsonEncode(result.body), mimeType: MimeType.json),
      headers: challenge == null
          ? null
          : Headers.fromMap({
              'www-authenticate': [challenge],
            }),
    );
  }
}

/// `WWW-Authenticate` for a 401. Other statuses do not challenge.
String? crudAuthenticateHeader(int status) => status == 401 ? 'Bearer' : null;
