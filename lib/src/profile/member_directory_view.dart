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
            _DirectorySearchField(controller: controller),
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
                          key: Key('member_directory_row_${member.id}'),
                          label: 'Open profile for ${member.displayName}',
                          child: ListTile(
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

class _DirectorySearchField extends StatefulWidget {
  const _DirectorySearchField({required this.controller});

  final MemberDirectoryController controller;

  @override
  State<_DirectorySearchField> createState() => _DirectorySearchFieldState();
}

class _DirectorySearchFieldState extends State<_DirectorySearchField> {
  late final TextEditingController _queryController;

  @override
  void initState() {
    super.initState();
    _queryController = TextEditingController(text: widget.controller.query);
    widget.controller.addListener(_syncFromController);
  }

  @override
  void didUpdateWidget(covariant _DirectorySearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_syncFromController);
      widget.controller.addListener(_syncFromController);
      _syncFromController();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncFromController);
    _queryController.dispose();
    super.dispose();
  }

  void _syncFromController() {
    final next = widget.controller.query;
    if (_queryController.text == next) return;
    _queryController.value = _queryController.value.copyWith(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
      composing: TextRange.empty,
    );
  }

  @override
  Widget build(BuildContext context) => TextField(
    key: const Key('member_directory_search'),
    controller: _queryController,
    decoration: const InputDecoration(
      labelText: 'Search members',
      hintText: 'Search members',
      prefixIcon: Icon(Icons.search),
    ),
    onChanged: widget.controller.setQuery,
  );
}
