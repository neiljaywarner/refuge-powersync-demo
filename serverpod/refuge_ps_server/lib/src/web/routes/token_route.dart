import 'dart:convert';

import 'package:refuge_ps_server/src/auth/firebase_id_token.dart';
import 'package:refuge_ps_server/src/auth/powersync_token.dart';
import 'package:serverpod/serverpod.dart';

/// `POST /api/auth/token` on the web server.
class TokenRoute extends Route {
  /// Creates the route. [loadCertificates] is not called by unit tests.
  TokenRoute({
    required this.projectId,
    required this.jwtKeyB64Url,
    required this.loadCertificates,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       super(methods: const {.post});

  /// `FIREBASE_PROJECT_ID`.
  final String projectId;

  /// `PS_JWK_K` key material.
  final String jwtKeyB64Url;

  /// Supplies `kid` to certificate PEM. Production fetches Google's document.
  final Future<Map<String, String>> Function() loadCertificates;

  final DateTime Function() _clock;
  Map<String, String>? _certificates;

  @override
  Future<Result> handleCall(Session session, Request request) async {
    final rawBody = await request.readAsString();
    final Map<String, String> certificates;
    try {
      certificates = _certificates ??= await loadCertificates();
    } on CertificateFetchException {
      return _json(503, const {'error': 'certificate fetch failed'});
    }
    final result = issuePowerSyncToken(
      rawBody: rawBody,
      verifier: FirebaseIdTokenVerifier(
        projectId: projectId,
        certificates: certificates,
        clock: _clock,
      ),
      jwtKeyB64Url: jwtKeyB64Url,
      now: _clock(),
    );
    return _json(result.status, result.body);
  }
}

Response _json(int status, Map<String, Object?> body) => Response(
  status,
  body: Body.fromString(jsonEncode(body), mimeType: MimeType.json),
);
