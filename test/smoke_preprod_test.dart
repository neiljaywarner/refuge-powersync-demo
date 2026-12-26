import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/smoke_preprod.dart';

void main() {
  test('defaults both origins to the documented smoke host', () {
    final targets = resolveSmokeTargets(environment: {});
    expect(targets.gatewayBase, smokeDefaultBaseUrl);
    expect(targets.powerSyncBase, smokeDefaultBaseUrl);
  });

  test('PREPROD_BASE_URL overrides GATEWAY_BASE_URL and POWERSYNC_URL', () {
    final targets = resolveSmokeTargets(
      environment: {
        'PREPROD_BASE_URL': 'https://belong-dev.refugesite.com/',
        'GATEWAY_BASE_URL': 'https://gateway.example.test',
        'POWERSYNC_URL': 'https://sync.example.test',
      },
    );
    expect(targets.gatewayBase, 'https://belong-dev.refugesite.com');
    expect(targets.powerSyncBase, 'https://belong-dev.refugesite.com');
  });

  test('--base-url wins over PREPROD_BASE_URL', () {
    final targets = resolveSmokeTargets(
      args: ['--base-url', 'https://belong-dev.refugesite.com'],
      environment: {'PREPROD_BASE_URL': 'https://bemademo.refugesite.com'},
    );
    expect(targets.gatewayBase, 'https://belong-dev.refugesite.com');
    expect(targets.powerSyncBase, 'https://belong-dev.refugesite.com');
  });

  test('--base-url= form is accepted', () {
    final targets = resolveSmokeTargets(
      args: ['--base-url=https://belong-dev.refugesite.com/'],
      environment: {},
    );
    expect(targets.gatewayBase, 'https://belong-dev.refugesite.com');
  });

  test('GATEWAY_BASE_URL and POWERSYNC_URL stay independent', () {
    final targets = resolveSmokeTargets(
      environment: {
        'GATEWAY_BASE_URL': 'https://gateway.example.test/',
        'POWERSYNC_URL': 'https://sync.example.test/',
      },
    );
    expect(targets.gatewayBase, 'https://gateway.example.test');
    expect(targets.powerSyncBase, 'https://sync.example.test');
  });

  test('healthz rejects a 200 SPA HTML shell', () {
    expect(
      () => expectHealthzOk(
        const SmokeHttpResponse(
          status: 200,
          body: '<!DOCTYPE html><html><body>Belong</body></html>',
          contentType: 'text/html',
        ),
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('SPA HTML shell'),
        ),
      ),
    );
  });

  test('healthz accepts JSON status ok', () {
    expectHealthzOk(
      const SmokeHttpResponse(
        status: 200,
        body: '{"status":"ok"}',
        contentType: 'application/json',
      ),
    );
  });

  test('unauthenticated POST /batch requires JSON 401 and Bearer', () {
    expect(
      () => expectBatchUnauthorized(
        const SmokeHttpResponse(
          status: 405,
          body: 'method not allowed',
          contentType: 'text/plain',
        ),
      ),
      throwsStateError,
    );
    expect(
      () => expectBatchUnauthorized(
        const SmokeHttpResponse(
          status: 401,
          body: '{"error":"unauthorized"}',
          contentType: 'application/json',
        ),
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('WWW-Authenticate'),
        ),
      ),
    );
    expectBatchUnauthorized(
      const SmokeHttpResponse(
        status: 401,
        body: '{"error":"unauthorized"}',
        contentType: 'application/json',
        wwwAuthenticate: 'Bearer',
      ),
    );
  });

  test('runSmokeChecks passes a local Serverpod-shaped origin', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((request) async {
      final path = request.uri.path;
      if (request.method == 'GET' && path == '/healthz') {
        request.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'status': 'ok'}));
      } else if (request.method == 'POST' && path == '/api/auth/token') {
        request.response
          ..statusCode = 400
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'error': 'invalid'}));
      } else if (request.method == 'POST' && path == '/batch') {
        request.response
          ..statusCode = 401
          ..headers.contentType = ContentType.json
          ..headers.set(HttpHeaders.wwwAuthenticateHeader, 'Bearer')
          ..write(jsonEncode({'error': 'unauthorized'}));
      } else if (request.method == 'POST' && path == '/sync/stream') {
        request.response
          ..statusCode = 401
          ..write('unauthorized');
      } else {
        request.response.statusCode = 404;
      }
      await request.response.close();
    });

    final origin = 'http://127.0.0.1:${server.port}';
    await runSmokeChecks(
      SmokeTargets(gatewayBase: origin, powerSyncBase: origin),
    );
  });

  test('runSmokeChecks fails when /healthz is the SPA shell', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((request) async {
      request.response
        ..statusCode = 200
        ..headers.contentType = ContentType.html
        ..write('<!DOCTYPE html><html><body>Belong</body></html>');
      await request.response.close();
    });

    final origin = 'http://127.0.0.1:${server.port}';
    await expectLater(
      runSmokeChecks(SmokeTargets(gatewayBase: origin, powerSyncBase: origin)),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('SPA HTML shell'),
        ),
      ),
    );
  });
}
