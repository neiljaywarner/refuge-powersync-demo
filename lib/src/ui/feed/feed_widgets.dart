// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../features/feature_config.dart';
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
                  identifier: 'save_reflection_${note.id}',
                  button: true,
                  hint: saved
                      ? 'Removes this reflection from saved'
                      : 'Saves this reflection for later',
                  child: TextButton(
                    onPressed: () => notifier.toggleSaved(note.id),
                    child: Text(saved ? 'Saved' : 'Save'),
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
                        onPressed: () => notifier.deleteReflection(note.id),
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
                Text('Thread', style: Theme.of(context).textTheme.titleMedium),
                IconButton(
                  key: const Key('thread_sheet_close'),
                  tooltip: 'Close thread',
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
                decoration: const InputDecoration(hintText: 'Reply…'),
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
