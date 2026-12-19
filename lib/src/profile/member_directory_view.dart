// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'member_directory_controller.dart';
import 'member_monogram.dart';
import 'other_member_profile_dialog.dart';

/// Searchable directory of members who opted into listing.
class MemberDirectoryView extends StatelessWidget {
  /// Creates the directory bound to [controller].
  const MemberDirectoryView({required this.controller, super.key});

  /// Shared in-memory directory store.
  final MemberDirectoryController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final theme = Theme.of(context);
        final rows = controller.visibleMembers;
        return Column(
          crossAxisAlignment: .stretch,
          children: [
            Semantics(
              textField: true,
              label: 'Search members',
              excludeSemantics: true,
              child: TextField(
                key: const Key('member_directory_search'),
                decoration: const InputDecoration(
                  hintText: 'Search members',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: controller.setQuery,
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: rows.isEmpty
                  ? const Center(
                      child: Text(
                        'No members match',
                        key: Key('member_directory_empty'),
                      ),
                    )
                  : ListView.builder(
                      key: const Key('member_directory_list'),
                      itemCount: rows.length,
                      itemBuilder: (context, index) {
                        final member = rows[index];
                        return Semantics(
                          button: true,
                          label: 'Open profile for ${member.displayName}',
                          excludeSemantics: true,
                          child: ListTile(
                            key: Key('member_directory_row_${member.id}'),
                            leading: MemberMonogram(
                              displayName: member.displayName,
                              avatarUrl: member.avatarUrl,
                            ),
                            title: Text(
                              member.displayName,
                              style: theme.textTheme.titleSmall,
                            ),
                            subtitle: member.bio.isEmpty
                                ? null
                                : Text(member.bio),
                            onTap: () =>
                                showOtherMemberProfileDialog(context, member),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}
