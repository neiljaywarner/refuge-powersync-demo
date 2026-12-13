import 'dart:convert';

import 'package:refuge_ps_server/src/auth/firebase_id_token.dart';
import 'package:refuge_ps_server/src/auth/powersync_token.dart';
import 'package:serverpod/serverpod.dart';

/// Unauthenticated token bodies larger than this are rejected.
const tokenRequestMaxBytes = 16 * 1024;

/// An unknown `kid` may reload certificates at most once per this interval.
const unknownKidRefreshCooldown = Duration(seconds: 30);

/// Exchanges a Firebase ID token for a PowerSync JWT.
///
/// A body without a string `firebaseIdToken` is rejected before any
/// certificate load. A successful document is cached until
/// [SecureTokenCertificates.expiresAt]. Concurrent exchanges share one
/// in-flight load. An unknown `kid` reloads at most once per
/// [unknownKidRefreshCooldown], measured after a successful reload. A
/// request that arrives during the reload waits for it. A request that
/// captured an older set retries the published set before the cooldown.
/// A failed reload does not start the cooldown. A failed optional refresh
/// falls back to a cache that is still fresh and verifies the waiting token.
/// A successful refresh replaces that cache, so a removed key stays rejected.
/// Other rejections do not reload.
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
  Future<SecureTokenCertificates>? _loading;
  DateTime? _unknownKidRefreshAt;

  /// Reads at most [tokenRequestMaxBytes], then [exchange].
  ///
  /// A known length over the cap fails before the bytes are pulled. A
  /// chunked body stops once the running total passes the cap.
  Future<TokenHttpResult> exchangeBody(Body body) async {
    final String rawBody;
    try {
      rawBody = await utf8.decodeStream(
        body.read(maxLength: tokenRequestMaxBytes),
      );
    } on MaxBodySizeExceeded {
      return const TokenHttpResult(413, {'error': 'payload too large'});
    } on FormatException {
      return const TokenHttpResult(400, {'error': 'request body is not utf-8'});
    }
    return exchange(rawBody);
  }

  /// Returns the HTTP result. Does not log the body.
  Future<TokenHttpResult> exchange(String rawBody) async {
    if (firebaseIdTokenField(rawBody) == null) {
      return const TokenHttpResult(400, {
        'error': 'firebaseIdToken is required',
      });
    }
    if (projectId.trim().isEmpty) {
      return const TokenHttpResult(500, {'error': 'token mint unavailable'});
    }
    try {
      final loaded = await _load(refresh: false);
      final failed = _failedRefreshResult(rawBody, loaded);
      if (failed != null) return failed;
      var result = _issue(rawBody, loaded.certificates.byKid);
      if (!_unknownKey(result)) return result;
      final pending = _loading;
      if (pending != null) {
        try {
          final refreshed = await pending;
          return _issue(rawBody, refreshed.byKid);
        } on CertificateFetchException {
          final cached = _fresh();
          if (cached == null) rethrow;
          final checked = _issue(rawBody, cached.byKid);
          if (_unknownKey(checked)) rethrow;
          return checked;
        }
      }
      final published = _cached;
      if (published != null && !identical(published, loaded.certificates)) {
        result = _issue(rawBody, published.byKid);
        if (!_unknownKey(result)) return result;
      }
      // After the initial load, so a slow fetch does not shrink the interval.
      if (!_unknownKidRefreshDue(_clock().toUtc())) return result;
      final refreshed = await _load(refresh: true);
      final refreshFailed = _failedRefreshResult(rawBody, refreshed);
      if (refreshFailed != null) return refreshFailed;
      _unknownKidRefreshAt = _clock().toUtc().add(unknownKidRefreshCooldown);
      return _issue(rawBody, refreshed.certificates.byKid);
    } on CertificateFetchException {
      return const TokenHttpResult(503, {'error': 'certificate fetch failed'});
    }
  }

  TokenHttpResult? _failedRefreshResult(String rawBody, _Loaded loaded) {
    if (!loaded.fromFailedRefresh) return null;
    final checked = _issue(rawBody, loaded.certificates.byKid);
    if (_unknownKey(checked)) {
      return const TokenHttpResult(503, {'error': 'certificate fetch failed'});
    }
    return checked;
  }

  bool _unknownKidRefreshDue(DateTime now) {
    final at = _unknownKidRefreshAt;
    if (at == null) return true;
    return !now.isBefore(at);
  }

  Future<_Loaded> _load({required bool refresh}) async {
    final pending = _loading;
    if (pending != null) {
      try {
        return (certificates: await pending, fromFailedRefresh: false);
      } on CertificateFetchException {
        final cached = _fresh();
        if (cached == null) rethrow;
        return (certificates: cached, fromFailedRefresh: true);
      }
    }
    final cached = _cached;
    if (!refresh &&
        cached != null &&
        _clock().toUtc().isBefore(cached.expiresAt)) {
      return (certificates: cached, fromFailedRefresh: false);
    }
    final loading = _fetch();
    _loading = loading;
    return (certificates: await loading, fromFailedRefresh: false);
  }

  SecureTokenCertificates? _fresh() {
    final cached = _cached;
    if (cached == null || !_clock().toUtc().isBefore(cached.expiresAt)) {
      return null;
    }
    return cached;
  }

  Future<SecureTokenCertificates> _fetch() async {
    try {
      final loaded = await Future.sync(loadCertificates);
      _cached = loaded;
      return loaded;
    } finally {
      _loading = null;
    }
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
    final result = await _exchange.exchangeBody(request.body);
    return _json(result.status, result.body);
  }
}

typedef _Loaded = ({
  SecureTokenCertificates certificates,
  bool fromFailedRefresh,
});

Response _json(int status, Map<String, Object?> body) => Response(
  status,
  body: Body.fromString(jsonEncode(body), mimeType: MimeType.json),
);
