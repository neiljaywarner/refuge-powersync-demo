import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:refuge_ps_server/src/crud/powersync_bearer.dart';
import 'package:refuge_ps_server/src/media/media_gateway.dart';
import 'package:serverpod/serverpod.dart';

/// `POST /api/media/upload`: stores one base64 JSON upload for the bearer subject.
class MediaUploadRoute extends Route {
  MediaUploadRoute({required this.store, required this.jwtKeyB64Url, this.verifier, this.clock})
    : super(methods: const {.post});

  final MediaStore store;
  final String jwtKeyB64Url;
  final PowerSyncBearerVerifier? verifier;
  final DateTime Function()? clock;

  @override
  Future<Result> handleCall(Session session, Request request) async {
    // Reject unauthenticated callers before reading the body.
    if (request.headers.authorization?.headerValue == null) {
      return _json(401, {'error': 'Sign in is required to upload media.'});
    }
    final _BodyRead read;
    try {
      read = await _readBody(request);
    } on TimeoutException {
      return _json(408, {'error': 'Upload body timed out.'});
    }
    final body = read.body;
    if (body == null) return _json(413, {'error': 'Upload body is too large.'});
    final result = await store.upload(
      authorization: request.headers.authorization?.headerValue,
      rawBody: body,
      jwtKeyB64Url: jwtKeyB64Url,
      verifier: verifier ?? const Hs256PowerSyncBearer(),
      now: clock?.call(),
    );
    return _json(result.status, result.body);
  }
}

/// `DELETE /api/media?url=...`: removes a file the bearer subject uploaded.
class MediaDeleteRoute extends Route {
  MediaDeleteRoute({required this.store, required this.jwtKeyB64Url, this.verifier, this.clock})
    : super(methods: const {.delete});

  final MediaStore store;
  final String jwtKeyB64Url;
  final PowerSyncBearerVerifier? verifier;
  final DateTime Function()? clock;

  @override
  Future<Result> handleCall(Session session, Request request) async {
    final result = await store.delete(
      authorization: request.headers.authorization?.headerValue,
      url: request.url.queryParameters['url'],
      jwtKeyB64Url: jwtKeyB64Url,
      verifier: verifier ?? const Hs256PowerSyncBearer(),
      now: clock?.call(),
    );
    return _json(result.status, result.body);
  }
}

/// `GET /api/media/file/**`: serves a stored file.
class MediaFileRoute extends Route {
  MediaFileRoute({required this.store}) : super(methods: const {.get});

  final MediaStore store;

  @override
  Future<Result> handleCall(Session session, Request request) async {
    final result = await store.read(request.url.path);
    final bytes = result.bytes;
    if (result.status != 200 || bytes == null) return _json(404, {'error': 'Media not found.'});
    return Response.ok(
      body: Body.fromData(
        bytes,
        mimeType: MimeType.parse(result.contentType ?? 'application/octet-stream'),
      ),
      headers: Headers.fromMap({
        'x-content-type-options': ['nosniff'],
      }),
    );
  }
}

/// Longest time an upload body may take to arrive.
const mediaBodyTimeout = Duration(seconds: 60);

final class _BodyRead {
  const _BodyRead(this.body);

  /// Null when the body passed [mediaMaxBodyBytes].
  final String? body;
}

/// Reads the body with a byte cap and a total deadline.
///
/// On overflow or timeout the subscription is cancelled without awaiting it,
/// because cancellation can wait for the unread upload (see token_route.dart).
Future<_BodyRead> _readBody(Request request) async {
  final builder = BytesBuilder(copy: false);
  final done = Completer<_BodyRead>();
  StreamSubscription<Uint8List>? subscription;
  subscription = request.read().listen(
    (chunk) {
      if (done.isCompleted) return;
      if (builder.length + chunk.length > mediaMaxBodyBytes) {
        done.complete(const _BodyRead(null));
        final active = subscription;
        if (active != null) unawaited(active.cancel());
        return;
      }
      builder.add(chunk);
    },
    onError: (Object error, StackTrace stack) {
      if (!done.isCompleted) done.completeError(error, stack);
    },
    onDone: () {
      if (!done.isCompleted) {
        done.complete(_BodyRead(utf8.decode(builder.takeBytes(), allowMalformed: true)));
      }
    },
    cancelOnError: true,
  );
  return done.future.timeout(
    mediaBodyTimeout,
    onTimeout: () {
      unawaited(subscription?.cancel());
      throw TimeoutException('upload body timeout');
    },
  );
}

Response _json(int status, Map<String, Object?> body) => Response(
  status,
  body: Body.fromString(jsonEncode(body), mimeType: MimeType.json),
  headers: status == 401
      ? Headers.fromMap({
          'www-authenticate': ['Bearer'],
        })
      : null,
);
