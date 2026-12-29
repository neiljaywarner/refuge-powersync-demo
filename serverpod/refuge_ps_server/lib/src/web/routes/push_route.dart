import 'dart:async';
import 'dart:convert';

import 'package:serverpod/serverpod.dart';

import '../../auth/firebase_id_token.dart';
import '../../crud/crud_gateway.dart';
import '../../push/fcm_delivery.dart';
import '../../push/push_api.dart';

/// Shared state for both push routes.
class PushService {
  PushService({
    required this.projectId,
    required this.loadCertificates,
    required this.environment,
    this.clock,
    this.transport = sendPushHttp,
    this.database,
  });

  final String projectId;
  final Future<SecureTokenCertificates> Function() loadCertificates;
  final Map<String, String> environment;
  final DateTime Function()? clock;
  final PushHttpTransport transport;
  final CrudSql? database;
  final PushDatabaseSchema _schema = PushDatabaseSchema();

  SecureTokenCertificates? _certificates;
  Future<SecureTokenCertificates>? _loading;
  DateTime? _lastUnknownKeyRefresh;
  FcmServiceAccountDelivery? _delivery;

  DateTime get _now => (clock ?? DateTime.now)().toUtc();

  FcmServiceAccountDelivery? get delivery {
    final current = _delivery;
    if (current != null) return current;
    return _delivery = FcmServiceAccountDelivery.fromEnvironment(
      environment,
      transport: transport,
    );
  }

  Future<SecureTokenCertificates> _load({bool refresh = false}) async {
    final cached = _certificates;
    if (!refresh && cached != null && !cached.singleUse && _now.isBefore(cached.expiresAt)) {
      return cached;
    }
    final pending = _loading;
    if (pending != null) return pending;
    final future = Future<SecureTokenCertificates>.sync(loadCertificates);
    _loading = future;
    try {
      final loaded = await future;
      _certificates = loaded;
      return loaded;
    } finally {
      _loading = null;
    }
  }

  FirebaseUser _verify(String token, SecureTokenCertificates certificates) {
    if (!_now.isBefore(certificates.expiresAt) && !certificates.singleUse) {
      throw const CertificateFetchException('certificates expired');
    }
    return FirebaseIdTokenVerifier(
      projectId: projectId,
      certificates: certificates.byKid,
      clock: () => _now,
    ).verify(token);
  }

  Future<String> authenticate(String token) async {
    final certificates = await _load();
    try {
      return _verify(token, certificates).uid;
    } on FirebaseTokenException catch (error) {
      if (error.message != 'unknownKey') rethrow;
      final last = _lastUnknownKeyRefresh;
      if (last != null && _now.difference(last) < const Duration(seconds: 30)) {
        rethrow;
      }
      _lastUnknownKeyRefresh = _now;
      return _verify(token, await _load(refresh: true)).uid;
    }
  }

  Future<PushResult> handle({
    required String path,
    required String? authorization,
    required Future<String> Function() readBody,
    required CrudSql Function() openDatabase,
  }) async {
    final match = RegExp(
      r'^Bearer ([^\s]+)$',
      caseSensitive: false,
    ).firstMatch(authorization ?? '');
    if (match == null || projectId.trim().isEmpty) {
      return (status: 401, body: {'error': 'Firebase ID token is required'});
    }
    final token = match.group(1)!;
    final String uid;
    try {
      uid = await authenticate(token);
    } on FirebaseTokenException {
      return (status: 401, body: {'error': 'invalid Firebase ID token'});
    } catch (_) {
      return (status: 503, body: {'error': 'authentication is unavailable'});
    }

    final Object? body;
    try {
      final raw = await readBody();
      if (utf8.encode(raw).length > 16 * 1024) {
        return (status: 413, body: {'error': 'payload too large'});
      }
      body = jsonDecode(raw);
    } on PayloadTooLargeException {
      return (status: 413, body: {'error': 'payload too large'});
    } on MaxBodySizeExceeded {
      return (status: 413, body: {'error': 'payload too large'});
    } on BodyTimeoutException {
      return (status: 408, body: {'error': 'request body timeout'});
    } on TimeoutException {
      return (status: 408, body: {'error': 'request body timeout'});
    } on FormatException {
      return (status: 400, body: {'error': 'JSON object is required'});
    }

    try {
      final db = database ?? openDatabase();
      await _schema.ensure(db);
      final store = SqlPushDeviceStore(db);
      final fcm = path == pushDirectMessagePath ? delivery : null;
      return await PushApi(
        store: store,
        readMessage: firestorePushMessageReader(transport, projectId),
        claimDelivery: store.claimDelivery,
        releaseDelivery: store.releaseDelivery,
        sender: fcm?.send,
      ).handle(method: 'POST', path: path, uid: uid, idToken: token, body: body);
    } catch (_) {
      return (status: 503, body: {'error': 'push service is unavailable'});
    }
  }
}

/// Authenticated direct-message push endpoint.
class PushRoute extends Route {
  PushRoute(this.service, this.pushPath) : super(methods: const {.post});

  final PushService service;
  final String pushPath;

  @override
  Future<Result> handleCall(Session session, Request request) async {
    try {
      final result = await service.handle(
        path: pushPath,
        authorization: request.headers.authorization?.headerValue,
        readBody: () => readCrudBody(request.read(maxLength: crudMaxBodyBytes)),
        openDatabase: () => SessionCrudSql(session),
      );
      return Response(
        result.status,
        body: Body.fromString(jsonEncode(result.body), mimeType: MimeType.json),
        headers: Headers.fromMap({
          'cache-control': ['no-store'],
          if (result.status == 401) 'www-authenticate': ['Bearer'],
        }),
      );
    } catch (_) {
      return Response(
        503,
        body: Body.fromString(
          jsonEncode({'error': 'push service is unavailable'}),
          mimeType: MimeType.json,
        ),
      );
    }
  }
}
