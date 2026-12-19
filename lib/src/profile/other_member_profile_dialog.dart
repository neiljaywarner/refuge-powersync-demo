// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'member_monogram.dart';
import 'member_profile.dart';

/// Read-only dialog for another member's profile.
class OtherMemberProfileDialog extends StatelessWidget {
  /// Creates the dialog for [profile].
  const OtherMemberProfileDialog({required this.profile, super.key});

  /// Member whose profile is shown.
  final MemberProfile profile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pronouns = profile.pronouns?.trim();
    final tagline = profile.tagline?.trim();
    return AlertDialog(
      key: const Key('other_member_profile_dialog'),
      scrollable: true,
      title: Text(profile.displayName),
      content: Semantics(
        container: true,
        label: 'Profile for ${profile.displayName}',
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            Center(
              child: MemberMonogram(
                displayName: profile.displayName,
                avatarUrl: profile.avatarUrl,
                radius: 32,
              ),
            ),
            const SizedBox(height: 12),
            if (pronouns != null && pronouns.isNotEmpty)
              Text(pronouns, style: theme.textTheme.bodyMedium),
            if (tagline != null && tagline.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(tagline, style: theme.textTheme.titleSmall),
            ],
            const SizedBox(height: 8),
            Text(
              profile.bio.isEmpty ? 'No bio yet.' : profile.bio,
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
      ),
      actions: [
        Semantics(
          button: true,
          label: 'Close profile',
          excludeSemantics: true,
          child: TextButton(
            key: const Key('other_member_profile_close'),
            onPressed: () => Navigator.of(context).maybePop(),
            child: const Text('Close'),
          ),
        ),
      ],
    );
  }
}

/// Opens [OtherMemberProfileDialog] for [profile].
Future<void> showOtherMemberProfileDialog(
  BuildContext context,
  MemberProfile profile,
) => showDialog<void>(
  context: context,
  builder: (context) => OtherMemberProfileDialog(profile: profile),
);
