import 'dart:convert';

import 'package:refuge_ps_server/src/auth/firebase_id_token.dart';
import 'package:refuge_ps_server/src/auth/powersync_token.dart';
import 'package:serverpod/serverpod.dart';

/// Exchanges a Firebase ID token for a PowerSync JWT.
///
/// A body without a string `firebaseIdToken` is rejected before any
/// certificate load. A successful document is cached until
/// [SecureTokenCertificates.expiresAt]. An unknown `kid` reloads once;
/// other rejections do not.
class PowerSyncTokenExchange {
  /// Creates an exchange. [clock] defaults to the current time.
  PowerSyncTokenExchange({
    required this.projectId,
    required this.jwtKeyB64Url,
    required this.loadCertificates,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// `FIREBASE_PROJECT_ID`.
  final String projectId;

  /// `PS_JWK_K` key material.
  final String jwtKeyB64Url;

  /// Supplies certificates. Production fetches Google's document.
  final Future<SecureTokenCertificates> Function() loadCertificates;

  final DateTime Function() _clock;
  SecureTokenCertificates? _cached;
  bool _refreshedUnknownKid = false;

  /// Returns the HTTP result. Does not log the body.
  Future<TokenHttpResult> exchange(String rawBody) async {
    if (firebaseIdTokenField(rawBody) == null) {
      return const TokenHttpResult(400, {
        'error': 'firebaseIdToken is required',
      });
    }
    try {
      final certificates = await _load(refresh: false);
      final result = _issue(rawBody, certificates.byKid);
      if (!_unknownKey(result) || _refreshedUnknownKid) return result;
      final refreshed = await _load(refresh: true);
      _refreshedUnknownKid = true;
      return _issue(rawBody, refreshed.byKid);
    } on CertificateFetchException {
      return const TokenHttpResult(503, {'error': 'certificate fetch failed'});
    }
  }

  Future<SecureTokenCertificates> _load({required bool refresh}) async {
    final cached = _cached;
    if (!refresh &&
        cached != null &&
        _clock().toUtc().isBefore(cached.expiresAt)) {
      return cached;
    }
    final loaded = await loadCertificates();
    _cached = loaded;
    if (!refresh) _refreshedUnknownKid = false;
    return loaded;
  }

  TokenHttpResult _issue(String rawBody, Map<String, String> certificates) =>
      issuePowerSyncToken(
        rawBody: rawBody,
        verifier: FirebaseIdTokenVerifier(
          projectId: projectId,
          certificates: certificates,
          clock: _clock,
        ),
        jwtKeyB64Url: jwtKeyB64Url,
        now: _clock(),
      );

  bool _unknownKey(TokenHttpResult result) =>
      result.status == 401 && result.body['error'] == 'unknownKey';
}

/// `POST /api/auth/token` on the web server.
class TokenRoute extends Route {
  /// Creates the route.
  TokenRoute({
    required String projectId,
    required String jwtKeyB64Url,
    required Future<SecureTokenCertificates> Function() loadCertificates,
    DateTime Function()? clock,
  }) : _exchange = PowerSyncTokenExchange(
         projectId: projectId,
         jwtKeyB64Url: jwtKeyB64Url,
         loadCertificates: loadCertificates,
         clock: clock,
       ),
       super(methods: const {.post});

  final PowerSyncTokenExchange _exchange;

  @override
  Future<Result> handleCall(Session session, Request request) async {
    final result = await _exchange.exchange(await request.readAsString());
    return _json(result.status, result.body);
  }
}

Response _json(int status, Map<String, Object?> body) => Response(
  status,
  body: Body.fromString(jsonEncode(body), mimeType: MimeType.json),
);
