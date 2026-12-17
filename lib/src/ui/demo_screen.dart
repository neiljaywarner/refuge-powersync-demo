// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_testing/refuge_testing.dart';
import 'package:refuge_ui/refuge_ui.dart';

import '../features/feature_config.dart';
import '../features/module_rail.dart';
import '../features/navigation/belong_bottom_nav.dart';
import '../sensory/large_text_home.dart';
import '../sensory/sensory_preferences.dart';
import '../sensory/sensory_settings_drawer.dart';
import '../tenant/tenant_pack.dart';
import 'demo_session.dart';
import 'refuge_theme.dart';

/// refuge_ui demo home. Paint comes from the active theme.
class RefugeDemoScreen extends HookConsumerWidget {
  /// Creates the demo home.
  const RefugeDemoScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(featureConfigProvider);
    final tenant = ref.watch(tenantPackProvider);
    final bundled = ref.watch(bundledTenantPackProvider);
    final signedIn = ref.watch(demoSignedInProvider);
    final session = ref.watch(demoSessionProvider);
    final fontScale = ref.watch(fontScaleProvider);
    final mode = ref.watch(sensoryModeProvider);
    final next = SensoryMode.values[(mode.index + 1) % SensoryMode.values.length];
    final theme = Theme.of(context);
    final metrics = RefugeMetrics.of(context);
    final sessionNotifier = ref.read(demoSessionProvider.notifier);
    final tab = ref.watch(belongTabProvider);
    final unread = ref.watch(unreadNotificationCountProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(tenant.displayName, style: theme.textTheme.titleLarge),
        actions: [
          Semantics(
            identifier: RefugeSemantics.profileAvatarButton,
            button: signedIn,
            label: signedIn ? 'Profile' : 'Profile (sign in required)',
            child: IconButton(
              onPressed: signedIn
                  ? () => ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Profile sheet lands in a later slice.'),
                      ),
                    )
                  : null,
              tooltip: signedIn ? 'Profile' : 'Sign in to open profile',
              icon: const Icon(Icons.person_outline),
            ),
          ),
          if (fontScale != FontScale.largest)
            Padding(
              padding: metrics.chipPadding,
              child: const Center(child: BuildFlavorChip()),
            ),
          Padding(
            padding: metrics.chipPadding,
            child: Center(
              child: Semantics(
                identifier: 'sync_status_chip',
                child: LiveSyncStatusChip(
                  state: session.effectiveSyncState,
                  pendingCount: session.effectivePendingCount,
                  onTap: () =>
                      sessionNotifier.setOffline(value: !session.offline),
                ),
              ),
            ),
          ),
        ],
      ),
      drawer: const SensorySettingsDrawer(),
      body: Builder(
        builder: (context) {
          final body = SingleChildScrollView(
            padding: metrics.pagePadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: metrics.gap,
                  runSpacing: metrics.gap,
                  children: [
                    for (final person in demoPeople)
                      Semantics(
                        identifier: 'persona_${person.id}',
                        child: TextButton(
                          onPressed: () =>
                              sessionNotifier.selectPersona(person.id),
                          child: Text(
                            person.label,
                            style: theme.textTheme.labelLarge,
                          ),
                        ),
                      ),
                    Semantics(
                      identifier: RefugeSemantics.sensoryThemeToggleButton,
                      button: true,
                      label: 'Sensory theme',
                      child: TextButton(
                        onPressed: () =>
                            ref.read(sensoryModeProvider.notifier).state = next,
                        child: Text(
                          next.label,
                          style: theme.textTheme.labelLarge,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(bundled.welcomeTitle, style: theme.textTheme.titleMedium),
                Text(
                  bundled.copy['welcomeBody'] ?? '',
                  style: theme.textTheme.bodyMedium,
                ),
                metrics.gapBox,
                const WeeklyStudyCard(),
                metrics.gapBox,
                if (!signedIn)
                  EmptyStateCard(
                    icon: Icons.login_rounded,
                    title: 'Sign in required',
                    message:
                        'Maestro signed-in fixtures use demoSignedInProvider.',
                  )
                else ...[
                  if (tab == BelongTab.home)
                    Semantics(
                      identifier: RefugeSemantics.feedTab,
                      header: true,
                      label: tenant.feedTitle,
                      child: Text(
                        tenant.feedTitle,
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                  metrics.gapBox,
                  const CalmMediaPost(),
                  metrics.gapBox,
                  const ModuleRail(),
                ],
                if (tab == BelongTab.notifications) ...[
                  metrics.gapBox,
                  EmptyStateCard(
                    icon: Icons.notifications_none_rounded,
                    title: unread == 0
                        ? 'No notifications yet'
                        : '$unread unread',
                    message: 'This demo keeps the count on the device.',
                  ),
                ],
                if (tab == BelongTab.messages &&
                    config.messagesEnabled &&
                    signedIn) ...[
                  metrics.gapBox,
                  if (session.messages.isEmpty)
                    const EmptyStateCard(
                      icon: Icons.mail_outline_rounded,
                      title: 'No messages yet',
                      message: 'This demo keeps direct messages on the device.',
                    ),
                  if (session.messages.isNotEmpty)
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
                if (tab == BelongTab.search) ...[
                  metrics.gapBox,
                  const EmptyStateCard(
                    icon: Icons.search_rounded,
                    title: 'Search',
                    message: 'Community search lands in a later slice.',
                  ),
                ],
                metrics.gapBox,
                Text(
                  'Writing as ${session.persona.label}',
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
                if (signedIn && config.community) ...[
                  metrics.gapBox,
                  SanctuarySpaceHeader(
                    title: bundled.copy['spaceHeaderTitle'] ?? 'Notes',
                    subtitle: bundled.copy['spaceHeaderSubtitle'] ?? '',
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
                        title: Text(
                          note.body,
                          style: theme.textTheme.bodyLarge,
                        ),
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
                  Semantics(
                    identifier: RefugeSemantics.reflectionComposer,
                    button: true,
                    label: 'Reflection composer',
                    child: TextButton(
                      onPressed: sessionNotifier.repeatReflection,
                      child: Text(
                        'Send the same note twice',
                        style: theme.textTheme.labelLarge,
                      ),
                    ),
                  ),
                  if (config.showsComments)
                    Semantics(
                      identifier: 'add_reply_button',
                      child: TextButton(
                        onPressed: sessionNotifier.addReply,
                        child: Text(
                          'Add a reply',
                          style: theme.textTheme.labelLarge,
                        ),
                      ),
                    ),
                ],
                metrics.gapBox,
                Text('Sync inspector', style: theme.textTheme.titleSmall),
                for (final entry in session.crud)
                  Text(entry.line, style: theme.textTheme.bodySmall),
                for (final dead in session.deadLetters)
                  Text(dead.line, style: theme.textTheme.bodySmall),
              ],
            ),
          );
          return fontScale == FontScale.largest
              ? LargeTextHomeLayout(child: body)
              : body;
        },
      ),
      bottomNavigationBar: const BelongBottomNav(),
    );
  }
}

class _DemoHomeBody extends StatelessWidget {
  const _DemoHomeBody({
    required this.config,
    required this.session,
    required this.sessionNotifier,
    required this.tab,
    required this.unread,
    required this.metrics,
    required this.theme,
  });

  final FeatureConfig config;
  final DemoSession session;
  final DemoSessionNotifier sessionNotifier;
  final BelongTab tab;
  final int unread;
  final RefugeMetrics metrics;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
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
                child: Text(person.label, style: theme.textTheme.labelLarge),
              ),
          ],
        ),
        metrics.gapBox,
        const CalmMediaPost(),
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
        metrics.gapBox,
        Text(
          'Writing as ${session.persona.label}',
          style: theme.textTheme.titleSmall,
        ),
        if (config.courses) ...[
          metrics.gapBox,
          const EmptyStateCard(
            icon: Icons.menu_book_outlined,
            title: 'No courses yet',
            message: 'The courses module is on. This demo has no course rows.',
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
              child: Text('Add a reply', style: theme.textTheme.labelLarge),
            ),
        ],
        if (config.messagesEnabled) ...[
          metrics.gapBox,
          for (final message in session.messages)
            Text(message.body, style: theme.textTheme.bodyLarge),
          TextButton(
            onPressed: sessionNotifier.sendMessage,
            child: Text('Send a message', style: theme.textTheme.labelLarge),
          ),
        ],
        metrics.gapBox,
        Text('Sync inspector', style: theme.textTheme.titleSmall),
        for (final entry in session.crud)
          Text(entry.line, style: theme.textTheme.bodySmall),
      ],
    ),
  );
}
