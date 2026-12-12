// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_core/refuge_core.dart';
import 'package:refuge_ui/refuge_ui.dart';

import '../features/feature_config.dart';
import '../features/member/member_profiles.dart';
import '../features/module_rail.dart';
import '../features/navigation/belong_bottom_nav.dart';
import 'demo_session.dart';
import 'refuge_theme.dart';

/// refuge_ui demo home. Paint comes from the active theme.
class RefugeDemoScreen extends HookConsumerWidget {
  /// Creates the demo home.
  const RefugeDemoScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(featureConfigProvider);
    final session = ref.watch(demoSessionProvider);
    final mode = ref.watch(sensoryModeProvider);
    final theme = Theme.of(context);
    final metrics = RefugeMetrics.of(context);
    final next = mode == SensoryMode.contrast
        ? SensoryMode.sage
        : SensoryMode.contrast;
    final sessionNotifier = ref.read(demoSessionProvider.notifier);
    final tab = ref.watch(belongTabProvider);
    final unread = ref.watch(unreadNotificationCountProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          DemoFlavor.bemademo.communityName,
          style: theme.textTheme.titleLarge,
        ),
        actions: [
          if (config.community)
            MemberProfileButton(memberId: session.personaId),
          Padding(
            padding: metrics.chipPadding,
            child: Center(
              child: LiveSyncStatusChip(
                state: session.offline
                    ? SyncHealthState.offline
                    : SyncHealthState.live,
                pendingCount: session.offline ? session.crud.length : 0,
                onTap: () =>
                    sessionNotifier.setOffline(value: !session.offline),
              ),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: metrics.pagePadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: metrics.gap,
              runSpacing: metrics.gap,
              children: [
                for (final person in demoPeople)
                  TextButton(
                    onPressed: () => sessionNotifier.selectPersona(person.id),
                    child: Text(
                      person.label,
                      style: theme.textTheme.labelLarge,
                    ),
                  ),
                TextButton(
                  onPressed: () =>
                      ref.read(sensoryModeProvider.notifier).state = next,
                  child: Text(next.label, style: theme.textTheme.labelLarge),
                ),
              ],
            ),
            metrics.gapBox,
            const ModuleRail(),
            if (tab == BelongTab.notifications) ...[
              metrics.gapBox,
              EmptyStateCard(
                icon: Icons.notifications_none_rounded,
                title: unread == 0 ? 'No notifications yet' : '$unread unread',
                message: 'This demo keeps the count on the device.',
              ),
            ],
            if (tab == BelongTab.search && config.community) ...[
              metrics.gapBox,
              MemberDirectoryPanel(viewerId: session.personaId),
            ],
            if (tab == BelongTab.home) ...[
              metrics.gapBox,
              Text(
                'Writing as ${ref.watch(memberProfilesProvider).byId[session.personaId]?.displayName ?? session.persona.label}',
                style: theme.textTheme.titleSmall,
              ),
              if (config.courses) ...[
                metrics.gapBox,
                const EmptyStateCard(
                  icon: Icons.menu_book_outlined,
                  title: 'No courses yet',
                  message:
                      'The courses module is on. This demo has no course rows.',
                ),
              ],
              if (config.community) ...[
                metrics.gapBox,
                const SanctuarySpaceHeader(
                  title: 'Notes',
                  subtitle:
                      'Reflections stay on this device until the gateway accepts them.',
                ),
                metrics.gapBox,
                if (session.reflections.isEmpty)
                  const EmptyStateCard(
                    icon: Icons.notes_outlined,
                    title: 'No notes yet',
                    message: 'Send a note to see the double tap land once.',
                  )
                else
                  for (final note in session.reflections) ...[
                    ListTile(
                      contentPadding: metrics.chipPadding,
                      title: Text(note.body, style: theme.textTheme.bodyLarge),
                      subtitle: Text(
                        'by ${note.authorName}',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                    if (config.showsComments)
                      for (final comment in session.comments.where(
                        (c) => c.reflectionId == note.id,
                      ))
                        Padding(
                          padding: metrics.nestedPadding,
                          child: Text(
                            comment.body,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                  ],
                TextButton(
                  onPressed: sessionNotifier.repeatReflection,
                  child: Text(
                    'Send the same note twice',
                    style: theme.textTheme.labelLarge,
                  ),
                ),
                if (config.showsComments)
                  TextButton(
                    onPressed: sessionNotifier.addReply,
                    child: Text(
                      'Add a reply',
                      style: theme.textTheme.labelLarge,
                    ),
                  ),
              ],
            ],
            if ((tab == BelongTab.home || tab == BelongTab.messages) &&
                config.messagesEnabled) ...[
              metrics.gapBox,
              for (final message in session.messages)
                Text(message.body, style: theme.textTheme.bodyLarge),
              TextButton(
                onPressed: sessionNotifier.sendMessage,
                child: Text(
                  'Send a message',
                  style: theme.textTheme.labelLarge,
                ),
              ),
            ],
            metrics.gapBox,
            Text('Sync inspector', style: theme.textTheme.titleSmall),
            for (final entry in session.crud)
              Text(entry.line, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
      bottomNavigationBar: const BelongBottomNav(),
    );
  }
}
