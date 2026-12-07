import 'dart:convert';

import 'package:serverpod/serverpod.dart';

/// `GET /healthz` for the shared contract. It does not touch the database.
class HealthRoute extends Route {
  HealthRoute() : super(methods: const {Method.get});

  @override
  Future<Result> handleCall(Session session, Request request) async {
    return Response.ok(
      body: Body.fromString(
        jsonEncode({'status': 'ok'}),
        mimeType: MimeType.json,
      ),
    );
  }
}
