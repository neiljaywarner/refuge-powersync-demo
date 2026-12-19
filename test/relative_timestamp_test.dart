import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/utils/relative_timestamp.dart';

void main() {
  final now = DateTime.utc(2026, 12, 19, 15, 4, 5);

  group('formatRelativeTimestamp', () {
    test('uses Just now under one minute', () {
      expect(formatRelativeTimestamp(now, now: now), 'Just now');
      expect(
        formatRelativeTimestamp(
          now.subtract(const Duration(seconds: 59)),
          now: now,
        ),
        'Just now',
      );
    });

    test('uses minutes inside an hour', () {
      expect(
        formatRelativeTimestamp(
          now.subtract(const Duration(minutes: 1)),
          now: now,
        ),
        '1m ago',
      );
      expect(
        formatRelativeTimestamp(
          now.subtract(const Duration(minutes: 5)),
          now: now,
        ),
        '5m ago',
      );
      expect(
        formatRelativeTimestamp(
          now.subtract(const Duration(minutes: 59, seconds: 59)),
          now: now,
        ),
        '59m ago',
      );
    });

    test('uses hours inside a day', () {
      expect(
        formatRelativeTimestamp(
          now.subtract(const Duration(hours: 1)),
          now: now,
        ),
        '1h ago',
      );
      expect(
        formatRelativeTimestamp(
          now.subtract(const Duration(hours: 2)),
          now: now,
        ),
        '2h ago',
      );
      expect(
        formatRelativeTimestamp(
          now.subtract(const Duration(hours: 23, minutes: 59)),
          now: now,
        ),
        '23h ago',
      );
    });

    test('uses Yesterday for the previous calendar day', () {
      expect(
        formatRelativeTimestamp(DateTime.utc(2026, 12, 18, 8), now: now),
        'Yesterday',
      );
      expect(
        formatRelativeTimestamp(
          now.subtract(const Duration(hours: 24)),
          now: now,
        ),
        'Yesterday',
      );
    });

    test('uses day counts after yesterday and before a week', () {
      expect(
        formatRelativeTimestamp(DateTime.utc(2026, 12, 17, 15, 4, 5), now: now),
        '2d ago',
      );
      expect(
        formatRelativeTimestamp(DateTime.utc(2026, 12, 16, 15, 4, 5), now: now),
        '3d ago',
      );
      expect(
        formatRelativeTimestamp(DateTime.utc(2026, 12, 13, 15, 4, 5), now: now),
        '6d ago',
      );
    });

    test('uses a short date for older timestamps', () {
      expect(
        formatRelativeTimestamp(DateTime.utc(2026, 12, 12, 15, 4, 5), now: now),
        'Dec 12',
      );
      expect(
        formatRelativeTimestamp(DateTime.utc(2026, 11, 6, 9), now: now),
        'Nov 6',
      );
      expect(
        formatRelativeTimestamp(DateTime.utc(2025, 12, 6, 9), now: now),
        'Dec 6, 2025',
      );
    });

    test('treats future skew as Just now', () {
      expect(
        formatRelativeTimestamp(now.add(const Duration(seconds: 8)), now: now),
        'Just now',
      );
      expect(
        formatRelativeTimestamp(now.add(const Duration(days: 2)), now: now),
        'Just now',
      );
    });

    test('compares local and UTC instants on the same timeline', () {
      final localNow = DateTime(2026, 12, 19, 15, 4, 5);
      final fiveMinutesAgo = localNow.subtract(const Duration(minutes: 5));
      expect(
        formatRelativeTimestamp(fiveMinutesAgo.toUtc(), now: localNow),
        '5m ago',
      );
    });
  });
}
