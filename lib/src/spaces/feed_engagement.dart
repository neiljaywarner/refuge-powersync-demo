/// Pure feed sort, tone filter, timestamps, and care reactions for the demo.
///
/// Extract to `refuge_spaces` when the Forgejo package lands.
library;

/// How the reflection feed is ordered.
enum FeedSort {
  /// Newest `createdAt` first.
  newest('Newest'),

  /// Oldest `createdAt` first.
  oldest('Oldest'),

  /// Highest care reaction count first.
  mostCare('Most care'),

  /// Saved posts first, then newest.
  savedFirst('Saved first');

  const FeedSort(this.label);

  /// Chip label in the UI.
  final String label;
}

/// Tone lane filter for calmer browsing.
enum ToneFilter {
  /// No tone filter.
  all('All tones'),

  /// Posts tagged grateful.
  grateful('Grateful'),

  /// Posts tagged question.
  question('Question'),

  /// Posts tagged prayer.
  prayer('Prayer');

  const ToneFilter(this.label);

  /// Chip label in the UI.
  final String label;
}

/// Infers a [ToneFilter] from a leading tag like `[grateful]` in [body].
ToneFilter toneFromBody(String body) {
  final match = RegExp(r'^\s*\[([a-z]+)\]').firstMatch(body.trim());
  if (match == null) return ToneFilter.all;
  return switch (match.group(1)) {
    'grateful' => ToneFilter.grateful,
    'question' => ToneFilter.question,
    'prayer' => ToneFilter.prayer,
    _ => ToneFilter.all,
  };
}

/// Returns true when [filter] accepts [body].
bool toneMatches(String body, ToneFilter filter) =>
    filter == ToneFilter.all || toneFromBody(body) == filter;

/// Compact relative label such as `5m ago`.
String relativeTimestamp(DateTime createdAt, DateTime now) {
  final delta = now.difference(createdAt.toUtc());
  if (delta.inSeconds < 60) return 'just now';
  if (delta.inMinutes < 60) return '${delta.inMinutes}m ago';
  if (delta.inHours < 24) return '${delta.inHours}h ago';
  return '${delta.inDays}d ago';
}

/// Stable sort for feed cards. Does not mutate [items].
List<T> sortReflections<T>(
  List<T> items,
  FeedSort sort, {
  required Map<String, int> careCounts,
  required Set<String> savedIds,
  required DateTime Function(T item) createdAt,
  required String Function(T item) id,
}) {
  final tagged = <(T item, int index)>[
    for (var i = 0; i < items.length; i++) (items[i], i),
  ];
  int care(String rowId) => careCounts[rowId] ?? 0;
  int tieBreak((T, int) a, (T, int) b) => a.$2.compareTo(b.$2);
  int byNewest((T, int) a, (T, int) b) {
    final byTime = createdAt(b.$1).compareTo(createdAt(a.$1));
    return byTime != 0 ? byTime : tieBreak(a, b);
  }

  switch (sort) {
    case FeedSort.newest:
      tagged.sort(byNewest);
    case FeedSort.oldest:
      tagged.sort((a, b) {
        final byTime = createdAt(a.$1).compareTo(createdAt(b.$1));
        return byTime != 0 ? byTime : tieBreak(a, b);
      });
    case FeedSort.mostCare:
      tagged.sort((a, b) {
        final byCare = care(id(b.$1)).compareTo(care(id(a.$1)));
        if (byCare != 0) return byCare;
        return byNewest(a, b);
      });
    case FeedSort.savedFirst:
      tagged.sort((a, b) {
        final aSaved = savedIds.contains(id(a.$1));
        final bSaved = savedIds.contains(id(b.$1));
        if (aSaved != bSaved) return aSaved ? -1 : 1;
        return byNewest(a, b);
      });
  }
  return [for (final row in tagged) row.$1];
}

/// Toggles one care reaction per [userId] on [reflectionId].
({Map<String, int> counts, Map<String, String> mineByUser}) toggleCareReaction({
  required Map<String, int> counts,
  required Map<String, String> mineByUser,
  required String userId,
  required String reflectionId,
}) {
  final next = Map<String, int>.from(counts);
  final mine = Map<String, String>.from(mineByUser);
  final previous = mine[userId];
  if (previous == reflectionId) {
    mine.remove(userId);
    next[reflectionId] = (next[reflectionId] ?? 1) - 1;
    if ((next[reflectionId] ?? 0) <= 0) next.remove(reflectionId);
    return (counts: next, mineByUser: mine);
  }
  if (previous != null) {
    next[previous] = (next[previous] ?? 1) - 1;
    if ((next[previous] ?? 0) <= 0) next.remove(previous);
  }
  mine[userId] = reflectionId;
  next[reflectionId] = (next[reflectionId] ?? 0) + 1;
  return (counts: next, mineByUser: mine);
}

/// Detects @mention tokens for highlight in the composer preview.
List<String> mentionHandles(String body) => [
  for (final match in RegExp(r'@([a-z][a-z0-9_]*)').allMatches(body))
    match.group(1)!,
];
