import 'dart:convert';

import 'package:refuge_ps_server/src/auth/demo_token.dart';
import 'package:serverpod/serverpod.dart';

/// `POST /api/auth/demo-token` on the web server.
///
/// Pre-prod only: answers 404 unless [enabled]. The request carries no
/// credential and the body is ignored. Other methods get 405, as on
/// `POST /api/auth/token`.
class DemoTokenRoute extends Route {
  /// Creates the route.
  DemoTokenRoute({
    required this.enabled,
    required this.jwtKeyB64Url,
    this.clock,
  }) : super(methods: const {.post});

  /// Whether `ALLOW_PREPROD_DEMO=true` was set when the server started.
  final bool enabled;

  /// `PS_JWK_K` key material, the same key `POST /api/auth/token` signs with.
  final String jwtKeyB64Url;

  /// Clock for `iat` and `exp`. Defaults to the current time.
  final DateTime Function()? clock;

  @override
  Future<Result> handleCall(Session session, Request request) async {
    final result = issuePreProdDemoToken(
      enabled: enabled,
      jwtKeyB64Url: jwtKeyB64Url,
      now: clock?.call(),
    );
    return Response(
      result.status,
      body: Body.fromString(jsonEncode(result.body), mimeType: MimeType.json),
    );
  }
}
