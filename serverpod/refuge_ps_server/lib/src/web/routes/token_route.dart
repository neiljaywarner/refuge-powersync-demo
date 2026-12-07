import 'dart:convert';

import 'package:refuge_ps_server/src/auth/firebase_id_token.dart';
import 'package:refuge_ps_server/src/auth/token_endpoint.dart';
import 'package:serverpod/serverpod.dart';

/// `POST /api/auth/token` on the web server.
class TokenRoute extends Route {
  TokenRoute({
    required this.projectId,
    required this.jwtKeyB64Url,
    required this.loadCertificates,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       super(methods: const {Method.post});

  final String projectId;
  final String jwtKeyB64Url;
  final Future<Map<String, String>> Function() loadCertificates;
  final DateTime Function() _clock;
  Map<String, String>? _certificates;

  @override
  Future<Result> handleCall(Session session, Request request) async {
    final certificates = _certificates ??= await loadCertificates();
    final result = issuePowerSyncToken(
      rawBody: await request.readAsString(),
      verifier: FirebaseIdTokenVerifier(
        projectId: projectId,
        certificates: certificates,
        clock: _clock,
      ),
      jwtKeyB64Url: jwtKeyB64Url,
      now: _clock(),
    );
    return Response(
      result.status,
      body: Body.fromString(jsonEncode(result.body), mimeType: MimeType.json),
    );
  }
}
