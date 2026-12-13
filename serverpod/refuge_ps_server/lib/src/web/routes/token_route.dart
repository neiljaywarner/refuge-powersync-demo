import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:refuge_ps_server/src/auth/firebase_id_token.dart';
import 'package:refuge_ps_server/src/auth/powersync_token.dart';
import 'package:serverpod/serverpod.dart';

/// Unauthenticated token bodies larger than this are rejected.
const tokenRequestMaxBytes = 16 * 1024;

/// A body that stops arriving is cut off after this, matching the gateway.
const tokenBodyReadTimeout = Duration(seconds: 10);

/// An unknown `kid` may reload certificates at most once per this interval.
const unknownKidRefreshCooldown = Duration(seconds: 30);

/// Exchanges a Firebase ID token for a PowerSync JWT.
///
/// A body without a string `firebaseIdToken` is rejected before any
/// certificate load. A blank project id or a signing key shorter than 32
/// decoded bytes is unavailable before that load, so other routes stay up.
/// A body that stops arriving is cut off after [bodyTimeout].
///
/// A document is cached only while [SecureTokenCertificates.expiresAt] is
/// still ahead of the clock. The request that fetched an explicit
/// `max-age=0` document may use it once. That result clears the previous
/// cache, so a superseded key cannot keep minting. Later requests do not
/// see it. An already-expired positive lifetime does not clear a fresh
/// cache. A failed reload uses that cache only when it is still fresh.
/// A positive lifetime that ends while the body is downloading is not
/// used to mint. That request reloads once, or returns 503 when the
/// reload fails and no fresh cache remains. A waiter that receives a
/// document whose freshness already ended takes the same reload. The fast
/// path returns a fresh cache when no load is in flight.
///
/// The clock is read once more immediately before signing. That timestamp
/// is the JWT `iat` and the verifier clock. A document that is stale on
/// that read is not minted. The owner of an explicit `max-age=0` fetch is
/// the exception and may still use that document once.
///
/// Concurrent exchanges share one in-flight load. An unknown `kid` reloads
/// at most once per [unknownKidRefreshCooldown]. That budget is stamped
/// when the successful reload finishes, before its future completes, so a
/// joiner cannot start another one. A request that arrives during the
/// reload waits for it. A request that captured an older set retries the
/// published set before the cooldown.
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
    this.bodyTimeout = tokenBodyReadTimeout,
  }) : _clock = clock ?? DateTime.now;

  /// `FIREBASE_PROJECT_ID`.
  final String projectId;

  /// `PS_JWK_K` key material.
  final String jwtKeyB64Url;

  /// Supplies certificates. Production fetches Google's document.
  final Future<SecureTokenCertificates> Function() loadCertificates;

  /// How long [exchangeBody] waits for the request body.
  final Duration bodyTimeout;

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
      rawBody = await _readBody(body);
    } on MaxBodySizeExceeded {
      return const TokenHttpResult(413, {'error': 'payload too large'});
    } on TimeoutException {
      return const TokenHttpResult(408, {'error': 'request body timeout'});
    } on FormatException {
      return const TokenHttpResult(400, {'error': 'request body is not utf-8'});
    }
    return exchange(rawBody);
  }

  /// Cancels the body subscription when [bodyTimeout] elapses.
  ///
  /// A known length over the cap fails before the bytes are pulled. The
  /// listener is on the body's own stream, so cancellation reaches the
  /// producer. The byte cap is applied here for the same reason.
  ///
  /// The native adapter reads a known body of at most 1 MiB before the
  /// route runs, so [bodyTimeout] does not start until that read finishes.
  /// Serverpod's `bindHttpAdapter` does not pass `NativeOptions`, so this
  /// route cannot lower that buffer. The adapter's inactivity timeout for
  /// it is 30 seconds. A chunked body, and a declared length above 1 MiB,
  /// are streamed, so this timeout cancels them. Subscribing and cancelling
  /// an oversized stream lets the client see 413 without sending the rest.
  /// Waiting for the cancel would wait for the unread upload.
  Future<String> _readBody(Body body) async {
    final known = body.contentLength;
    if (known != null && known > tokenRequestMaxBytes) {
      if (body.bytes == null) {
        // Do not wait for cancel. It completes only after the unread
        // upload ends, which is the wait this status exists to avoid.
        unawaited(body.read().listen(null).cancel());
      } else {
        body.consume();
      }
      throw MaxBodySizeExceeded(tokenRequestMaxBytes);
    }
    final bytes = BytesBuilder(copy: false);
    final done = Completer<void>();
    StreamSubscription<Uint8List>? subscription;
    subscription = body.read().listen(
      (chunk) {
        if (bytes.length + chunk.length > tokenRequestMaxBytes) {
          final active = subscription;
          if (active != null) unawaited(active.cancel());
          if (!done.isCompleted) {
            done.completeError(MaxBodySizeExceeded(tokenRequestMaxBytes));
          }
          return;
        }
        bytes.add(chunk);
      },
      onError: (Object error, StackTrace stack) {
        if (!done.isCompleted) done.completeError(error, stack);
      },
      onDone: () {
        if (!done.isCompleted) done.complete();
      },
      cancelOnError: true,
    );
    if (done.isCompleted) unawaited(subscription.cancel());
    final reading = done.future.then((_) => utf8.decode(bytes.takeBytes()));
    reading.ignore();
    return reading.timeout(
      bodyTimeout,
      onTimeout: () {
        unawaited(subscription?.cancel());
        throw TimeoutException('request body timeout');
      },
    );
  }

  /// Returns the HTTP result. Does not log the body.
  Future<TokenHttpResult> exchange(String rawBody) async {
    if (firebaseIdTokenField(rawBody) == null) {
      return const TokenHttpResult(400, {
        'error': 'firebaseIdToken is required',
      });
    }
    if (projectId.trim().isEmpty || !powerSyncSigningKeyAccepts(jwtKeyB64Url)) {
      return const TokenHttpResult(500, {'error': 'token mint unavailable'});
    }
    try {
      final loaded = await _load(refresh: false);
      final failed = _failedRefreshResult(rawBody, loaded);
      if (failed != null) return failed;
      final minted = _issueFresh(
        rawBody,
        loaded.certificates,
        singleUse: _ownerSingleUse(loaded),
      );
      if (minted == null) {
        return const TokenHttpResult(503, {
          'error': 'certificate fetch failed',
        });
      }
      var result = minted;
      if (!_unknownKey(result)) return result;
      final pending = _loading;
      if (pending != null) {
        try {
          final refreshed = await pending;
          final checked = _issueFresh(rawBody, refreshed, singleUse: false);
          if (checked != null) return checked;
        } on CertificateFetchException {
          final cached = _fresh();
          if (cached == null) rethrow;
          final checked = _issueFresh(rawBody, cached, singleUse: false);
          if (checked == null || _unknownKey(checked)) rethrow;
          return checked;
        }
      }
      final published = _fresh();
      if (published != null && !identical(published, loaded.certificates)) {
        final checked = _issueFresh(rawBody, published, singleUse: false);
        if (checked == null) {
          return const TokenHttpResult(503, {
            'error': 'certificate fetch failed',
          });
        }
        result = checked;
        if (!_unknownKey(result)) return result;
      }
      // After the initial load, so a slow fetch does not shrink the interval.
      if (!_unknownKidRefreshDue(_clock().toUtc())) return result;
      final refreshed = await _load(refresh: true);
      final refreshFailed = _failedRefreshResult(rawBody, refreshed);
      if (refreshFailed != null) return refreshFailed;
      final rotated = _issueFresh(
        rawBody,
        refreshed.certificates,
        singleUse: _ownerSingleUse(refreshed),
      );
      if (rotated == null) {
        return const TokenHttpResult(503, {
          'error': 'certificate fetch failed',
        });
      }
      _unknownKidRefreshAt = _clock().toUtc().add(unknownKidRefreshCooldown);
      return rotated;
    } on CertificateFetchException {
      return const TokenHttpResult(503, {'error': 'certificate fetch failed'});
    }
  }

  TokenHttpResult? _failedRefreshResult(String rawBody, _Loaded loaded) {
    if (!loaded.fromFailedRefresh) return null;
    final checked = _issueFresh(rawBody, loaded.certificates, singleUse: false);
    if (checked == null || _unknownKey(checked)) {
      return const TokenHttpResult(503, {'error': 'certificate fetch failed'});
    }
    return checked;
  }

  /// The fetching request may use an explicit `max-age=0` document once.
  bool _ownerSingleUse(_Loaded loaded) =>
      loaded.certificates.singleUse && !loaded.fromFailedRefresh;

  bool _unknownKidRefreshDue(DateTime now) {
    final at = _unknownKidRefreshAt;
    if (at == null) return true;
    return !now.isBefore(at);
  }

  Future<_Loaded> _load({required bool refresh, bool bounded = false}) async {
    final pending = _loading;
    if (pending != null) {
      final SecureTokenCertificates loaded;
      try {
        loaded = await pending;
      } on CertificateFetchException {
        final cached = _fresh();
        if (cached == null) rethrow;
        return (certificates: cached, fromFailedRefresh: true);
      }
      return _accept(loaded, owner: false, bounded: bounded);
    }
    final cached = _cached;
    if (!refresh && cached != null && _isFresh(cached)) {
      return (certificates: cached, fromFailedRefresh: false);
    }
    final loading = _fetch(stampUnknownRefresh: refresh && !bounded);
    _loading = loading;
    return _accept(await loading, owner: true, bounded: bounded);
  }

  /// A fresh document is cached by [_fetch]. An explicit `max-age=0`
  /// document is used once by the request that fetched it. Any other stale
  /// document, including one whose positive lifetime ended during the
  /// download, is reloaded once. The waiter of that reload gets 503 when
  /// nothing fresh remains.
  Future<_Loaded> _accept(
    SecureTokenCertificates loaded, {
    required bool owner,
    required bool bounded,
  }) {
    if (_isFresh(loaded)) {
      return Future.value((certificates: loaded, fromFailedRefresh: false));
    }
    if (owner && loaded.singleUse) {
      return Future.value((certificates: loaded, fromFailedRefresh: false));
    }
    if (!bounded) return _load(refresh: true, bounded: true);
    final cached = _fresh();
    if (cached == null) {
      throw const CertificateFetchException('certificate fetch failed');
    }
    return Future.value((certificates: cached, fromFailedRefresh: true));
  }

  bool _isFresh(SecureTokenCertificates certs) =>
      _clock().toUtc().isBefore(certs.expiresAt);

  SecureTokenCertificates? _fresh() {
    final cached = _cached;
    if (cached == null || !_isFresh(cached)) return null;
    return cached;
  }

  Future<SecureTokenCertificates> _fetch({
    bool stampUnknownRefresh = false,
  }) async {
    try {
      final loaded = await Future.sync(loadCertificates);
      if (_isFresh(loaded)) {
        _cached = loaded;
      } else if (loaded.singleUse) {
        // A one-use document must not leave the previous set minting.
        // An expired positive lifetime is not a replacement, so the
        // previous fresh set stays until a later check finds it stale.
        _cached = null;
      }
      // Before this future completes, so a joiner sees the same budget.
      if (stampUnknownRefresh) {
        _unknownKidRefreshAt = _clock().toUtc().add(unknownKidRefreshCooldown);
      }
      return loaded;
    } finally {
      _loading = null;
    }
  }

  /// One clock read. [singleUse] is only the owner of `max-age=0`.
  TokenHttpResult? _issueFresh(
    String rawBody,
    SecureTokenCertificates certs, {
    required bool singleUse,
  }) {
    final now = _clock().toUtc();
    if (!now.isBefore(certs.expiresAt) && !singleUse) return null;
    return issuePowerSyncToken(
      rawBody: rawBody,
      verifier: FirebaseIdTokenVerifier(
        projectId: projectId,
        certificates: certs.byKid,
        clock: () => now,
      ),
      jwtKeyB64Url: jwtKeyB64Url,
      now: now,
    );
  }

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
    Duration bodyTimeout = tokenBodyReadTimeout,
  }) : _exchange = PowerSyncTokenExchange(
         projectId: projectId,
         jwtKeyB64Url: jwtKeyB64Url,
         loadCertificates: loadCertificates,
         clock: clock,
         bodyTimeout: bodyTimeout,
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
