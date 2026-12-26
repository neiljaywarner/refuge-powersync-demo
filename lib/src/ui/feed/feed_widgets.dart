// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../features/feature_config.dart';
import '../../features/navigation/belong_bottom_nav.dart';
import '../../moderation/moderation.dart';
import '../../spaces/feed_engagement.dart';
import '../../spaces/spaces_directory.dart';
import '../demo_session.dart';
import '../moderation/moderation_controls.dart';
import '../refuge_theme.dart';

void _clearDraftIfUnchanged(TextEditingController controller, String draft) {
  if (controller.text.trim() == draft) controller.clear();
}

/// Send button that blocks duplicate taps while [inFlight] is true.
class AsyncSingleSendButton extends StatelessWidget {
  /// Creates the button.
  const AsyncSingleSendButton({
    super.key,
    required this.inFlight,
    required this.onPressed,
    this.semanticLabel = 'Send',
    this.semanticHint,
    this.semanticsIdentifier,
  });

  /// True while the outbox write is still running.
  final bool inFlight;

  /// Invoked once per tap when not [inFlight].
  final VoidCallback? onPressed;

  /// Accessibility label.
  final String semanticLabel;

  /// Optional accessibility hint.
  final String? semanticHint;

  /// Optional black-box `Semantics.identifier` for Maestro and BDD.
  final String? semanticsIdentifier;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      identifier: semanticsIdentifier,
      button: true,
      enabled: !inFlight && onPressed != null,
      label: inFlight ? 'Sending' : semanticLabel,
      hint: semanticHint,
      excludeSemantics: true,
      onTap: inFlight ? null : onPressed,
      child: FilledButton(
        key: const Key('feed_composer_send'),
        onPressed: inFlight ? null : onPressed,
        child: inFlight
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Text('Send'),
      ),
    );
  }
}

/// Composer for a new reflection in the feed.
class FeedComposer extends ConsumerStatefulWidget {
  /// Creates the composer.
  const FeedComposer({super.key});

  @override
  ConsumerState<FeedComposer> createState() => _FeedComposerState();
}

class _FeedComposerState extends ConsumerState<FeedComposer> {
  final _controller = TextEditingController();
  var _expanded = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _controller.text.trim();
    if (body.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Write something before sending.')),
      );
      return;
    }
    final session = ref.read(demoSessionProvider);
    if (session.composerSendInFlight) return;
    final spaceId = ref.read(selectedSpaceIdProvider);
    await ref
        .read(demoSessionProvider.notifier)
        .postReflectionAsync(body, spaceId: spaceId);
    if (mounted) _clearDraftIfUnchanged(_controller, body);
  }

  @override
  Widget build(BuildContext context) {
    final inFlight = ref.watch(
      demoSessionProvider.select((s) => s.composerSendInFlight),
    );
    final mentions = mentionHandles(_controller.text);
    return Semantics(
      identifier: 'reflection_composer',
      button: true,
      label: 'Reflection composer',
      hint: 'Opens the reflection composer',
      explicitChildNodes: true,
      onTap: () => setState(() => _expanded = true),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: _expanded
                ? Semantics(
                    identifier: 'composer_collapse_button',
                    button: true,
                    label: 'Collapse',
                    hint: 'Hides the reflection composer field',
                    child: TextButton(
                      key: const Key('composer_collapse_button'),
                      onPressed: () => setState(() => _expanded = false),
                      child: const Text('Collapse'),
                    ),
                  )
                : Semantics(
                    identifier: 'composer_expand_button',
                    button: true,
                    label: 'Expand',
                    hint: 'Shows the reflection composer field',
                    child: TextButton(
                      key: const Key('composer_expand_button'),
                      onPressed: () => setState(() => _expanded = true),
                      child: const Text('Expand'),
                    ),
                  ),
          ),
          if (_expanded) ...[
            Semantics(
              identifier: 'reflection_composer_input',
              hint: 'Write a reflection for the feed',
              child: TextField(
                key: const Key('feed_composer_field'),
                controller: _controller,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: 'Share a reflection…',
                  border: OutlineInputBorder(),
                ),
                minLines: 1,
                maxLines: 4,
              ),
            ),
            if (mentions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Mentions: ${mentions.map((h) => '@$h').join(', ')}',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: AsyncSingleSendButton(
                inFlight: inFlight,
                onPressed: _send,
                semanticLabel: 'Publish reflection',
                semanticHint: 'Shares this reflection with the feed',
                semanticsIdentifier: 'publish_reflection_button',
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Sort options for the feed.
class FeedSortRow extends ConsumerWidget {
  /// Creates the row.
  const FeedSortRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sort = ref.watch(demoSessionProvider.select((s) => s.feedSort));
    final notifier = ref.read(demoSessionProvider.notifier);
    return Wrap(
      spacing: 8,
      children: [
        for (final option in FeedSort.values)
          ChoiceChip(
            key: Key('feed_sort_${option.name}'),
            label: Text(option.label),
            selected: sort == option,
            onSelected: (_) => notifier.setFeedSort(option),
          ),
      ],
    );
  }
}

/// Tone filter row for the feed.
class ToneFilterRow extends ConsumerWidget {
  /// Creates the row.
  const ToneFilterRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(demoSessionProvider.select((s) => s.toneFilter));
    final notifier = ref.read(demoSessionProvider.notifier);
    return Wrap(
      spacing: 8,
      children: [
        for (final option in ToneFilter.values)
          FilterChip(
            key: Key('feed_tone_${option.name}'),
            label: Text(option.label),
            selected: filter == option,
            onSelected: (_) => notifier.setToneFilter(option),
          ),
      ],
    );
  }
}

/// One reflection card with care, save, and delete affordances.
class ReflectionFeedCard extends ConsumerWidget {
  /// Creates a card for [note].
  const ReflectionFeedCard({super.key, required this.note});

  /// Reflection to render.
  final ReflectionNote note;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(demoSessionProvider);
    final notifier = ref.read(demoSessionProvider.notifier);
    final metrics = RefugeMetrics.of(context);
    final theme = Theme.of(context);
    final now = ref.read(demoClockProvider) ?? DateTime.now().toUtc();
    final careCount = session.careCounts[note.id] ?? 0;
    final replyCount = session.comments
        .where((comment) => comment.reflectionId == note.id)
        .length;
    final saved = session.savedIds.contains(note.id);
    final isAuthor = note.authorId == session.personaId;
    final config = ref.watch(featureConfigProvider);
    final commentsEnabled =
        config.showsComments &&
        config.syncTables.contains('sanctuary_comments');
    return Card(
      key: Key('reflection_card_${note.id}'),
      child: Padding(
        padding: metrics.pagePadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(note.body, style: theme.textTheme.bodyLarge),
            const SizedBox(height: 4),
            Text(
              note.createdAt != null
                  ? '${relativeTimestamp(note.createdAt!, now)} · by ${note.authorName}'
                  : 'by ${note.authorName}',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                Semantics(
                  identifier: 'care_reaction_${note.id}',
                  button: true,
                  label: 'Care ($careCount)',
                  child: TextButton(
                    key: Key('care_reaction_${note.id}'),
                    onPressed: () => notifier.toggleCare(note.id),
                    child: Text('Care ($careCount)'),
                  ),
                ),
                Semantics(
                  identifier: 'praying_reaction_${note.id}',
                  button: true,
                  label: '$careCount Praying',
                  hint: 'Adds or removes a praying reaction',
                  child: GestureDetector(
                    onLongPress: () => _showCareAffirmations(context, note),
                    child: TextButton(
                      onPressed: () => notifier.toggleCare(note.id),
                      child: Text('$careCount Praying'),
                    ),
                  ),
                ),
                Semantics(
                  identifier: 'support_reaction_${note.id}',
                  label: '0 Support',
                  child: const Text('0 Support'),
                ),
                Semantics(
                  identifier: 'save_reflection_${note.id}',
                  button: true,
                  hint: saved
                      ? 'Removes this reflection from saved'
                      : 'Saves this reflection for later',
                  child: Tooltip(
                    message: saved
                        ? 'Remove from Saved'
                        : 'Save for Later (Private)',
                    child: TextButton(
                      onPressed: () {
                        final wasSaved = saved;
                        final tabNotifier = ref.read(
                          belongTabProvider.notifier,
                        );
                        final savedVisible = ref.read(
                          savedForLaterVisibleProvider.notifier,
                        );
                        notifier.toggleSaved(note.id);
                        if (!wasSaved && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: const Text(
                                'Saved to your private Saved for Later space.',
                              ),
                              action: SnackBarAction(
                                label: 'View Saved',
                                onPressed: () {
                                  tabNotifier.state = BelongTab.home;
                                  savedVisible.state = true;
                                },
                              ),
                            ),
                          );
                        }
                      },
                      child: Text(saved ? 'Saved' : 'Save'),
                    ),
                  ),
                ),
                if (commentsEnabled)
                  Semantics(
                    button: true,
                    label: _replyCountLabel(replyCount),
                    child: TextButton(
                      onPressed: () =>
                          openReflectionThread(context, ref, note.id),
                      child: Text(_replyCountLabel(replyCount)),
                    ),
                  ),
                if (commentsEnabled)
                  Semantics(
                    button: true,
                    label: 'Thread',
                    child: TextButton(
                      onPressed: () =>
                          openReflectionThread(context, ref, note.id),
                      child: const Text('Thread'),
                    ),
                  ),
                if (isAuthor)
                  Semantics(
                    identifier: 'delete_own_reflection_button',
                    button: true,
                    label: 'Delete my reflection: ${note.body}',
                    hint: 'Removes this reflection from the feed',
                    child: Tooltip(
                      message: 'Delete my reflection: ${note.body}',
                      child: TextButton(
                        key: Key('delete_own_reflection_button_${note.id}'),
                        onPressed: () =>
                            _confirmDeleteReflection(context, ref, note),
                        child: const Text('Delete'),
                      ),
                    ),
                  )
                else ...[
                  Semantics(
                    identifier: 'report_reflection_${note.id}',
                    button: true,
                    hint: 'Opens a calm report sheet for this reflection',
                    child: TextButton(
                      key: Key('report_reflection_${note.id}'),
                      onPressed: () => showReportSheet(
                        context: context,
                        ref: ref,
                        kind: ReportedContentKind.reflection,
                        targetId: note.id,
                        authorId: note.authorId,
                      ),
                      child: const Text('Report'),
                    ),
                  ),
                  Semantics(
                    identifier: 'block_author_${note.authorId}',
                    button: true,
                    hint: 'Hides notes from this member',
                    child: TextButton(
                      key: Key('block_author_${note.authorId}'),
                      onPressed: () => ref
                          .read(moderationProvider.notifier)
                          .blockMember(
                            viewerId: session.personaId,
                            authorId: note.authorId,
                          ),
                      child: Text('Block ${note.authorName}'),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _replyCountLabel(int count) {
  if (count <= 0) return 'Reply';
  if (count == 1) return '1 Reply';
  return '$count Replies';
}

void _showCareAffirmations(BuildContext context, ReflectionNote note) {
  showModalBottomSheet<void>(
    context: context,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(child: Text('Care Affirmations')),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Text('Praying for ${note.authorName}'),
          ],
        ),
      ),
    ),
  );
}

/// Private saved reflections shown in place of the home feed.
class SavedForLaterPanel extends ConsumerWidget {
  /// Creates the saved list.
  const SavedForLaterPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(demoSessionProvider);
    final moderation = ref.watch(moderationProvider);
    final saved = [
      for (final note in session.reflections)
        if (session.savedIds.contains(note.id) &&
            !moderation.hidesAuthor(
              viewerId: session.personaId,
              authorId: note.authorId,
            ))
          note,
    ];
    return Semantics(
      identifier: 'saved_for_later_panel',
      container: true,
      label: 'Saved for Later',
      explicitChildNodes: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Saved for Later',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (saved.isEmpty) const Text('No saved reflections yet'),
          for (final note in saved) ...[
            Text('Saved from ${note.authorName}'),
            ReflectionFeedCard(note: note),
          ],
        ],
      ),
    );
  }
}

Future<void> _confirmDeleteReflection(
  BuildContext context,
  WidgetRef ref,
  ReflectionNote note,
) {
  final sessionNotifier = ref.read(demoSessionProvider.notifier);
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => Semantics(
      identifier: 'delete_own_reflection_dialog',
      namesRoute: true,
      label: 'Delete this reflection?',
      child: AlertDialog(
        title: const Text('Delete this reflection?'),
        content: Text(note.body),
        actions: [
          Semantics(
            identifier: 'delete_own_reflection_cancel_button',
            button: true,
            label: 'Cancel',
            child: TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
          ),
          Semantics(
            identifier: 'delete_own_reflection_confirm_button',
            button: true,
            label: 'Delete',
            child: TextButton(
              onPressed: () {
                sessionNotifier.deleteReflection(note.id);
                Navigator.of(dialogContext).pop();
              },
              child: const Text('Delete'),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Opens the thread sheet for [reflectionId].
void openReflectionThread(
  BuildContext context,
  WidgetRef ref,
  String reflectionId,
) {
  final config = ref.read(featureConfigProvider);
  if (!config.showsComments ||
      !config.syncTables.contains('sanctuary_comments')) {
    return;
  }
  ref.read(demoSessionProvider.notifier).openThread(reflectionId);
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => ReflectionThreadSheet(reflectionId: reflectionId),
  );
}

/// Bottom sheet for replies with its own async send guard.
class ReflectionThreadSheet extends ConsumerStatefulWidget {
  /// Creates the sheet.
  const ReflectionThreadSheet({super.key, required this.reflectionId});

  /// Parent reflection.
  final String reflectionId;

  @override
  ConsumerState<ReflectionThreadSheet> createState() =>
      _ReflectionThreadSheetState();
}

class _ReflectionThreadSheetState extends ConsumerState<ReflectionThreadSheet> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _controller.text.trim();
    if (body.isEmpty) return;
    final session = ref.read(demoSessionProvider);
    if (session.threadSendInFlight) return;
    await ref
        .read(demoSessionProvider.notifier)
        .postCommentAsync(reflectionId: widget.reflectionId, body: body);
    if (mounted) _clearDraftIfUnchanged(_controller, body);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(demoSessionProvider);
    final moderation = ref.watch(moderationProvider);
    final comments = session.comments
        .where((c) => c.reflectionId == widget.reflectionId)
        .where(
          (c) => !moderation.hidesAuthor(
            viewerId: session.personaId,
            authorId: c.authorId,
          ),
        )
        .toList();
    final inFlight = session.threadSendInFlight;
    final metrics = RefugeMetrics.of(context);
    final insetBottom = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.8;
    return Padding(
      padding: metrics.pagePadding.copyWith(bottom: insetBottom),
      child: SizedBox(
        height: maxHeight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Discussion & Replies',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  key: const Key('thread_sheet_close'),
                  tooltip: 'Close discussion',
                  onPressed: () {
                    ref.read(demoSessionProvider.notifier).closeThread();
                    Navigator.of(context).pop();
                  },
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Expanded(
              child: ListView.builder(
                itemCount: comments.length,
                itemBuilder: (context, index) {
                  final comment = comments[index];
                  final isAuthor = comment.authorId == session.personaId;
                  return ListTile(
                    title: Text(comment.body),
                    subtitle: comment.pending
                        ? const Text('Will send when online')
                        : Text(comment.authorName),
                    trailing: isAuthor
                        ? null
                        : TextButton(
                            key: Key('report_comment_${comment.id}'),
                            onPressed: () => showReportSheet(
                              context: context,
                              ref: ref,
                              kind: ReportedContentKind.comment,
                              targetId: comment.id,
                              authorId: comment.authorId,
                            ),
                            child: const Text('Report'),
                          ),
                  );
                },
              ),
            ),
            metrics.gapBox,
            Semantics(
              identifier: 'thread_composer_field',
              textField: true,
              label: 'Reply',
              child: TextField(
                key: const Key('thread_composer_field'),
                controller: _controller,
                decoration: const InputDecoration(
                  hintText: 'Share an unhurried, gentle thought',
                ),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: AsyncSingleSendButton(
                key: const Key('thread_composer_send'),
                inFlight: inFlight,
                onPressed: _send,
                semanticLabel: 'Send reply',
                semanticsIdentifier: 'thread_composer_send',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
