import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/data/deterministic_id.dart';

void main() {
  final at = DateTime.utc(2026, 12, 6, 20, 21, 40);

  test('the same minute and body produce one id', () {
    final first = deterministicId(
      authorId: 'maya',
      parentOrSpaceId: 'space-notes',
      body: '  A Quiet Note  ',
      at: at,
    );
    final second = deterministicId(
      authorId: 'maya',
      parentOrSpaceId: 'space-notes',
      body: 'a quiet note',
      at: at.add(const Duration(seconds: 10)),
    );
    expect(second, first);
    expect(
      first,
      matches(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      ),
    );
  });

  test('a different minute or body produces another id', () {
    final first = deterministicId(
      authorId: 'maya',
      parentOrSpaceId: 'space-notes',
      body: 'a quiet note',
      at: at,
    );
    final nextMinute = deterministicId(
      authorId: 'maya',
      parentOrSpaceId: 'space-notes',
      body: 'a quiet note',
      at: at.add(const Duration(minutes: 1)),
    );
    final otherBody = deterministicId(
      authorId: 'maya',
      parentOrSpaceId: 'space-notes',
      body: 'another note',
      at: at,
    );
    expect(nextMinute, isNot(first));
    expect(otherBody, isNot(first));
  });
}
