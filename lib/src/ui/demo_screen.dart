// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_testing/refuge_testing.dart';
import 'package:refuge_ui/refuge_ui.dart';

import '../auth/auth_error.dart';
import '../auth/auth_session.dart';
import '../auth/firebase_persona_mapping.dart';
import '../courses/courses_panel.dart';
import '../feedback/about_tenant_dialog.dart';
import '../feedback/feedback_models.dart';
import '../feedback/vote_feedback_sheet.dart';
import '../features/feature_config.dart';
import '../features/member/member_profiles.dart';
import '../features/module_rail.dart';
import '../features/navigation/belong_bottom_nav.dart';
import '../features/notifications/notifications_panel.dart';
import '../moderation/moderation.dart';
import '../sensory/large_text_home.dart';
import '../sensory/sensory_preferences.dart';
import '../sensory/sensory_settings_drawer.dart';
import '../spaces/spaces_directory.dart';
import '../tenant/tenant_pack.dart';
import 'demo_session.dart';
import 'feed/feed_widgets.dart';
import 'moderation/moderation_controls.dart';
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
    final authSession = useState<AuthSession?>(null);
    final signedIn =
        ref.watch(demoSignedInProvider) ||
        (authSession.value?.isSignedIn ?? false);
    final session = ref.watch(demoSessionProvider);
    final moderation = ref.watch(moderationProvider);
    final mode = ref.watch(sensoryModeProvider);
    final fontScale = ref.watch(fontScaleProvider);
    final theme = Theme.of(context);
    final metrics = RefugeMetrics.of(context);
    final activeThemeId = mode == SensoryMode.clean
        ? 'active_sensory_theme_clean'
        : 'active_sensory_theme_sage';
    final sessionNotifier = ref.read(demoSessionProvider.notifier);
    final tab = ref.watch(belongTabProvider);
    final devChrome = ref.watch(devChromeEnabledProvider);
    final selectedSpaceId = ref.watch(selectedSpaceIdProvider);
    final feedReflections = [
      for (final note in filterReflectionsBySpace(
        reflections: session.visibleReflections,
        selectedSpaceId: selectedSpaceId,
      ))
        if (!moderation.hidesAuthor(
          viewerId: session.personaId,
          authorId: note.authorId,
        ))
          note,
    ];
    final inbox = [
      for (final message in session.messages)
        if (message.senderId == session.personaId ||
            message.recipientId == session.personaId)
          message,
    ];
    void openVoteFeedback() {
      final voteSession = VoteFeedbackSession(
        tenantId: tenant.slug,
        voterId: session.personaId,
      );
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (sheetContext) {
          final keyboardInset = MediaQuery.viewInsetsOf(sheetContext).bottom;
          final screenHeight = MediaQuery.sizeOf(sheetContext).height;
          final closedHeight = screenHeight * 0.85;
          final sheetHeight = keyboardInset > 0
              ? (screenHeight - keyboardInset).clamp(0.0, closedHeight)
              : closedHeight;
          return ProviderScope(
            overrides: [
              voteFeedbackSessionProvider.overrideWithValue(voteSession),
              voteFeedbackProvider.overrideWith(VoteFeedbackController.new),
            ],
            child: Padding(
              padding: .only(bottom: keyboardInset),
              child: SizedBox(
                height: sheetHeight,
                child: const VoteFeedbackSheet(),
              ),
            ),
          );
        },
      );
    }

    return Scaffold(
      appBar: AppBar(
        leading: Builder(
          builder: (context) => Semantics(
            identifier: 'sensory_settings_button',
            button: true,
            label: 'Sensory settings',
            excludeSemantics: true,
            onTap: () => Scaffold.of(context).openDrawer(),
            child: IconButton(
              tooltip: 'Sensory settings',
              icon: const Icon(Icons.tune),
              onPressed: () => Scaffold.of(context).openDrawer(),
            ),
          ),
        ),
        title: Text(tenant.displayName, style: theme.textTheme.titleLarge),
        actions: [
          if (fontScale != FontScale.largest)
            _AboutBelongButton(
              tenantName: tenant.displayName,
              copy: bundled.copy,
              iconOnly: true,
            ),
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
          if (devChrome && fontScale != FontScale.largest)
            Padding(
              padding: metrics.chipPadding,
              child: const Center(child: BuildFlavorChip()),
            ),
          if (devChrome)
            Padding(
              padding: metrics.chipPadding,
              child: Center(
                child: Semantics(
                  identifier: 'sync_status_chip',
                  button: true,
                  label: _syncChipLabel(session),
                  excludeSemantics: true,
                  onTap: () =>
                      sessionNotifier.setOffline(value: !session.offline),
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
            key: ValueKey(tab),
            padding: metrics.pagePadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (signedIn) const AccountPausedBanner(),
                if (fontScale == FontScale.largest) ...[
                  _LargeFontChrome(mode: mode),
                  metrics.gapBox,
                  _AboutBelongButton(
                    tenantName: tenant.displayName,
                    copy: bundled.copy,
                    iconOnly: false,
                  ),
                  metrics.gapBox,
                ],
                Semantics(
                  identifier: activeThemeId,
                  label: mode.label,
                  child: const SizedBox.shrink(),
                ),
                Wrap(
                  spacing: metrics.gap,
                  runSpacing: metrics.gap,
                  children: [
                    if (devChrome)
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
                      label: 'Theme',
                      hint: 'Opens the theme picker',
                      excludeSemantics: true,
                      onTap: () => _showSensoryThemePicker(context),
                      child: TextButton(
                        onPressed: () => _showSensoryThemePicker(context),
                        child: Text(
                          mode.label,
                          style: theme.textTheme.labelLarge,
                        ),
                      ),
                    ),
                  ],
                ),
                if (!signedIn)
                  _SignInWallCard(
                    onSignedIn: (result) {
                      authSession.value = result;
                      final uid = result.userId ?? result.email ?? '';
                      sessionNotifier.selectPersona(
                        personaIdForFirebaseUid(uid),
                      );
                    },
                  )
                else ...[
                  Semantics(
                    identifier: RefugeSemantics.feedTab,
                    header: true,
                    label: tenant.feedTitle,
                    excludeSemantics: true,
                    child: Text(
                      tenant.feedTitle,
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  const ModuleRail(),
                  metrics.gapBox,
                  if (tab == BelongTab.home &&
                      ref.watch(savedForLaterVisibleProvider))
                    const SavedForLaterPanel()
                  else if (tab == BelongTab.home) ...[
                    Text(
                      bundled.welcomeTitle,
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(
                      bundled.copy['welcomeBody'] ?? '',
                      style: theme.textTheme.bodyMedium,
                    ),
                    metrics.gapBox,
                    const WeeklyStudyCard(),
                    metrics.gapBox,
                    Semantics(
                      identifier: 'vote_feedback_button',
                      button: true,
                      label: 'Vote & Feedback',
                      excludeSemantics: true,
                      onTap: openVoteFeedback,
                      child: TextButton(
                        onPressed: openVoteFeedback,
                        child: Text(
                          'Vote & Feedback',
                          style: theme.textTheme.labelLarge,
                        ),
                      ),
                    ),
                    const CalmMediaPost(),
                    metrics.gapBox,
                    Text(
                      'Writing as ${ref.watch(memberProfilesProvider).byId[session.personaId]?.displayName ?? session.persona.label}',
                      style: theme.textTheme.titleSmall,
                    ),
                    metrics.gapBox,
                    const AccountSafetySection(),
                    if (config.courses) ...[
                      metrics.gapBox,
                      const CoursesPanel(),
                    ],
                    if (config.community) ...[
                      metrics.gapBox,
                      SanctuarySpaceHeader(
                        title: bundled.copy['spaceHeaderTitle'] ?? 'Notes',
                        subtitle: _publicSubtitle(
                          bundled.copy['spaceHeaderSubtitle'] ?? '',
                          devChrome: devChrome,
                        ),
                      ),
                      metrics.gapBox,
                      const SpacesDirectory(),
                      metrics.gapBox,
                      const FeedComposer(),
                      metrics.gapBox,
                      const FeedSortRow(),
                      metrics.gapBox,
                      const ToneFilterRow(),
                      metrics.gapBox,
                      if (feedReflections.isEmpty)
                        const EmptyStateCard(
                          icon: Icons.notes_outlined,
                          title: 'No notes yet',
                          message:
                              'Send a note to see the double tap land once.',
                        )
                      else
                        for (final note in feedReflections) ...[
                          ReflectionFeedCard(note: note),
                          if (config.showsComments)
                            for (final comment in session.comments.where(
                              (c) =>
                                  c.reflectionId == note.id &&
                                  !moderation.hidesAuthor(
                                    viewerId: session.personaId,
                                    authorId: c.authorId,
                                  ),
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
                      if (devChrome)
                        Semantics(
                          identifier: 'repeat_reflection_button',
                          button: true,
                          label: 'Send the same note twice',
                          excludeSemantics: true,
                          onTap: sessionNotifier.repeatReflection,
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
                  ],
                  if (tab == BelongTab.notifications)
                    const NotificationsPanel(),
                  if (tab == BelongTab.messages && config.messagesEnabled) ...[
                    if (inbox.isEmpty)
                      EmptyStateCard(
                        icon: Icons.mail_outline_rounded,
                        title: 'No messages yet',
                        message: devChrome
                            ? 'This demo keeps direct messages on the device.'
                            : 'Messages with neighbors appear here.',
                      ),
                    if (inbox.isNotEmpty)
                      for (final message in inbox)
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
                    const Text('Community search lands in a later slice.'),
                    metrics.gapBox,
                    if (config.community) ...[
                      _CommunityPostSearch(
                        reflections: [
                          for (final note in session.visibleReflections)
                            if (!moderation.hidesAuthor(
                              viewerId: session.personaId,
                              authorId: note.authorId,
                            ))
                              note,
                        ],
                      ),
                      metrics.gapBox,
                      MemberDirectoryPanel(viewerId: session.personaId),
                    ] else
                      const EmptyStateCard(
                        icon: Icons.search_rounded,
                        title: 'Search',
                        message: 'Community search lands in a later slice.',
                      ),
                  ],
                ],
                if (devChrome) ...[
                  metrics.gapBox,
                  Semantics(
                    identifier: 'sync_inspector_button',
                    button: true,
                    label: 'Sync inspector',
                    excludeSemantics: true,
                    onTap: () => _showSyncInspector(context, session),
                    child: TextButton(
                      onPressed: () => _showSyncInspector(context, session),
                      child: Text(
                        'Sync inspector',
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                  ),
                  for (final entry in session.crud)
                    Text(entry.line, style: theme.textTheme.bodySmall),
                  for (final dead in session.deadLetters) ...[
                    Text(dead.line, style: theme.textTheme.bodySmall),
                    if (!dead.isLocalError && dead.inspectorMessage.isNotEmpty)
                      Text(
                        dead.inspectorMessage,
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ],
              ],
            ),
          );
          return fontScale == FontScale.largest
              ? LargeTextHomeLayout(key: ValueKey(tab), child: scrollBody)
              : scrollBody;
        },
      ),
      bottomNavigationBar: const BelongBottomNav(),
    );
  }
}

String _syncChipLabel(DemoSession session) {
  final pending = session.effectivePendingCount;
  return switch (session.effectiveSyncState) {
    SyncHealthState.live =>
      pending > 0 ? 'Live · $pending queued' : 'Live · Synced',
    SyncHealthState.syncing =>
      pending > 0 ? 'Syncing ($pending)...' : 'Syncing...',
    SyncHealthState.offline =>
      pending > 0 ? 'Offline · $pending queued' : 'Offline Queue',
  };
}

String _publicSubtitle(String subtitle, {required bool devChrome}) {
  if (devChrome || !isDevDisclaimer(subtitle)) return subtitle;
  return '';
}

void _showSyncInspector(BuildContext context, DemoSession session) {
  showModalBottomSheet<void>(
    context: context,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      final metrics = RefugeMetrics.of(sheetContext);
      return SafeArea(
        child: ListView(
          padding: metrics.pagePadding,
          children: [
            Text('Sync inspector', style: theme.textTheme.titleMedium),
            metrics.gapBox,
            if (session.crud.isEmpty && session.deadLetters.isEmpty)
              Text('Nothing queued.', style: theme.textTheme.bodyMedium),
            for (final entry in session.crud)
              Text(entry.line, style: theme.textTheme.bodySmall),
            for (final dead in session.deadLetters) ...[
              Text(dead.line, style: theme.textTheme.bodySmall),
              if (!dead.isLocalError && dead.inspectorMessage.isNotEmpty)
                Text(dead.inspectorMessage, style: theme.textTheme.bodySmall),
            ],
          ],
        ),
      );
    },
  );
}

void _showSensoryThemePicker(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    builder: (sheetContext) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              identifier: 'sensory_theme_sage',
              button: true,
              label: SensoryMode.sage.label,
              hint: 'Applies the calm sage theme',
              child: ListTile(
                title: Text(SensoryMode.sage.label),
                onTap: () {
                  persistSensoryMode(sheetContext, SensoryMode.sage);
                  Navigator.of(sheetContext).pop();
                },
              ),
            ),
            Semantics(
              identifier: 'sensory_theme_clean',
              button: true,
              label: SensoryMode.clean.label,
              hint: 'Applies the clean light theme',
              child: ListTile(
                title: Text(SensoryMode.clean.label),
                onTap: () {
                  persistSensoryMode(sheetContext, SensoryMode.clean);
                  Navigator.of(sheetContext).pop();
                },
              ),
            ),
            Semantics(
              identifier: 'sensory_theme_contrast',
              button: true,
              label: SensoryMode.contrast.label,
              hint: 'Applies the high contrast theme',
              child: ListTile(
                title: Text(SensoryMode.contrast.label),
                onTap: () {
                  persistSensoryMode(sheetContext, SensoryMode.contrast);
                  Navigator.of(sheetContext).pop();
                },
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _CommunityPostSearch extends StatefulWidget {
  const _CommunityPostSearch({required this.reflections});

  final List<ReflectionNote> reflections;

  @override
  State<_CommunityPostSearch> createState() => _CommunityPostSearchState();
}

class _CommunityPostSearchState extends State<_CommunityPostSearch> {
  var _query = '';

  @override
  Widget build(BuildContext context) {
    final needle = _query.trim().toLowerCase();
    final matches = [
      for (final note in widget.reflections)
        if (needle.isNotEmpty && note.body.toLowerCase().contains(needle)) note,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          identifier: 'community_search_text_field',
          textField: true,
          label: 'Search posts',
          hint: 'Search posts',
          child: TextField(
            key: const Key('community_search_text_field'),
            decoration: const InputDecoration(
              hintText: 'Search posts',
              labelText: 'Search posts',
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        if (needle.isNotEmpty && matches.isEmpty) ...[
          const SizedBox(height: 8),
          const Text('No matching community posts found.'),
        ],
        for (final note in matches)
          ListTile(title: Text(note.body), subtitle: Text(note.authorName)),
      ],
    );
  }
}

class _LargeFontChrome extends ConsumerWidget {
  const _LargeFontChrome({required this.mode});

  final SensoryMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Wrap(
      spacing: 8,
      children: [
        Semantics(
          identifier: 'large_font_open_drawer_button',
          button: true,
          label: 'Open comfort settings',
          hint: 'Opens the comfort settings drawer',
          child: TextButton(
            onPressed: () => Scaffold.of(context).openDrawer(),
            child: const Text('Comfort settings'),
          ),
        ),
        Semantics(
          identifier: 'large_font_share_thought_button',
          button: true,
          label: 'Share a thought',
          hint: 'Moves to the reflection composer',
          child: TextButton(
            onPressed: () {
              ref.read(savedForLaterVisibleProvider.notifier).state = false;
              ref.read(belongTabProvider.notifier).state = BelongTab.home;
            },
            child: const Text('Share a thought'),
          ),
        ),
        Semantics(
          identifier: 'home_high_contrast_toggle_button',
          button: true,
          label: 'High contrast',
          hint: 'Turns the high contrast theme on or off',
          child: TextButton(
            onPressed: () => persistSensoryMode(
              context,
              mode == SensoryMode.contrast
                  ? SensoryMode.sage
                  : SensoryMode.contrast,
            ),
            child: const Text('High contrast'),
          ),
        ),
      ],
    );
  }
}

class _AboutBelongButton extends StatelessWidget {
  const _AboutBelongButton({
    required this.tenantName,
    required this.copy,
    required this.iconOnly,
  });

  final String tenantName;
  final Map<String, String> copy;
  final bool iconOnly;

  @override
  Widget build(BuildContext context) {
    void openAbout() => showAboutTenantDialog(
      context,
      tenantName: tenantName,
      buildStamp: '0.1.0',
      copy: copy,
      showSensoryControls: true,
    );
    return Semantics(
      identifier: 'about_belong_info_button',
      button: true,
      label: 'About $tenantName',
      child: iconOnly
          ? IconButton(
              tooltip: 'About $tenantName',
              onPressed: openAbout,
              icon: const Icon(Icons.info_outline),
            )
          : TextButton(
              onPressed: openAbout,
              child: Text(
                'About $tenantName',
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
    );
  }
}

class _SignInWallCard extends HookConsumerWidget {
  const _SignInWallCard({required this.onSignedIn});

  final ValueChanged<AuthSession> onSignedIn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final metrics = RefugeMetrics.of(context);
    final emailController = useTextEditingController();
    final passwordController = useTextEditingController();
    final errorMessage = useState<String?>(null);
    final busy = useState(false);

    Future<void> submit() async {
      final email = emailController.text.trim();
      final password = passwordController.text;
      if (email.isEmpty || !email.contains('@')) {
        errorMessage.value = const AuthErrorCopy.tenantDefault().messageFor(
          .invalidEmail,
        );
        return;
      }
      if (password.isEmpty) {
        errorMessage.value = const AuthErrorCopy.tenantDefault().messageFor(
          .wrongPassword,
        );
        return;
      }
      busy.value = true;
      errorMessage.value = null;
      try {
        final session = await ref
            .read(authGatewayProvider)
            .signInWithEmail(email, password);
        if (!context.mounted) return;
        onSignedIn(session);
      } on AuthException catch (error) {
        if (!context.mounted) return;
        errorMessage.value = const AuthErrorCopy.tenantDefault()
            .messageForException(error);
      } catch (_) {
        if (!context.mounted) return;
        errorMessage.value = const AuthErrorCopy.tenantDefault().messageFor(
          .unknown,
        );
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return Semantics(
      identifier: 'sign_in_wall',
      container: true,
      label: 'Sign in required',
      explicitChildNodes: true,
      child: Card(
        child: Padding(
          padding: metrics.pagePadding,
          child: Column(
            crossAxisAlignment: .stretch,
            children: [
              Text('Sign in required', style: theme.textTheme.titleMedium),
              metrics.gapBox,
              Semantics(
                identifier: 'sign_in_email_field',
                textField: true,
                label: 'Email',
                hint: 'Enter the email address for this community account',
                child: TextField(
                  key: const Key('sign_in_email_field'),
                  controller: emailController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email'),
                ),
              ),
              metrics.gapBox,
              Semantics(
                identifier: 'sign_in_password_field',
                textField: true,
                label: 'Password',
                hint: 'Enter the password for this community account',
                child: TextField(
                  key: const Key('sign_in_password_field'),
                  controller: passwordController,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Password'),
                ),
              ),
              if (errorMessage.value != null) ...[
                metrics.gapBox,
                Semantics(
                  identifier: 'sign_in_error_message',
                  liveRegion: true,
                  label: errorMessage.value,
                  child: Text(
                    errorMessage.value!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              ],
              metrics.gapBox,
              Semantics(
                identifier: 'sign_in_submit_button',
                button: true,
                enabled: !busy.value,
                label: busy.value ? 'Signing in' : 'Sign in',
                hint: 'Signs in with the email and password above',
                child: FilledButton(
                  key: const Key('sign_in_submit_button'),
                  onPressed: busy.value ? null : submit,
                  child: Text(busy.value ? 'Signing in...' : 'Sign in'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
