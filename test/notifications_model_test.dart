import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/features/notifications/notifications_model.dart';

void main() {
  group('NotificationNotice & unreadNoticeCount', () {
    test('counts only unread notices for the active tenant', () {
      final now = DateTime.utc(2026, 12, 16);
      final notices = [
        NotificationNotice(
          id: '1',
          tenantId: 'bema',
          memberId: 'm1',
          title: 'New DM',
          body: 'Hello',
          targetRoute: '/messages/c1',
          isRead: false,
          createdAt: now,
        ),
        NotificationNotice(
          id: '2',
          tenantId: 'bema',
          memberId: 'm1',
          title: 'Old notice',
          body: 'Read already',
          targetRoute: '/threads/t1',
          isRead: true,
          createdAt: now,
        ),
        NotificationNotice(
          id: '3',
          tenantId: 'belong',
          memberId: 'm1',
          title: 'Belong seed',
          body: 'Should be isolated',
          targetRoute: '/threads/t2',
          isRead: false,
          createdAt: now,
        ),
      ];

      expect(unreadNoticeCount(notices, tenantId: 'bema'), 1);
      expect(unreadNoticeCount(notices, tenantId: 'belong'), 1);
    });
  });

  group('NotificationPreferences', () {
    test('honors DM alert opt-out before queuing push', () {
      const optedIn = NotificationPreferences(dmAlertsEnabled: true);
      const optedOut = NotificationPreferences(dmAlertsEnabled: false);

      expect(optedIn.shouldQueueDmPush(), isTrue);
      expect(optedOut.shouldQueueDmPush(), isFalse);
    });
  });

  group('parseDeepLinkTarget', () {
    test('parses thread, message, and fallback routes', () {
      final thread = parseDeepLinkTarget('/threads/abc-123');
      expect(thread, isA<ThreadDeepLink>());
      expect((thread as ThreadDeepLink).threadId, 'abc-123');

      final dm = parseDeepLinkTarget('/messages/conv-9');
      expect(dm, isA<DirectMessageDeepLink>());
      expect((dm as DirectMessageDeepLink).conversationId, 'conv-9');

      expect(parseDeepLinkTarget('/unknown'), isA<HomeDeepLink>());
      expect(parseDeepLinkTarget(''), isA<HomeDeepLink>());
    });
  });
}
