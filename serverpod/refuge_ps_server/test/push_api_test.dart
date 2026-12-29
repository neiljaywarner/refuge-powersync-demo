import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';
import 'package:refuge_ps_server/server.dart';
import 'package:refuge_ps_server/src/auth/firebase_id_token.dart';
import 'package:refuge_ps_server/src/crud/crud_gateway.dart';
import 'package:refuge_ps_server/src/generated/serverpod.dart' as app;
import 'package:refuge_ps_server/src/push/fcm_delivery.dart';
import 'package:refuge_ps_server/src/push/push_api.dart';
import 'package:refuge_ps_server/src/push/push_api.dart' as policy;
import 'package:refuge_ps_server/src/web/routes/push_route.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

List<int> base64UrlDecode(String value) => base64Url.decode(base64Url.normalize(value));
String encode(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

class MemorySql implements CrudSql {
  final devices = <String, List<Object?>>{};
  final deliveries = <String>{};

  @override
  Future<int> execute(String sql, Map<String, Object?> p) async {
    if (sql.startsWith('INSERT INTO public.push_devices')) {
      devices[p['uid']! as String] = [p['uid'], p['enabled'], p['schedule'], p['token']];
      return 1;
    }
    if (sql.startsWith('DELETE FROM public.push_deliveries')) {
      return deliveries.remove([p['message'], p['recipient']].join('/')) ? 1 : 0;
    }
    if (sql.startsWith('CREATE TABLE') || sql.startsWith('REVOKE')) return 0;
    throw StateError('unexpected SQL');
  }

  @override
  Future<List<List<Object?>>> query(String sql, Map<String, Object?> p) async {
    if (sql.startsWith('SELECT pg_advisory')) {
      return [
        [null],
      ];
    }
    if (sql.startsWith('SELECT uid')) {
      final row = devices[p['uid']];
      return row == null ? [] : [row];
    }
    if (sql.startsWith('INSERT INTO public.push_deliveries')) {
      return deliveries.add([p['message'], p['recipient']].join('/'))
          ? [
              [p['message']],
            ]
          : [];
    }
    throw StateError('unexpected SQL');
  }

  @override
  Future<T> transaction<T>(Future<T> Function(CrudSql tx) action) => action(this);
}

void main() {
  late Directory authKeys;
  late RSAPrivateKey authKey;
  late String certificate;
  late MemorySql db;
  late SqlPushDeviceStore store;
  late List<Map<String, Object?>> delivered;
  late PushService service;
  late Map<String, String> environment;
  late bool failDelivery;

  String firebaseToken(String uid, {String project = 'belongonthespectrum', bool expired = false}) {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final header = encode(utf8.encode(jsonEncode({'alg': 'RS256', 'kid': 'test-key'})));
    final claims = encode(
      utf8.encode(
        jsonEncode({
          'sub': uid,
          'aud': project,
          'iss': 'https://securetoken.google.com/$project',
          'iat': now - 120,
          'auth_time': now - 120,
          'exp': expired ? now - 60 : now + 3600,
        }),
      ),
    );
    final input = '$header.$claims';
    final signature = CryptoUtils.rsaSign(authKey, Uint8List.fromList(utf8.encode(input)));
    return '$input.${encode(signature)}';
  }

  late Map<String, String> tokens;

  setUpAll(() async {
    authKeys = await Directory.systemTemp.createTemp('push-auth-test');
    final generated = await Process.run('openssl', [
      'genpkey',
      '-algorithm',
      'RSA',
      '-pkeyopt',
      'rsa_keygen_bits:2048',
      '-out',
      '${authKeys.path}/private.pem',
    ]);
    expect(generated.exitCode, 0);
    final result = await Process.run('openssl', [
      'req',
      '-new',
      '-x509',
      '-key',
      '${authKeys.path}/private.pem',
      '-out',
      '${authKeys.path}/cert.pem',
      '-days',
      '1',
      '-subj',
      '/CN=test',
    ]);
    expect(result.exitCode, 0);
    final key = await File('${authKeys.path}/private.pem').readAsString();
    authKey = CryptoUtils.rsaPrivateKeyFromPem(key);
    certificate = await File('${authKeys.path}/cert.pem').readAsString();
    await File('${authKeys.path}/service.json').writeAsString(
      jsonEncode({
        'project_id': 'belongonthespectrum',
        'client_email': 'sender@example.com',
        'private_key': key,
      }),
    );
    tokens = {
      'signed-a': firebaseToken('member-a'),
      'signed-b': firebaseToken('member-b'),
      'signed-c': firebaseToken('member-c'),
    };
  });
  tearDownAll(() async => authKeys.delete(recursive: true));

  void build({bool configured = true, bool fail = false}) {
    failDelivery = fail;
    environment = {
      if (configured) 'FCM_SERVICE_ACCOUNT_FILE': '${authKeys.path}/service.json',
    };
    service = PushService(
      projectId: 'belongonthespectrum',
      loadCertificates: () async => SecureTokenCertificates(
        byKid: {'test-key': certificate},
        expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
      ),
      environment: environment,
      database: db,
      transport: (request) async {
        final host = request.uri.host;
        if (host == 'firestore.googleapis.com') {
          if (!request.uri.path.endsWith('/dm-1')) return const PushHttpResponse(404, '{}');
          return PushHttpResponse(
            200,
            jsonEncode({
              'fields': {
                'senderId': {'stringValue': 'member-a'},
                'senderName': {'stringValue': 'Sender'},
                'content': {'stringValue': 'Stored message'},
                'recipientIds': {
                  'arrayValue': {
                    'values': [
                      for (final id in ['member-a', 'member-b', 'member-c']) {'stringValue': id},
                    ],
                  },
                },
              },
            }),
          );
        }
        if (host == 'oauth2.googleapis.com') {
          return const PushHttpResponse(200, '{"access_token":"access","expires_in":3600}');
        }
        if (host == 'fcm.googleapis.com') {
          delivered.add(jsonDecode(request.body) as Map<String, Object?>);
          if (failDelivery && delivered.length == 1) throw const SocketException('offline');
          return const PushHttpResponse(200, '{}');
        }
        throw StateError('unexpected network request');
      },
    );
  }

  Map<String, String> tokenAliases() => {
    'token-a': tokens['signed-a']!,
    'token-b': tokens['signed-b']!,
    'token-c': tokens['signed-c']!,
  };

  Future<PushResult> call(
    String path,
    Object? body, {
    String? token = 'token-a',
  }) async {
    return service.handle(
      path: path,
      authorization: token == null ? null : 'Bearer ${tokenAliases()[token] ?? token}',
      readBody: () async => jsonEncode(body),
      openDatabase: () => db,
    );
  }

  Future<PushResult> register(
    String token, {
    bool enabled = true,
    String schedule = 'twiceDaily',
    String fcmToken = 'device-token',
  }) => call(pushRegisterPath, {
    'enabled': enabled,
    'schedule': schedule,
    'fcmToken': fcmToken,
  }, token: token);

  Future<PushResult> send([String token = 'token-a']) =>
      call(pushDirectMessagePath, {'messageId': 'dm-1'}, token: token);

  setUp(() {
    db = MemorySql();
    store = SqlPushDeviceStore(db);
    delivered = [];
    build();
  });

  test('both endpoints require a verified Firebase token in Authorization', () async {
    for (final path in [pushRegisterPath, pushDirectMessagePath]) {
      expect((await call(path, {}, token: null)).status, 401);
      expect((await call(path, {}, token: 'invalid')).status, 401);
      expect((await call(path, {'idToken': 'token-a'}, token: null)).status, 401);
      expect(
        (await call(path, {}, token: firebaseToken('member-a', expired: true))).status,
        401,
      );
      expect(
        (await call(path, {}, token: firebaseToken('member-a', project: 'other'))).status,
        401,
      );
    }
    expect(delivered, isEmpty);
    expect(db.devices, isEmpty);
  });

  test('registration and muting affect only the authenticated member', () async {
    final first = await register('token-b', fcmToken: 'device-b');
    expect(first.status, 200);
    expect(first.body, {'ok': true, 'registered': true});
    await register('token-c', fcmToken: 'device-c');
    expect((await store.readDevice('member-b'))!.fcmToken, 'device-b');

    final spoof = await call(pushRegisterPath, {
      'uid': 'member-c',
      'enabled': false,
      'schedule': 'muted',
      'fcmToken': '',
    }, token: 'token-b');
    expect(spoof.status, 400);

    final muted = await register('token-b', schedule: 'muted', fcmToken: 'device-b');
    expect(muted.body, {'ok': true, 'registered': false});
    final device = (await store.readDevice('member-b'))!;
    expect(device.enabled, isFalse);
    expect(device.fcmToken, isEmpty);
    expect((await store.readDevice('member-c'))!.enabled, isTrue);
  });

  test('invalid registration is rejected', () async {
    for (final body in <Object?>[
      null,
      [],
      {'enabled': 'yes', 'schedule': 'twiceDaily', 'fcmToken': 'x'},
      {'enabled': true, 'schedule': 'unknown', 'fcmToken': 'x'},
      {'enabled': true, 'schedule': 'twiceDaily', 'fcmToken': 3},
      {'enabled': true, 'schedule': 'twiceDaily', 'fcmToken': 'x' * 4097},
    ]) {
      expect((await call(pushRegisterPath, body)).status, 400);
    }
  });

  test('sends stored content to opted-in recipients and deduplicates retries', () async {
    await register('token-a', fcmToken: 'sender-device');
    await register('token-b', schedule: 'immediateGentle', fcmToken: 'device-b');
    await register('token-c', fcmToken: 'device-c');

    final result = await send();
    expect(result.status, 200);
    expect(result.body['sent'], 2);
    final sent = delivered.map((p) => p['message']! as Map<String, Object?>).toList();
    expect(sent.map((m) => m['token']), ['device-b', 'device-c']);
    expect(sent.first['notification'], {
      'title': 'Belong',
      'body': 'Sender sent you a direct message: "Stored message"',
    });
    expect(sent.first['android'], policy.directMessageAndroidConfig('immediateGentle'));
    expect(sent.last['android'], policy.directMessageAndroidConfig('twiceDaily'));

    final again = await send();
    expect(again.body['sent'], 0);
    expect(delivered, hasLength(2));
  });

  test('a non-sender gets 403 and client-supplied content is rejected', () async {
    await register('token-c', fcmToken: 'device-c');
    expect((await send('token-b')).status, 403);
    final forged = await call(pushDirectMessagePath, {
      'messageId': 'dm-1',
      'body': 'forged',
      'recipientIds': ['member-c'],
    });
    expect(forged.status, 400);
    expect((await call(pushDirectMessagePath, {'messageId': '../x'})).status, 400);
    final missing = await call(pushDirectMessagePath, {'messageId': 'missing'});
    expect(missing.body, {'sent': 0, 'reason': 'message not readable'});
    expect(delivered, isEmpty);
  });

  test('disabled, muted, missing, and placeholder devices are skipped', () async {
    await register('token-b', enabled: false, fcmToken: 'device-b');
    await register('token-c', fcmToken: 'fcm_token_calm_preview');
    expect((await send()).body['sent'], 0);
    await register('token-b', schedule: 'muted');
    db.devices.remove('member-c');
    expect((await send()).body['sent'], 0);
    expect(delivered, isEmpty);
  });

  test('missing credential sends nothing and allows a later attempt', () async {
    await register('token-b');
    build(configured: false);
    final result = await send();
    expect(result.status, 200);
    expect(result.body['sent'], 0);
    expect(result.body['reason'], 'push credential is not configured');
    expect(delivered, isEmpty);

    build();
    expect((await send()).body['sent'], 1);
  });

  test('one failed recipient does not prevent delivery to another', () async {
    build(fail: true);
    await register('token-b', fcmToken: 'device-b');
    await register('token-c', fcmToken: 'device-c');
    final result = await send();
    expect(result.body['sent'], 1);
    expect(result.body['failed'], 1);
    expect(delivered, hasLength(2));
    expect((await send()).body['sent'], 1);
  });

  test('policy matches the app policy and the previous push function', () {
    bool allowed(bool enabled, String schedule, String? token) =>
        policy.shouldSendDirectMessagePush(
          enabled: enabled,
          schedule: schedule,
          fcmToken: token,
        );
    expect(allowed(false, 'twiceDaily', 'abc'), isFalse);
    expect(allowed(true, 'muted', 'abc'), isFalse);
    expect(allowed(true, 'immediateGentle', 'fcm_token_calm_preview'), isFalse);
    expect(allowed(true, 'twiceDaily', '  '), isFalse);
    expect(allowed(true, 'twiceDaily', null), isFalse);
    expect(allowed(true, 'twiceDaily', 'real-device-token'), isTrue);
    expect(allowed(true, 'immediateGentle', 'real-device-token'), isTrue);
    expect(
      policy.directMessagePushBody('Sender', 'Quiet hello'),
      'Sender sent you a direct message: "Quiet hello"',
    );
    expect(policy.directMessagePushBody('  ', ''), 'Fellow Member sent you a direct message');
    expect(
      policy.directMessagePushBody('Sender', 'x' * 100),
      'Sender sent you a direct message: "${'x' * 80}"',
    );
    expect(policy.directMessageAndroidConfig('immediateGentle'), {
      'priority': 'NORMAL',
      'notification': {
        'channel_id': 'calm_digest_channel_v2',
        'default_sound': false,
        'default_vibrate_timings': false,
      },
    });
    expect(policy.directMessageAndroidConfig('morningOnly'), {
      'priority': 'HIGH',
      'notification': {'channel_id': 'direct_messages'},
    });
  });

  test('push tables stay out of PowerSync and batch writes', () {
    expect(allowedTables, isNot(contains('push_devices')));
    expect(allowedTables, isNot(contains('push_deliveries')));
    final sync = File('../../infra/powersync/sync-config.yaml').readAsStringSync();
    expect(sync, isNot(contains('push_devices')));
    expect(sync, isNot(contains('push_deliveries')));
  });

  test('Serverpod mounts the authenticated push routes', () async {
    final endpoint = ServerConfig(
      port: 0,
      publicScheme: 'http',
      publicHost: 'localhost',
      publicPort: 0,
    );
    final pod = app.Serverpod(
      [],
      config: ServerpodConfig(apiServer: endpoint, webServer: endpoint),
      authenticationHandler: routeHandledAuthentication,
    );
    pod.webServer.addRoute(PushRoute(service, pushRegisterPath), pushRegisterPath);
    pod.webServer.addRoute(PushRoute(service, pushDirectMessagePath), pushDirectMessagePath);
    await pod.start();
    final client = HttpClient();
    addTearDown(() async {
      client.close(force: true);
      await pod.shutdown(exitProcess: false);
    });
    Future<int> request(String method, String path, {String? token, Object body = const {}}) async {
      final req = await client.openUrl(
        method,
        Uri.parse('http://127.0.0.1:${pod.webServer.port}$path'),
      );
      if (token != null) req.headers.set('authorization', 'Bearer $token');
      if (method != 'GET') req.write(jsonEncode(body));
      final response = await req.close();
      await response.drain<void>();
      return response.statusCode;
    }

    for (final path in [pushRegisterPath, pushDirectMessagePath]) {
      expect(await request('POST', path), 401);
      expect(await request('POST', path, token: 'invalid'), 401);
      expect(await request('GET', path), 405);
    }
    expect(
      await request(
        'POST',
        pushRegisterPath,
        token: tokens['signed-b'],
        body: {'enabled': true, 'schedule': 'twiceDaily', 'fcmToken': 'device-b'},
      ),
      200,
    );
    expect(
      await request(
        'POST',
        pushDirectMessagePath,
        token: tokens['signed-b'],
        body: {'messageId': 'dm-1'},
      ),
      403,
    );
    expect(
      await request(
        'POST',
        pushDirectMessagePath,
        token: tokens['signed-a'],
        body: {'messageId': 'dm-1'},
      ),
      200,
    );
    expect(delivered, hasLength(1));
  });

  group('FCM service account delivery', () {
    late Directory keys;
    late String pem;
    setUpAll(() async {
      // Ephemeral key generated only for this test run.
      keys = await Directory.systemTemp.createTemp('push-test-key');
      final key = await Process.run('openssl', [
        'genpkey',
        '-algorithm',
        'RSA',
        '-pkeyopt',
        'rsa_keygen_bits:2048',
        '-out',
        '${keys.path}/private.pem',
      ]);
      expect(key.exitCode, 0);
      pem = await File('${keys.path}/private.pem').readAsString();
      final pub = await Process.run('openssl', [
        'pkey',
        '-in',
        '${keys.path}/private.pem',
        '-pubout',
        '-out',
        '${keys.path}/public.pem',
      ]);
      expect(pub.exitCode, 0);
    });
    tearDownAll(() async => keys.delete(recursive: true));

    String credential() => jsonEncode({
      'project_id': 'belongonthespectrum',
      'client_email': 'sender@example.com',
      'private_key': pem,
      'token_uri': 'https://example.invalid/token',
    });

    test('signs an OAuth assertion, caches it, refreshes it, and sends FCM v1', () async {
      var now = DateTime.utc(2026, 12, 28, 22);
      final calls = <PushHttpRequest>[];
      final fcm = FcmServiceAccountDelivery.fromJson(
        credential(),
        clock: () => now,
        transport: (request) async {
          calls.add(request);
          if (request.uri.host == 'oauth2.googleapis.com') {
            return const PushHttpResponse(200, '{"access_token":"access","expires_in":3600}');
          }
          return const PushHttpResponse(200, '{"name":"sent"}');
        },
      )!;
      expect(
        await fcm.send({
          'message': {'token': 'device'},
        }),
        isTrue,
      );
      expect(
        await fcm.send({
          'message': {'token': 'device'},
        }),
        isTrue,
      );
      expect(calls.map((c) => c.uri.toString()), [
        'https://oauth2.googleapis.com/token',
        'https://fcm.googleapis.com/v1/projects/belongonthespectrum/messages:send',
        'https://fcm.googleapis.com/v1/projects/belongonthespectrum/messages:send',
      ]);
      final form = Uri.splitQueryString(calls.first.body);
      expect(form['grant_type'], 'urn:ietf:params:oauth:grant-type:jwt-bearer');
      final parts = form['assertion']!.split('.');
      final claims = jsonDecode(utf8.decode(base64UrlDecode(parts[1]))) as Map<String, Object?>;
      expect(claims['iss'], 'sender@example.com');
      expect(claims['scope'], 'https://www.googleapis.com/auth/firebase-messaging');
      expect(claims['aud'], 'https://oauth2.googleapis.com/token');
      await File('${keys.path}/input').writeAsString('${parts[0]}.${parts[1]}');
      await File('${keys.path}/signature').writeAsBytes(base64UrlDecode(parts[2]));
      final verified = await Process.run('openssl', [
        'dgst',
        '-sha256',
        '-verify',
        '${keys.path}/public.pem',
        '-signature',
        '${keys.path}/signature',
        '${keys.path}/input',
      ]);
      expect(verified.exitCode, 0);
      expect(calls[1].headers['authorization'], 'Bearer access');

      now = now.add(const Duration(hours: 1));
      await fcm.send({
        'message': {'token': 'device'},
      });
      expect(calls.where((c) => c.uri.host == 'oauth2.googleapis.com'), hasLength(2));
    });

    test('loads credentials from FCM_SERVICE_ACCOUNT_FILE only', () async {
      final file = File('${keys.path}/service-account.json')..writeAsStringSync(credential());
      final loaded = FcmServiceAccountDelivery.fromEnvironment(
        {'FCM_SERVICE_ACCOUNT_FILE': file.path},
        transport: (_) async =>
            const PushHttpResponse(200, '{"access_token":"access","expires_in":3600}'),
      );
      expect(loaded?.projectId, 'belongonthespectrum');
      expect(await loaded!.checkAuthentication(), isTrue);
      expect(
        FcmServiceAccountDelivery.fromEnvironment({'FCM_SERVICE_ACCOUNT_JSON': credential()}),
        isNull,
      );
      expect(
        FcmServiceAccountDelivery.fromEnvironment({
          'FCM_SERVICE_ACCOUNT_FILE': '${keys.path}/missing.json',
        }),
        isNull,
      );
      file.writeAsStringSync('not json');
      expect(
        FcmServiceAccountDelivery.fromEnvironment({'FCM_SERVICE_ACCOUNT_FILE': file.path}),
        isNull,
      );
    });

    test('missing or malformed credentials disable delivery', () {
      expect(FcmServiceAccountDelivery.fromJson(null), isNull);
      expect(FcmServiceAccountDelivery.fromJson(''), isNull);
      expect(FcmServiceAccountDelivery.fromJson('not json'), isNull);
      expect(FcmServiceAccountDelivery.fromJson('{"private_key":"bad"}'), isNull);
    });

    test('OAuth and FCM failures return false', () async {
      var oauthOk = false;
      final fcm = FcmServiceAccountDelivery.fromJson(
        credential(),
        transport: (request) async => request.uri.host == 'oauth2.googleapis.com' && oauthOk
            ? const PushHttpResponse(200, '{"access_token":"access","expires_in":3600}')
            : const PushHttpResponse(503, 'unavailable'),
      )!;
      expect(await fcm.send({'message': {}}), isFalse);
      oauthOk = true;
      expect(await fcm.send({'message': {}}), isFalse);
    });
  });

  test('Firestore reader uses the caller token and parses the stored message', () async {
    PushHttpRequest? seen;
    var status = 200;
    final read = firestorePushMessageReader((request) async {
      seen = request;
      return PushHttpResponse(
        status,
        jsonEncode({
          'fields': {
            'senderId': {'stringValue': 'member-a'},
            'senderName': {'stringValue': 'Sender'},
            'content': {'stringValue': 'Hello'},
            'recipientIds': {
              'arrayValue': {
                'values': [
                  {'stringValue': 'member-b'},
                ],
              },
            },
          },
        }),
      );
    });
    final message = (await read('dm-1', 'token-a'))!;
    expect(seen!.method, 'GET');
    expect(
      seen!.uri.toString(),
      'https://firestore.googleapis.com/v1/projects/belongonthespectrum/databases/(default)/documents/direct_messages/dm-1',
    );
    expect(seen!.headers['authorization'], 'Bearer token-a');
    expect(message.senderId, 'member-a');
    expect(message.recipientIds, ['member-b']);
    status = 403;
    expect(await read('dm-1', 'token-a'), isNull);
    status = 503;
    await expectLater(read('dm-1', 'token-a'), throwsA(isA<HttpException>()));
  });
}
