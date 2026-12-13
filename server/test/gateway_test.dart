import 'dart:convert';
import 'dart:io';

import 'package:refuge_powersync_gateway/gateway.dart';
import 'package:test/test.dart';

void main() {
  test('pbkdf2 matches the SHA-256 test vector', () {
    final encoded = encodePassword(
      'password',
      salt: 'salt'.codeUnits,
      iterations: 1,
    );
    expect(
      encoded,
      'pbkdf2-sha256\$1\$c2FsdA\$'
      '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b',
    );
  });

  test('demo password verifies and a different password does not', () {
    final encoded = encodePassword('demo-only');
    expect(verifyPassword('demo-only', encoded), isTrue);
    expect(verifyPassword('other-password', encoded), isFalse);
  });

  test('jwt round trip rejects a tampered signature', () {
    const key = 'c2VjcmV0LWtleS1tYXRlcmlhbC0zMi1ieXRlcyE';
    final token = signJwt(subject: 'maya', keyB64Url: key);
    final claims = verifyJwt(token: token, keyB64Url: key);
    expect(claims.subject, 'maya');
    expect(claims.audience, 'powersync');
    final parts = token.split('.');
    final decodedPayload =
        jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))))
            as Map;
    expect(decodedPayload['iat'], isA<int>());
    expect(
      decodedPayload['exp'] as int,
      greaterThan(decodedPayload['iat'] as int),
    );
    final tampered = '${parts[0]}.${parts[1]}.aaaa';
    expect(
      () => verifyJwt(token: tampered, keyB64Url: key),
      throwsA(isA<JwtException>()),
    );
  });

  test(
    'upsert keeps one row for a repeated id and blocks another author',
    () async {
      final store = MemoryGatewayStore()..seedDemoUsers(password: 'demo-only');
      final maya = await store.login(handle: 'maya', password: 'demo-only');
      expect(maya, isNotNull);
      const id = 'reflection-1';
      final first = await store.upsert(
        table: 'sanctuary_reflections',
        id: id,
        subject: maya!.id,
        values: {
          'space_id': 'space-1',
          'author_id': 'maya',
          'author_name': 'Maya',
          'body': 'A quiet note',
        },
      );
      final second = await store.upsert(
        table: 'sanctuary_reflections',
        id: id,
        subject: maya.id,
        values: {
          'space_id': 'space-1',
          'author_id': 'maya',
          'author_name': 'Maya',
          'body': 'A quiet note',
        },
      );
      expect(first.applied, 1);
      expect(second.applied, 1);
      expect(store.rowCount('sanctuary_reflections'), 1);

      final alex = await store.login(handle: 'alex', password: 'demo-only');
      expect(
        () => store.upsert(
          table: 'sanctuary_reflections',
          id: id,
          subject: alex!.id,
          values: {
            'space_id': 'space-1',
            'author_id': 'alex',
            'author_name': 'Alex',
            'body': 'Taken',
          },
        ),
        throwsA(isA<OwnershipException>()),
      );
      expect(
        store.rows('sanctuary_reflections').single['body'],
        'A quiet note',
      );
    },
  );

  test('a private message is visible only to its participants', () async {
    final store = MemoryGatewayStore()..seedDemoUsers(password: 'demo-only');
    final maya = (await store.login(handle: 'maya', password: 'demo-only'))!;
    final alex = (await store.login(handle: 'alex', password: 'demo-only'))!;
    await store.upsert(
      table: 'direct_messages',
      id: 'dm-1',
      subject: maya.id,
      values: {
        'sender_id': 'maya',
        'recipient_id': 'jordan',
        'sender_name': 'Maya',
        'body': 'Just between us',
      },
    );
    expect(
      store.visibleRows(table: 'direct_messages', subject: alex.id),
      isEmpty,
    );
    expect(
      store.visibleRows(table: 'direct_messages', subject: 'jordan'),
      hasLength(1),
    );
  });

  test('seeded persona hashes in the init script verify', () {
    final sql = File('../infra/postgres/01-init.sql').readAsStringSync();
    for (final id in ['maya', 'alex', 'jordan']) {
      final hash = encodePassword(
        'demo-only',
        salt: 'demo-$id'.codeUnits,
        iterations: 1000,
      );
      expect(sql.contains(hash), isTrue, reason: id);
    }
  });

  test('upsert sql is idempotent and keeps the owner clause', () {
    final plan = planUpsert(
      table: 'sanctuary_reflections',
      id: 'reflection-1',
      subject: 'maya',
      values: {
        'space_id': 'space-1',
        'author_id': 'maya',
        'author_name': 'Maya',
        'body': 'A quiet note',
      },
    );
    expect(plan.sql, contains('ON CONFLICT (id) DO UPDATE'));
    expect(plan.sql, contains('author_id = @subject'));
    expect(plan.parameters['id'], 'reflection-1');
    expect(plan.parameters['subject'], 'maya');
  });

  test(
    'malformed bearer token encoding throws JwtException while bad key fails loudly',
    () {
      const key = 'c2VjcmV0LWtleS1tYXRlcmlhbC0zMi1ieXRlcyE';
      final token = signJwt(subject: 'maya', keyB64Url: key);
      final parts = token.split('.');
      expect(
        () => verifyJwt(token: '${parts[0]}.${parts[1]}.!', keyB64Url: key),
        throwsA(isA<JwtException>()),
      );
      expect(
        () => verifyJwt(token: '${parts[0]}.!.${parts[2]}', keyB64Url: key),
        throwsA(isA<JwtException>()),
      );
      expect(
        () => verifyJwt(token: token, keyB64Url: '!'),
        throwsFormatException,
      );
    },
  );

  test(
    'partial edits plan an UPDATE preserving omitted columns and checking ownership',
    () {
      expect(
        isFullRow('sanctuary_reflections', const {'body': 'Edited'}),
        isFalse,
      );
      expect(
        isFullRow('sanctuary_reflections', const {
          'space_id': 'space-notes',
          'author_id': 'maya',
          'author_name': 'Maya',
          'body': 'Edited',
        }),
        isTrue,
      );
      final plan = planPatch(
        table: 'sanctuary_reflections',
        id: 'reflection-1',
        subject: 'maya',
        values: const {'body': 'Edited'},
      );
      expect(
        plan.sql,
        'UPDATE sanctuary_reflections SET body = @body WHERE id = @id AND sanctuary_reflections.author_id = @subject',
      );
      expect(plan.parameters, {
        'id': 'reflection-1',
        'subject': 'maya',
        'body': 'Edited',
      });
      expect(
        () => planPatch(
          table: 'sanctuary_reflections',
          id: 'reflection-1',
          subject: 'alex',
          values: const {'author_id': 'maya', 'body': 'Edited'},
        ),
        throwsA(isA<OwnershipException>()),
      );
    },
  );
}
