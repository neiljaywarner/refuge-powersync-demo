// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_testing/refuge_testing.dart';
import 'package:refuge_ui/refuge_ui.dart';

import '../auth/auth_gateway.dart';
import '../features/feature_config.dart';
import '../features/member/member_profiles.dart';
import '../features/module_rail.dart';
import '../features/navigation/belong_bottom_nav.dart';
import '../sensory/large_text_home.dart';
import '../sensory/sensory_preferences.dart';
import '../sensory/sensory_settings_drawer.dart';
import '../tenant/tenant_pack.dart';
import 'demo_session.dart';
import 'feed/feed_widgets.dart';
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
    final mode = ref.watch(sensoryModeProvider);
    final fontScale = ref.watch(fontScaleProvider);
    final theme = Theme.of(context);
    final metrics = RefugeMetrics.of(context);
    final next = mode == SensoryMode.contrast
        ? SensoryMode.sage
        : SensoryMode.contrast;
    final sessionNotifier = ref.read(demoSessionProvider.notifier);
    final tab = ref.watch(belongTabProvider);
    final unread = ref.watch(unreadNotificationCountProvider);
    final emailController = useTextEditingController();
    final passwordController = useTextEditingController();
    final authError = useState<String?>(null);
    final signingIn = useState(false);

    return Scaffold(
      appBar: AppBar(
        title: Text(tenant.displayName, style: theme.textTheme.titleLarge),
        actions: [
          if (config.community && fontScale != FontScale.largest)
            signedIn
                ? MemberProfileButton(memberId: session.personaId)
                : Semantics(
                    identifier: RefugeSemantics.profileAvatarButton,
                    button: false,
                    label: 'Profile (sign in required)',
                    child: const IconButton(
                      onPressed: null,
                      tooltip: 'Sign in to open profile',
                      icon: Icon(Icons.person_outline),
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
          final scrollBody = SingleChildScrollView(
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
                        onPressed: () => persistSensoryMode(context, next),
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
                  Card(
                    child: Padding(
                      padding: metrics.pagePadding,
                      child: Column(
                        crossAxisAlignment: .stretch,
                        children: [
                          Text(
                            'Sign in required',
                            style: theme.textTheme.titleMedium,
                          ),
                          metrics.gapBox,
                          TextField(
                            controller: emailController,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'Email',
                            ),
                          ),
                          metrics.gapBox,
                          TextField(
                            controller: passwordController,
                            obscureText: true,
                            decoration: const InputDecoration(
                              labelText: 'Password',
                            ),
                          ),
                          if (authError.value != null) ...[
                            metrics.gapBox,
                            Text(
                              authError.value!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.error,
                              ),
                            ),
                          ],
                          metrics.gapBox,
                          FilledButton(
                            onPressed: signingIn.value
                                ? null
                                : () async {
                                    signingIn.value = true;
                                    authError.value = null;
                                    try {
                                      final uid = await ref
                                          .read(authGatewayProvider)
                                          .signInWithEmailAndPassword(
                                            email: emailController.text,
                                            password: passwordController.text,
                                          );
                                      sessionNotifier.selectPersona(
                                        personaIdForFirebaseUid(uid),
                                      );
                                    } on FormatException catch (e) {
                                      authError.value = e.message;
                                    } finally {
                                      signingIn.value = false;
                                    }
                                  },
                            child: Text(
                              signingIn.value ? 'Signing in...' : 'Sign in',
                            ),
                          ),
                        ],
                      ),
                    ),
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
                  const ModuleRail(),
                ],
                metrics.gapBox,
                const CalmMediaPost(),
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
                  if (config.community && signedIn)
                    MemberDirectoryPanel(viewerId: session.personaId)
                  else
                    const EmptyStateCard(
                      icon: Icons.search_rounded,
                      title: 'Search',
                      message: 'Community search lands in a later slice.',
                    ),
                ],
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
                if (signedIn && config.community) ...[
                  metrics.gapBox,
                  SanctuarySpaceHeader(
                    title: bundled.copy['spaceHeaderTitle'] ?? 'Notes',
                    subtitle: bundled.copy['spaceHeaderSubtitle'] ?? '',
                  ),
                  metrics.gapBox,
                  const FeedComposer(),
                  metrics.gapBox,
                  const FeedSortRow(),
                  metrics.gapBox,
                  const ToneFilterRow(),
                  metrics.gapBox,
                  if (session.visibleReflections.isEmpty)
                    const EmptyStateCard(
                      icon: Icons.notes_outlined,
                      title: 'No notes yet',
                      message: 'Send a note to see the double tap land once.',
                    )
                  else
                    for (final note in session.visibleReflections) ...[
                      ReflectionFeedCard(note: note),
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
                      metrics.gapBox,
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
              ? LargeTextHomeLayout(child: scrollBody)
              : scrollBody;
        },
      ),
      bottomNavigationBar: const BelongBottomNav(),
    );
  }
}
