/// Pure-Dart notification domain models, preferences, and deep-link parser
/// for server-backed member notices (Part of #98).
library;

/// A server-backed notification notice scoped to a tenant and member.
class NotificationNotice {
  /// Creates a notification notice.
  const NotificationNotice({
    required this.id,
    required this.tenantId,
    required this.memberId,
    required this.title,
    required this.body,
    required this.targetRoute,
    required this.isRead,
    required this.createdAt,
  });

  /// Unique notice identifier.
  final String id;

  /// Tenant slug/id for strict cross-tenant isolation.
  final String tenantId;

  /// Recipient member id.
  final String memberId;

  /// Short notice title.
  final String title;

  /// Calm notice body copy.
  final String body;

  /// Deep-link route (e.g., `/threads/123`, `/messages/456`).
  final String targetRoute;

  /// Whether the member has read this notice.
  final bool isRead;

  /// Creation timestamp.
  final DateTime createdAt;

  /// Returns a copy with [isRead] updated.
  NotificationNotice copyWith({bool? isRead}) => NotificationNotice(
    id: id,
    tenantId: tenantId,
    memberId: memberId,
    title: title,
    body: body,
    targetRoute: targetRoute,
    isRead: isRead ?? this.isRead,
    createdAt: createdAt,
  );
}

/// Calm notification preferences for a member.
class NotificationPreferences {
  /// Creates notification preferences.
  const NotificationPreferences({
    this.dmAlertsEnabled = true,
    this.quietHoursStartHour = 22,
    this.quietHoursEndHour = 7,
  });

  /// Whether direct-message push/email alerts are enabled.
  final bool dmAlertsEnabled;

  /// Local hour (0-23) when quiet hours begin.
  final int quietHoursStartHour;

  /// Local hour (0-23) when quiet hours end.
  final int quietHoursEndHour;

  /// Returns true if a DM push should be queued for this member.
  bool shouldQueueDmPush() => dmAlertsEnabled;
}

/// Parsed deep-link target from a notice's [NotificationNotice.targetRoute].
sealed class DeepLinkTarget {
  const DeepLinkTarget();
}

/// Opens a specific reflection thread.
class ThreadDeepLink extends DeepLinkTarget {
  /// Creates a thread deep link.
  const ThreadDeepLink(this.threadId);

  /// Target thread id.
  final String threadId;
}

/// Opens a specific direct message conversation.
class DirectMessageDeepLink extends DeepLinkTarget {
  /// Creates a direct message deep link.
  const DirectMessageDeepLink(this.conversationId);

  /// Target conversation id.
  final String conversationId;
}

/// Fallback when a route is unknown or empty.
class HomeDeepLink extends DeepLinkTarget {
  /// Creates a home deep link.
  const HomeDeepLink();
}

/// Parses a notification route string into a typed [DeepLinkTarget].
DeepLinkTarget parseDeepLinkTarget(String route) {
  final trimmed = route.trim();
  if (trimmed.startsWith('/threads/')) {
    final id = trimmed.substring('/threads/'.length);
    if (id.isNotEmpty) return ThreadDeepLink(id);
  }
  if (trimmed.startsWith('/messages/')) {
    final id = trimmed.substring('/messages/'.length);
    if (id.isNotEmpty) return DirectMessageDeepLink(id);
  }
  return const HomeDeepLink();
}

/// Filters notices to [tenantId] and counts unread items for the badge.
int unreadNoticeCount(
  Iterable<NotificationNotice> notices, {
  required String tenantId,
}) => notices.where((n) => n.tenantId == tenantId && !n.isRead).length;
