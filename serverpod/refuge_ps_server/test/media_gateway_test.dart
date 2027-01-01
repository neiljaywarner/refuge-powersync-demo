import 'dart:convert';
import 'dart:io';

import 'package:refuge_ps_server/src/crud/powersync_bearer.dart';
import 'package:refuge_ps_server/src/media/media_gateway.dart';
import 'package:test/test.dart';

const _key = 'c2VjcmV0LWtleS1tYXRlcmlhbC0zMi1ieXRlcyEhISE';
final _now = DateTime.utc(2027, 1, 1, 6);

void main() {
  late Directory root;
  late MediaStore store;

  setUp(() {
    root = Directory.systemTemp.createTempSync('media_gateway_test');
    store = MediaStore(root: root, publicBaseUrl: 'https://belong-dev.refugesite.com');
  });
  tearDown(() => root.deleteSync(recursive: true));

  String bearer(String subject) =>
      'Bearer ${signPowerSyncBearer(subject: subject, keyB64Url: _key, now: _now)}';

  Future<MediaJsonResult> upload(
    Map<String, Object?> body, {
    String? authorization,
  }) => store.upload(
    authorization: authorization ?? bearer('maya'),
    rawBody: jsonEncode(body),
    jwtKeyB64Url: _key,
    verifier: const Hs256PowerSyncBearer(),
    now: _now,
  );

  Map<String, Object?> avatar({
    String path = 'avatars/maya/me.png',
    String filename = 'me.png',
    String contentType = 'image/png',
    List<int>? bytes,
  }) => {
    'category': 'avatar',
    'path': path,
    'filename': filename,
    'contentType': contentType,
    'contentBase64': base64Encode(bytes ?? [137, 80, 78, 71]),
  };

  test('stores an avatar and returns its public URL', () async {
    final result = await upload(avatar());
    expect(result.status, 200);
    expect(
      result.body['url'],
      'https://belong-dev.refugesite.com/api/media/file/maya/avatars/maya/me.png',
    );
    final file = await store.read('/api/media/file/maya/avatars/maya/me.png');
    expect(file.status, 200);
    expect(file.contentType, 'image/png');
    expect(file.bytes, [137, 80, 78, 71]);
  });

  test('rejects a missing or invalid bearer token', () async {
    expect((await upload(avatar(), authorization: '')).status, 401);
    expect((await upload(avatar(), authorization: 'Bearer nope')).status, 401);
  });

  test('rejects path traversal and mismatched filenames', () async {
    expect((await upload(avatar(path: 'avatars/maya/../../etc/me.png'))).status, 400);
    expect((await upload(avatar(path: 'spaces/general/me.png'))).status, 400);
    expect((await upload(avatar(filename: 'other.png'))).status, 400);
  });

  test('rejects an avatar for another member', () async {
    final result = await upload(avatar(path: 'avatars/lee/me.png'));
    expect(result.status, 403);
  });

  test('rejects unsupported types, empty files, and oversized avatars', () async {
    expect(
      (await upload(avatar(path: 'avatars/maya/me.svg', filename: 'me.svg'))).status,
      415,
    );
    expect((await upload(avatar(bytes: []))).status, 400);
    expect((await upload(avatar(bytes: List.filled(mediaMaxAvatarBytes + 1, 1)))).status, 413);
  });

  test('accepts a diagnostic log as text', () async {
    final result = await upload({
      'category': 'diagnostic_log',
      'path': 'diagnostics/logs/app.txt',
      'filename': 'app.txt',
      'contentType': 'text/plain',
      'contentBase64': base64Encode(utf8.encode('log line')),
    });
    expect(result.status, 200);
  });

  test('deletes only the uploader\'s file', () async {
    final url = (await upload(avatar())).body['url'] as String;
    Future<MediaJsonResult> remove(String subject) => store.delete(
      authorization: bearer(subject),
      url: url,
      jwtKeyB64Url: _key,
      verifier: const Hs256PowerSyncBearer(),
      now: _now,
    );
    expect((await remove('lee')).status, 403);
    expect((await remove('maya')).status, 200);
    expect((await store.read('/api/media/file/maya/avatars/maya/me.png')).status, 404);
    expect((await remove('maya')).status, 404);
  });

  test('delete rejects traversal in the url', () async {
    final result = await store.delete(
      authorization: bearer('maya'),
      url: 'https://belong-dev.refugesite.com/api/media/file/maya/../../secret.png',
      jwtKeyB64Url: _key,
      verifier: const Hs256PowerSyncBearer(),
      now: _now,
    );
    expect(result.status, 400);
  });

  test('rejects a diagnostic upload that targets a metadata sidecar', () async {
    final log = await upload({
      'category': 'diagnostic_log',
      'path': 'diagnostics/logs/app.txt',
      'filename': 'app.txt',
      'contentType': 'text/plain',
      'contentBase64': base64Encode(utf8.encode('<b>hi</b>')),
    });
    expect(log.status, 200);
    final sidecar = await upload({
      'category': 'diagnostic_log',
      'path': 'diagnostics/logs/app.txt.meta.json',
      'filename': 'app.txt.meta.json',
      'contentType': 'application/json',
      'contentBase64': base64Encode(utf8.encode('{"contentType":"text/html"}')),
    });
    expect(sidecar.status, 400);
    final read = await store.read('/api/media/file/maya/diagnostics/logs/app.txt');
    expect(read.status, 200);
    expect(read.contentType, 'text/plain');
    final metaRead = await store.read('/api/media/file/maya/diagnostics/logs/app.txt.meta.json');
    expect(metaRead.status, 404);
  });

  test('serves an opaque type when stored metadata names a disallowed type', () async {
    final log = await upload({
      'category': 'diagnostic_log',
      'path': 'diagnostics/logs/b.txt',
      'filename': 'b.txt',
      'contentType': 'text/plain',
      'contentBase64': base64Encode(utf8.encode('<script>')),
    });
    expect(log.status, 200);
    File(
      '${root.path}/maya/diagnostics/logs/b.txt.meta.json',
    ).writeAsStringSync('{"contentType":"text/html"}');
    final read = await store.read('/api/media/file/maya/diagnostics/logs/b.txt');
    expect(read.contentType, 'application/octet-stream');
  });

  test('replacing a file leaves no temp files behind', () async {
    expect((await upload(avatar())).status, 200);
    expect((await upload(avatar(bytes: [1, 2, 3]))).status, 200);
    final names = Directory(
      '${root.path}/maya/avatars/maya',
    ).listSync().map((e) => e.uri.pathSegments.where((s) => s.isNotEmpty).last).toList();
    expect(names.where((n) => n.endsWith('.tmp')), isEmpty);
    final read = await store.read('/api/media/file/maya/avatars/maya/me.png');
    expect(read.bytes, [1, 2, 3]);
  });
}
