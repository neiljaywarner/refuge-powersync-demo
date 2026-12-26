// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../moderation/moderation.dart';
import '../demo_session.dart';

/// Shown at the top of home while the active member is paused.
class AccountPausedBanner extends ConsumerWidget {
  /// Creates the banner.
  const AccountPausedBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final personaId = ref.watch(
      demoSessionProvider.select((session) => session.personaId),
    );
    final standing = ref.watch(
      moderationProvider.select((state) => state.standingFor(personaId)),
    );
    if (standing != AccountStanding.paused) return const SizedBox.shrink();
    return Semantics(
      identifier: 'account_paused_banner',
      liveRegion: true,
      child: Card(
        key: const Key('account_paused_banner'),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Your account is paused. People will not see you in the directory until you resume.',
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Semantics(
                  identifier: 'account_resume_button',
                  button: true,
                  hint: 'Restores directory visibility for this account',
                  child: TextButton(
                    key: const Key('account_resume'),
                    onPressed: () => ref
                        .read(moderationProvider.notifier)
                        .resumeAccount(personaId),
                    child: const Text('Resume'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Report sheet and account controls for slice 1 moderation.
class AccountSafetySection extends ConsumerWidget {
  /// Creates the section for the active persona.
  const AccountSafetySection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final personaId = ref.watch(
      demoSessionProvider.select((session) => session.personaId),
    );
    final moderation = ref.watch(moderationProvider);
    final standing = moderation.standingFor(personaId);
    final blocked = moderation.blocks[personaId] ?? const <String>{};
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (standing == AccountStanding.deletionRequested)
          Semantics(
            identifier: 'account_deletion_notice',
            liveRegion: true,
            child: Padding(
              key: const Key('account_deletion_notice'),
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Deletion requested. Nothing has been erased yet. A later step will finish this with you.',
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ),
        Text('Your account', style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Semantics(
          identifier: 'account_settings_button',
          button: true,
          label: 'Account settings',
          hint: 'Opens pause and delete controls',
          child: TextButton(
            key: const Key('account_settings'),
            onPressed: () => showAccountSettingsSheet(context),
            child: const Text('Account settings'),
          ),
        ),
        if (blocked.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Blocked people', style: theme.textTheme.titleSmall),
          for (final memberId in blocked)
            ListTile(
              key: Key('blocked_member_$memberId'),
              title: Text(_labelFor(memberId)),
              trailing: TextButton(
                key: Key('unblock_$memberId'),
                onPressed: () => ref
                    .read(moderationProvider.notifier)
                    .unblockMember(viewerId: personaId, authorId: memberId),
                child: const Text('Unblock'),
              ),
            ),
        ],
      ],
    );
  }
}

/// Pause and delete live in this sheet, each behind a confirmation dialog.
Future<void> showAccountSettingsSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => const _AccountSettingsSheet(),
    );

class _AccountSettingsSheet extends ConsumerWidget {
  const _AccountSettingsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final personaId = ref.watch(
      demoSessionProvider.select((session) => session.personaId),
    );
    final standing = ref.watch(
      moderationProvider.select((state) => state.standingFor(personaId)),
    );
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Account settings', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            if (standing == AccountStanding.active)
              Semantics(
                identifier: 'account_pause_button',
                button: true,
                hint: 'Hides this account from the directory until you resume',
                child: TextButton(
                  key: const Key('account_pause'),
                  onPressed: () async {
                    await showPauseAccountDialog(context, ref);
                    if (context.mounted &&
                        ref.read(moderationProvider).standingFor(personaId) ==
                            AccountStanding.paused) {
                      Navigator.of(context).pop();
                    }
                  },
                  child: const Text('Pause account'),
                ),
              ),
            if (standing != AccountStanding.deletionRequested)
              Semantics(
                identifier: 'delete_my_account_button',
                button: true,
                label: 'Delete account',
                hint:
                    'Opens account deletion. You can cancel before anything is deleted.',
                child: TextButton(
                  key: const Key('account_delete'),
                  onPressed: () async {
                    await showAccountDeletionDialog(context, ref);
                    if (context.mounted &&
                        ref.read(moderationProvider).standingFor(personaId) ==
                            AccountStanding.deletionRequested) {
                      Navigator.of(context).pop();
                    }
                  },
                  child: const Text('Delete my account'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Confirms pause before hiding the member from the directory.
Future<void> showPauseAccountDialog(BuildContext context, WidgetRef ref) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Pause your account?'),
        content: const Text(
          'People will not see you in the directory until you resume.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Keep my account active'),
          ),
          Semantics(
            identifier: 'account_pause_confirm_button',
            button: true,
            child: TextButton(
              key: const Key('account_pause_confirm'),
              onPressed: () {
                final personaId = ref.read(demoSessionProvider).personaId;
                ref.read(moderationProvider.notifier).pauseAccount(personaId);
                Navigator.of(context).pop();
              },
              child: const Text('Pause this account'),
            ),
          ),
        ],
      ),
    );

String _labelFor(String memberId) =>
    demoPeople
        .where((person) => person.id == memberId)
        .map((person) => person.label)
        .firstOrNull ??
    memberId;

/// Opens the calm deletion confirm. The confirm button shows a spinner.
Future<void> showAccountDeletionDialog(BuildContext context, WidgetRef ref) =>
    showDialog<void>(
      context: context,
      builder: (context) => const _AccountDeletionDialog(),
    );

class _AccountDeletionDialog extends ConsumerStatefulWidget {
  const _AccountDeletionDialog();

  @override
  ConsumerState<_AccountDeletionDialog> createState() =>
      _AccountDeletionDialogState();
}

class _AccountDeletionDialogState
    extends ConsumerState<_AccountDeletionDialog> {
  final _confirm = TextEditingController();

  @override
  void initState() {
    super.initState();
    _confirm.addListener(_onConfirmChanged);
  }

  void _onConfirmChanged() => setState(() {});

  @override
  void dispose() {
    _confirm.removeListener(_onConfirmChanged);
    _confirm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      identifier: 'delete_my_account_dialog',
      namesRoute: true,
      label: 'Delete your account?',
      child: AlertDialog(
        title: const Text('Delete your account?'),
        content: _DeletionConfirmBody(controller: _confirm),
        actions: [
          Semantics(
            identifier: 'delete_my_account_cancel_button',
            button: true,
            label: 'Cancel',
            hint: 'Closes account deletion without requesting it',
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Keep my account'),
          ),
          _DeletionConfirmButton(confirmed: _confirm.text.trim() == 'DELETE'),
        ],
      ),
    );
  }
}

class _DeletionConfirmBody extends StatelessWidget {
  const _DeletionConfirmBody({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'This asks us to delete your account. Your notes stay until a later step finishes the deletion. You can still use the demo after you confirm.',
        ),
        const SizedBox(height: 12),
        const Text('Type DELETE to confirm'),
        Semantics(
          identifier: 'delete_my_account_confirm_field',
          textField: true,
          label: 'Type DELETE to confirm',
          hint: 'Type DELETE to confirm account deletion',
          child: TextField(
            key: const Key('delete_my_account_confirm_field'),
            controller: controller,
            decoration: const InputDecoration(hintText: 'DELETE'),
          ),
        ),
      ],
    );
  }
}

class _DeletionConfirmButton extends ConsumerWidget {
  const _DeletionConfirmButton({required this.confirmed});

  final bool confirmed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inFlight = ref.watch(
      moderationProvider.select((state) => state.actionInFlight),
    );
    final personaId = ref.watch(
      demoSessionProvider.select((session) => session.personaId),
    );
    final enabled = confirmed && !inFlight;
    return Semantics(
      identifier: 'delete_my_account_confirm_button',
      button: true,
      enabled: enabled,
      hint: 'Requests account deletion. Nothing is erased in this step.',
      child: TextButton(
        key: const Key('account_delete_confirm'),
        onPressed: enabled
            ? () async {
                final notifier = ref.read(moderationProvider.notifier);
                await notifier.requestAccountDeletion(personaId);
                if (context.mounted) Navigator.of(context).pop();
              }
            : null,
        child: inFlight
            ? const SizedBox(
                key: Key('account_delete_spinner'),
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Text('Delete my account'),
      ),
    );
  }
}

/// Report sheet with fixed plain-language reasons.
Future<void> showReportSheet({
  required BuildContext context,
  required WidgetRef ref,
  required ReportedContentKind kind,
  required String targetId,
  required String authorId,
}) {
  final viewerId = ref.read(demoSessionProvider).personaId;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _ReportSheet(
      viewerId: viewerId,
      kind: kind,
      targetId: targetId,
      authorId: authorId,
    ),
  );
}

class _ReportSheet extends ConsumerStatefulWidget {
  const _ReportSheet({
    required this.viewerId,
    required this.kind,
    required this.targetId,
    required this.authorId,
  });

  final String viewerId;
  final ReportedContentKind kind;
  final String targetId;
  final String authorId;

  @override
  ConsumerState<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<_ReportSheet> {
  ReportReason? _reason;

  @override
  Widget build(BuildContext context) {
    final insetBottom = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.9;
    return Semantics(
      identifier: 'report_sheet',
      namesRoute: true,
      explicitChildNodes: true,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.only(bottom: insetBottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Tell us what is wrong',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  RadioGroup<ReportReason>(
                    groupValue: _reason,
                    onChanged: (value) => setState(() => _reason = value),
                    child: Column(
                      children: [
                        for (final reason in ReportReason.values)
                          Semantics(
                            identifier: 'report_reason_${reason.name}',
                            hint: 'Selects this report reason',
                            child: RadioListTile<ReportReason>(
                              key: Key('report_reason_${reason.name}'),
                              title: Text(reason.label),
                              value: reason,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Semantics(
                      identifier: 'report_submit_button',
                      button: true,
                      enabled: _reason != null,
                      hint: 'Sends the selected report reason',
                      child: FilledButton(
                        key: const Key('report_submit'),
                        onPressed: _reason == null
                            ? null
                            : () {
                                ref
                                    .read(moderationProvider.notifier)
                                    .reportContent(
                                      viewerId: widget.viewerId,
                                      kind: widget.kind,
                                      targetId: widget.targetId,
                                      authorId: widget.authorId,
                                      reason: _reason!,
                                    );
                                Navigator.of(context).pop();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Report saved. A person will look at this.',
                                    ),
                                  ),
                                );
                              },
                        child: const Text('Send report'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
