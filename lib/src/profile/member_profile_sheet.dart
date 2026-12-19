// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'member_directory_controller.dart';
import 'member_monogram.dart';
import 'member_profile.dart';

/// Editable profile sheet: display name, bio, optional pronouns/tagline,
/// and the listed-in-directory switch.
class MemberProfileSheet extends StatefulWidget {
  /// Creates the sheet for [memberId] bound to [controller].
  const MemberProfileSheet({
    required this.controller,
    required this.memberId,
    super.key,
  });

  /// Shared in-memory directory store.
  final MemberDirectoryController controller;

  /// Member being edited.
  final String memberId;

  @override
  State<MemberProfileSheet> createState() => _MemberProfileSheetState();
}

class _MemberProfileSheetState extends State<MemberProfileSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _bioController;
  late final TextEditingController _pronounsController;
  late final TextEditingController _taglineController;
  late bool _listedInDirectory;
  String? _nameError;
  var _saving = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    _bioController = TextEditingController();
    _pronounsController = TextEditingController();
    _taglineController = TextEditingController();
    _resetFieldsFromProfile(widget.controller.memberById(widget.memberId));
  }

  @override
  void didUpdateWidget(covariant MemberProfileSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.memberId != widget.memberId ||
        oldWidget.controller != widget.controller) {
      _resetFieldsFromProfile(widget.controller.memberById(widget.memberId));
    }
  }

  void _resetFieldsFromProfile(MemberProfile? profile) {
    _nameController.text = profile?.displayName ?? '';
    _bioController.text = profile?.bio ?? '';
    _pronounsController.text = profile?.pronouns ?? '';
    _taglineController.text = profile?.tagline ?? '';
    _listedInDirectory = profile?.listedInDirectory ?? true;
    _nameError = null;
    _saving = false;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _bioController.dispose();
    _pronounsController.dispose();
    _taglineController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || widget.controller.saving) return;
    final error = validateDisplayName(_nameController.text);
    if (error != null) {
      setState(() => _nameError = error);
      return;
    }
    setState(() {
      _saving = true;
      _nameError = null;
    });
    widget.controller.saveProfile(
      memberId: widget.memberId,
      displayName: _nameController.text,
      bio: _bioController.text,
      pronouns: _pronounsController.text,
      tagline: _taglineController.text,
      listedInDirectory: _listedInDirectory,
    );
    if (!mounted) return;
    setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final profile = widget.controller.memberById(widget.memberId);
    if (profile == null) {
      return const Center(child: Text('Profile missing'));
    }

    return Semantics(
      identifier: 'member_profile_dialog',
      namesRoute: true,
      container: true,
      label: 'Member Profile',
      explicitChildNodes: true,
      child: SingleChildScrollView(
        key: const Key('member_profile_sheet_scroll'),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            Center(
              child: MemberMonogram(
                displayName: _nameController.text.isEmpty
                    ? profile.displayName
                    : _nameController.text,
                avatarUrl: profile.avatarUrl,
                radius: 36,
              ),
            ),
            const SizedBox(height: 12),
            Text('Your profile', style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            Semantics(
              identifier: 'profile_display_name_field',
              textField: true,
              label: 'Display name',
              hint: 'Display name shown on your reflections',
              child: TextField(
                key: const Key('member_profile_display_name'),
                controller: _nameController,
                enabled: !_saving,
                textInputAction: .next,
                decoration: InputDecoration(
                  labelText: 'Display name',
                  errorText: _nameError,
                ),
                onChanged: (_) {
                  if (_nameError != null) {
                    setState(() => _nameError = null);
                  } else {
                    setState(() {});
                  }
                },
              ),
            ),
            const SizedBox(height: 12),
            Semantics(
              identifier: 'profile_bio_field',
              textField: true,
              label: 'Short bio',
              hint: 'A quiet sentence about yourself',
              child: TextField(
                key: const Key('member_profile_bio'),
                controller: _bioController,
                enabled: !_saving,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Short bio'),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('member_profile_pronouns'),
              controller: _pronounsController,
              enabled: !_saving,
              decoration: const InputDecoration(
                labelText: 'Pronouns (optional)',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('member_profile_tagline'),
              controller: _taglineController,
              enabled: !_saving,
              decoration: const InputDecoration(
                labelText: 'Tagline (optional)',
              ),
            ),
            SwitchListTile(
              key: const Key('member_profile_listed'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Listed in member directory'),
              value: _listedInDirectory,
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _listedInDirectory = value),
            ),
            const SizedBox(height: 12),
            Semantics(
              identifier: 'profile_save_button',
              button: true,
              enabled: !_saving,
              label: 'Save Profile',
              hint: 'Saves display name, bio, and fellowship details',
              excludeSemantics: true,
              onTap: _saving ? null : _save,
              child: FilledButton(
                key: const Key('member_profile_save'),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save profile'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens [MemberProfileSheet] in a scroll-controlled modal sheet.
Future<void> showMemberProfileEditor(
  BuildContext context, {
  required MemberDirectoryController controller,
  required String memberId,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(
      child: MemberProfileSheet(controller: controller, memberId: memberId),
    ),
  ),
);
