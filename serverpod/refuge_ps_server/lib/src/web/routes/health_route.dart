import 'dart:convert';

import 'package:serverpod/serverpod.dart';

/// `GET /healthz` for shared contract parity. Does not touch the database.
class HealthRoute extends Route {
  /// Creates the health check route.
  HealthRoute() : super(methods: const {.get});

  @override
  Future<Result> handleCall(Session session, Request request) async =>
      Response.ok(
        body: Body.fromString(
          jsonEncode({'status': 'ok'}),
          mimeType: MimeType.json,
        ),
      );
}
