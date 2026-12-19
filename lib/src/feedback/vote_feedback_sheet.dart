// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../ui/refuge_theme.dart';
import 'feedback_models.dart';

/// Tenant-neutral Vote & Feedback sheet with feature votes and private notes.
class VoteFeedbackSheet extends HookConsumerWidget {
  /// Creates the sheet body.
  const VoteFeedbackSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final metrics = RefugeMetrics.of(context);
    final state = ref.watch(voteFeedbackProvider);
    final notifier = ref.read(voteFeedbackProvider.notifier);
    final messageController = useTextEditingController();
    final contactController = useTextEditingController();

    Future<void> submit() => notifier.submitFeedback(
      message: messageController.text,
      optionalContact: contactController.text,
    );

    return ListView(
      key: const Key('vote_feedback_sheet'),
      padding: metrics.pagePadding,
      children: [
        Text('Vote & Feedback', style: theme.textTheme.headlineSmall),
        metrics.gapBox,
        Text(
          'Vote for the next improvement. Notes stay private.',
          style: theme.textTheme.bodyMedium,
        ),
        metrics.gapBox,
        for (final feature in state.features) ...[
          Card(
            key: Key('feature_vote_${feature.id}'),
            shape: RoundedRectangleBorder(borderRadius: metrics.corner),
            child: Padding(
              padding: metrics.pagePadding,
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  Text(feature.title, style: theme.textTheme.titleMedium),
                  Text(feature.description, style: theme.textTheme.bodyMedium),
                  metrics.gapBox,
                  Row(
                    children: [
                      Text(
                        '${feature.voteCount}',
                        key: Key('feature_vote_count_${feature.id}'),
                        style: theme.textTheme.titleSmall,
                      ),
                      const Spacer(),
                      FilledButton(
                        key: Key('feature_vote_toggle_${feature.id}'),
                        onPressed: () => notifier.toggleVote(feature.id),
                        child: Text(feature.hasVoted ? 'Voted' : 'Vote'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          metrics.gapBox,
        ],
        Text('Private feedback', style: theme.textTheme.titleMedium),
        metrics.gapBox,
        TextField(
          key: const Key('feedback_message_field'),
          controller: messageController,
          enabled: !state.submitting,
          minLines: 3,
          maxLines: 5,
          decoration: const InputDecoration(labelText: 'Your note'),
        ),
        metrics.gapBox,
        TextField(
          key: const Key('feedback_contact_field'),
          controller: contactController,
          enabled: !state.submitting,
          keyboardType: .emailAddress,
          decoration: const InputDecoration(
            labelText: 'Optional email or phone',
          ),
        ),
        if (state.contactError != null) ...[
          metrics.gapBox,
          Text(
            state.contactError!,
            key: const Key('feedback_contact_error'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
        if (state.messageError != null) ...[
          metrics.gapBox,
          Text(
            state.messageError!,
            key: const Key('feedback_message_error'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
        if (state.successMessage != null) ...[
          metrics.gapBox,
          Text(
            state.successMessage!,
            key: const Key('feedback_success'),
            style: theme.textTheme.bodyMedium,
          ),
        ],
        metrics.gapBox,
        FilledButton(
          key: const Key('feedback_submit_button'),
          onPressed: state.submitting ? null : submit,
          child: state.submitting
              ? const CircularProgressIndicator()
              : const Text('Send feedback'),
        ),
      ],
    );
  }
}
