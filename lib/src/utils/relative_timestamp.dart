/// Calm relative labels for posts, comments, and messages.
///
/// [now] is injectable so tests can freeze the clock. Future timestamps from
/// clock skew read as `Just now`. Older dates fall back to a short calendar
/// date such as `Dec 6` or `Dec 6, 2025`.
String formatRelativeTimestamp(DateTime timestamp, {DateTime? now}) {
  final clock = (now ?? DateTime.now()).toUtc();
  final instant = timestamp.toUtc();
  if (!instant.isBefore(clock)) return 'Just now';

  final delta = clock.difference(instant);
  if (delta.inSeconds < 60) return 'Just now';
  if (delta.inMinutes < 60) return '${delta.inMinutes}m ago';
  if (delta.inHours < 24) return '${delta.inHours}h ago';

  final dayDelta = _utcDay(clock).difference(_utcDay(instant)).inDays;
  if (dayDelta == 1) return 'Yesterday';
  if (dayDelta < 7) return '${dayDelta}d ago';
  return _shortDate(instant, clock);
}

DateTime _utcDay(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);

String _shortDate(DateTime instant, DateTime clock) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final monthDay = '${months[instant.month - 1]} ${instant.day}';
  return instant.year == clock.year ? monthDay : '$monthDay, ${instant.year}';
}
