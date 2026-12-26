// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'dart:convert';

// Grapheme-safe initials require an explicit characters import (#111 review).
// ignore: unnecessary_import
import 'package:characters/characters.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_testing/refuge_testing.dart';
import 'package:refuge_ui/refuge_ui.dart';

import '../../data/gateway_write.dart';
import '../../moderation/moderation.dart';
import '../../ui/demo_session.dart';
import '../../ui/moderation/moderation_controls.dart';
import '../../ui/refuge_theme.dart';
import '../feature_config.dart';
import 'member_profile_storage_io.dart'
    if (dart.library.html) 'member_profile_storage_web.dart'
    as member_profile_storage;

/// Stable semantics identifiers for black-box flows (#95 / #101).
abstract final class MemberSemantics {
  /// Maestro and BDD tap target for the avatar control (refuge#719).
  static const profileAvatarButton = 'profile_avatar_button';

  /// Member directory search field.
  static const directorySearch = 'member_directory_search';

  /// Save button on the editable profile sheet.
  static const profileSave = 'member_profile_save';

  /// Display-name field inside the profile sheet.
  static const profileDisplayNameField = 'member_profile_display_name';
}

/// One member row synced locally and through the gateway queue.
class MemberProfileRow {
  /// Creates a profile row.
  const MemberProfileRow({
    required this.id,
    required this.displayName,
    required this.listedInDirectory,
    this.avatarUrl,
    this.bio = '',
  });

  /// Subject id (`maya`, `alex`, …).
  final String id;

  /// Name shown in the directory and on posts.
  final String displayName;

  /// When false, other members do not see this row in the directory.
  final bool listedInDirectory;

  /// Phase 2 fills this after object-storage upload. Phase 1 uses initials.
  final String? avatarUrl;

  /// Short bio shown on the editable profile sheet.
  final String bio;

  /// Initials for [displayName] when [avatarUrl] is null.
  String get initials => memberInitials(displayName);

  /// Copies with selective overrides.
  MemberProfileRow copyWith({
    String? displayName,
    bool? listedInDirectory,
    String? avatarUrl,
    String? bio,
  }) => MemberProfileRow(
    id: id,
    displayName: displayName ?? this.displayName,
    listedInDirectory: listedInDirectory ?? this.listedInDirectory,
    avatarUrl: avatarUrl ?? this.avatarUrl,
    bio: bio ?? this.bio,
  );
}

/// Demo seed aligned with gateway `app_users`.
MemberProfileRow seedProfile(String id, String displayName) =>
    MemberProfileRow(id: id, displayName: displayName, listedInDirectory: true);

/// Injectable persistence for member profile edits (Phase 1, device-local only).
final memberProfilePersistenceProvider = Provider<MemberProfilePersistence>(
  (ref) => MemberProfilePersistence.device(),
);

/// Row reader backed by [MemberProfilePersistence].
final memberProfileDeviceStoreProvider = Provider<MemberProfileDeviceStore>(
  (ref) =>
      MemberProfileDeviceStore(ref.watch(memberProfilePersistenceProvider)),
);

/// Persists profile rows until PowerSync `member_profiles` sync ships.
class MemberProfilePersistence {
  /// JSON file on IO and browser `localStorage` on web (`DemoLocalStore` style).
  MemberProfilePersistence.device() : _memory = null;

  /// Isolated map for deterministic unit and widget tests.
  MemberProfilePersistence.memory([Map<String, MemberProfileRow>? initial])
    : _memory = Map<String, MemberProfileRow>.from(initial ?? const {});

  final Map<String, MemberProfileRow>? _memory;

  /// Rows keyed by id, merged over demo seed when read.
  Map<String, MemberProfileRow> readAll() {
    final memory = _memory;
    if (memory != null) {
      return Map<String, MemberProfileRow>.unmodifiable(memory);
    }
    return _decodeMemberProfileBlob(
      member_profile_storage.readMemberProfilesJson(),
    );
  }

  /// Upserts one row into the isolated v2 blob while preserving unknown fields.
  Future<void> upsert(MemberProfileRow row) async {
    final memory = _memory;
    if (memory != null) {
      memory[row.id] = row;
      return;
    }
    final raw = _decodeRawMemberProfileMap(
      member_profile_storage.readMemberProfilesJson(),
    );
    final existing = raw[row.id];
    raw[row.id] = {
      if (existing is Map<String, dynamic>) ...existing,
      'display_name': row.displayName,
      'listed_in_directory': row.listedInDirectory,
      'avatar_url': row.avatarUrl,
      'bio': row.bio,
    };
    member_profile_storage.writeMemberProfilesJson(jsonEncode(raw));
  }

  /// Clears device or in-memory rows (BDD scenario starts).
  void reset() {
    final memory = _memory;
    if (memory != null) {
      memory.clear();
      return;
    }
    member_profile_storage.clearMemberProfilesJsonStorage();
  }
}

/// Reads and writes rows through [MemberProfilePersistence].
class MemberProfileDeviceStore {
  /// Creates a store bound to [persistence].
  const MemberProfileDeviceStore(this._persistence);

  final MemberProfilePersistence _persistence;

  /// Returns a saved row when present.
  MemberProfileRow? read(String id) => _persistence.readAll()[id];

  /// Upserts one row from a successful save.
  Future<void> write(MemberProfileRow row) => _persistence.upsert(row);
}

/// Test hook for `setUp` / BDD scenario starts when using device persistence.
@visibleForTesting
void resetMemberProfileDeviceStore() =>
    MemberProfilePersistence.device().reset();

Map<String, dynamic> _decodeRawMemberProfileMap(String? raw) {
  if (raw == null || raw.isEmpty) return {};
  try {
    final decoded = jsonDecode(raw);
    return decoded is Map<String, dynamic> ? decoded : {};
  } on FormatException {
    return {};
  }
}

Map<String, MemberProfileRow> _decodeMemberProfileBlob(String? raw) {
  final decoded = _decodeRawMemberProfileMap(raw);
  return {
    for (final MapEntry(:key, :value) in decoded.entries)
      if (value is Map<String, dynamic>)
        key: _memberProfileRowFromJson(value, key),
  };
}

MemberProfileRow _memberProfileRowFromJson(
  Map<String, dynamic> json,
  String id,
) => MemberProfileRow(
  id: id,
  displayName: json['display_name'] as String? ?? id,
  listedInDirectory: json['listed_in_directory'] as bool? ?? true,
  avatarUrl: json['avatar_url'] as String?,
  bio: json['bio'] as String? ?? '',
);

/// Deterministic initials (up to two graphemes).
String memberInitials(String displayName) {
  final trimmed = displayName.trim();
  if (trimmed.isEmpty) return '';
  final parts = trimmed.split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
  final chars = <String>[];
  for (final part in parts) {
    final first = part.characters.first;
    if (first.isEmpty) continue;
    chars.add(first.toUpperCase());
    if (chars.length == 2) break;
  }
  return chars.join();
}

const _keepSaveError = Object();

/// All demo personas, keyed by id.
class MemberProfilesState {
  /// Creates member state.
  const MemberProfilesState({
    required this.byId,
    this.saving = false,
    this.saveError,
  });

  /// Seed for Maya, Alex, and Jordan.
  factory MemberProfilesState.seed() {
    return MemberProfilesState(
      byId: {
        for (final person in demoPeople)
          person.id: seedProfile(person.id, person.label),
      },
    );
  }

  /// Rows keyed by member id.
  final Map<String, MemberProfileRow> byId;

  /// True while an async save is in flight (spinner, no double submit).
  final bool saving;

  /// Last device-storage failure. Null after a successful save.
  final Object? saveError;

  /// Sorted rows visible to [viewerId] in the directory.
  List<MemberProfileRow> directoryFor(
    String viewerId, {
    String? query,
    Set<String> hiddenIds = const {},
  }) {
    final needle = query?.trim().toLowerCase() ?? '';
    return byId.values.where((row) {
      final isSelf = row.id == viewerId;
      if (!isSelf && hiddenIds.contains(row.id)) return false;
      if (!isSelf && !row.listedInDirectory) return false;
      if (needle.isEmpty) return true;
      return row.displayName.toLowerCase().contains(needle);
    }).toList()..sort((a, b) => a.displayName.compareTo(b.displayName));
  }

  MemberProfilesState copyWith({
    Map<String, MemberProfileRow>? byId,
    bool? saving,
    Object? saveError = _keepSaveError,
  }) => MemberProfilesState(
    byId: byId ?? this.byId,
    saving: saving ?? this.saving,
    saveError: identical(saveError, _keepSaveError)
        ? this.saveError
        : saveError,
  );
}

/// Updates member rows and records gateway writes for enabled tables.
class MemberProfilesNotifier extends Notifier<MemberProfilesState> {
  var _saveInFlight = false;

  @override
  MemberProfilesState build() {
    final store = ref.watch(memberProfileDeviceStoreProvider);
    final seed = MemberProfilesState.seed().byId;
    return MemberProfilesState(
      byId: {
        for (final MapEntry(:key, :value) in seed.entries)
          key: store.read(key) ?? value,
      },
    );
  }

  /// Persists display name and directory flag for [memberId].
  Future<void> saveProfile({
    required String memberId,
    required String displayName,
    required bool listedInDirectory,
    String bio = '',
  }) async {
    if (_saveInFlight) return;
    final trimmed = displayName.trim();
    if (trimmed.isEmpty) return;
    _saveInFlight = true;
    state = state.copyWith(saving: true);
    try {
      await Future<void>.delayed(const Duration(milliseconds: 120));
      final existing = state.byId[memberId];
      if (existing == null) return;
      final next = existing.copyWith(
        displayName: trimmed,
        listedInDirectory: listedInDirectory,
        bio: bio.trim(),
      );
      await ref.read(memberProfileDeviceStoreProvider).write(next);
      state = state.copyWith(
        byId: {...state.byId, memberId: next},
        saveError: null,
      );
      _queueWrite(memberId: memberId, row: next);
    } on Object catch (error) {
      state = state.copyWith(saveError: error);
    } finally {
      _saveInFlight = false;
      state = state.copyWith(saving: false);
    }
  }

  void _queueWrite({required String memberId, required MemberProfileRow row}) {
    const table = 'member_profiles';
    final config = ref.read(featureConfigProvider);
    if (!config.syncTables.contains(table)) return;
    final write = planGatewayWrite(
      op: 'PUT',
      table: table,
      id: memberId,
      opData: {
        'display_name': row.displayName,
        'listed_in_directory': row.listedInDirectory,
        'avatar_url': row.avatarUrl,
        'bio': row.bio,
      },
      config: config,
    );
    ref
        .read(demoSessionProvider.notifier)
        .recordCrud(op: write.method, table: table, id: memberId);
  }
}

/// Shared member directory state for all personas.
final memberProfilesProvider =
    NotifierProvider<MemberProfilesNotifier, MemberProfilesState>(
      MemberProfilesNotifier.new,
    );

/// Circle avatar that falls back to initials when no photo URL exists.
class MemberInitialsAvatar extends StatelessWidget {
  /// Creates the avatar.
  const MemberInitialsAvatar({
    required this.displayName,
    this.avatarUrl,
    this.radius = 24,
    this.semanticsIdentifier,
    super.key,
  });

  /// Name used for initials.
  final String displayName;

  /// Remote avatar when Phase 2 storage is wired.
  final String? avatarUrl;

  /// Circle radius.
  final double radius;

  /// Optional Maestro / semantics contract id.
  final String? semanticsIdentifier;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final child = avatarUrl == null
        ? CircleAvatar(
            radius: radius,
            child: Text(
              memberInitials(displayName),
              style: theme.textTheme.titleMedium,
            ),
          )
        : CircleAvatar(
            radius: radius,
            backgroundImage: NetworkImage(avatarUrl!),
          );
    if (semanticsIdentifier == null) return child;
    return Semantics(
      identifier: semanticsIdentifier,
      button: semanticsIdentifier == MemberSemantics.profileAvatarButton,
      label: 'Profile avatar',
      child: child,
    );
  }
}

/// Searchable member directory for the Search tab.
class MemberDirectoryPanel extends ConsumerStatefulWidget {
  /// Creates the directory panel.
  const MemberDirectoryPanel({required this.viewerId, super.key});

  /// Active persona id.
  final String viewerId;

  @override
  ConsumerState<MemberDirectoryPanel> createState() =>
      _MemberDirectoryPanelState();
}

class _MemberDirectoryPanelState extends ConsumerState<MemberDirectoryPanel> {
  var _query = '';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final metrics = RefugeMetrics.of(context);
    final hidden = ref.watch(
      moderationProvider.select((state) => state.pausedMemberIds),
    );
    final rows = ref
        .watch(memberProfilesProvider)
        .directoryFor(widget.viewerId, query: _query, hiddenIds: hidden);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          identifier: MemberSemantics.directorySearch,
          textField: true,
          label: 'Search members',
          child: TextField(
            decoration: const InputDecoration(
              hintText: 'Search members',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        metrics.gapBox,
        if (rows.isEmpty)
          const EmptyStateCard(
            icon: Icons.people_outline,
            title: 'No members match',
            message: 'Try another search or check directory visibility.',
          )
        else
          for (final row in rows)
            ListTile(
              key: Key('member_directory_row_${row.id}'),
              leading: MemberInitialsAvatar(
                displayName: row.displayName,
                avatarUrl: row.avatarUrl,
              ),
              title: Text(row.displayName, style: theme.textTheme.titleSmall),
              onTap: row.id == widget.viewerId
                  ? null
                  : () => showOtherMemberProfile(context, row),
            ),
      ],
    );
  }
}

/// Read-only dialog for another member's profile.
Future<void> showOtherMemberProfile(
  BuildContext context,
  MemberProfileRow row,
) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(row.displayName),
    content: Row(
      children: [
        MemberInitialsAvatar(
          displayName: row.displayName,
          avatarUrl: row.avatarUrl,
          radius: 28,
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            row.listedInDirectory
                ? 'Listed in the member directory.'
                : 'Not listed in the directory.',
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: Navigator.of(context).pop,
        child: const Text('Close'),
      ),
    ],
  ),
);

/// Editable profile sheet for the signed-in demo persona.
class MemberProfileSheet extends HookConsumerWidget {
  /// Creates the sheet body.
  const MemberProfileSheet({required this.memberId, super.key});

  /// Persona being edited.
  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final metrics = RefugeMetrics.of(context);
    final profiles = ref.watch(memberProfilesProvider);
    final row = profiles.byId[memberId];
    if (row == null) {
      return const Center(child: Text('Profile missing'));
    }
    final nameController = useTextEditingController(text: row.displayName);
    final bioController = useTextEditingController(text: row.bio);
    useListenable(nameController);
    useListenable(bioController);
    final listed = useState(row.listedInDirectory);
    final saving = profiles.saving;

    useEffect(() {
      nameController.text = row.displayName;
      bioController.text = row.bio;
      listed.value = row.listedInDirectory;
      return null;
    }, [row.displayName, row.bio, row.listedInDirectory]);

    Future<void> save() => ref
        .read(memberProfilesProvider.notifier)
        .saveProfile(
          memberId: memberId,
          displayName: nameController.text,
          listedInDirectory: listed.value,
          bio: bioController.text,
        );

    return Semantics(
      identifier: 'member_profile_dialog',
      namesRoute: true,
      label: 'Member Profile',
      explicitChildNodes: true,
      child: SingleChildScrollView(
        padding: metrics.pagePadding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: MemberInitialsAvatar(
                displayName: nameController.text,
                avatarUrl: row.avatarUrl,
                radius: 36,
              ),
            ),
            metrics.gapBox,
            Semantics(
              identifier: 'edit_avatar_button',
              button: true,
              label: 'Edit avatar',
              hint: 'Opens the avatar picker',
              child: TextButton(
                onPressed: () => _showAvatarPicker(context),
                child: const Text('Edit avatar'),
              ),
            ),
            metrics.gapBox,
            Semantics(
              identifier: 'profile_display_name_field',
              textField: true,
              label: 'Display name',
              hint: 'Display name shown on your reflections',
              child: TextField(
                key: const Key(MemberSemantics.profileDisplayNameField),
                controller: nameController,
                enabled: !saving,
                decoration: const InputDecoration(labelText: 'Display name'),
              ),
            ),
            metrics.gapBox,
            Semantics(
              identifier: 'profile_bio_field',
              textField: true,
              label: 'Short bio',
              hint: 'A quiet sentence about yourself',
              child: TextField(
                key: const Key('profile_bio_field'),
                controller: bioController,
                enabled: !saving,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Short bio'),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Listed in member directory'),
              value: listed.value,
              onChanged: saving ? null : (value) => listed.value = value,
            ),
            if (profiles.saveError != null)
              Text(
                'Could not save profile. Try again.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            metrics.gapBox,
            Semantics(
              identifier: 'profile_save_button',
              button: true,
              enabled: !saving,
              label: 'Save Profile',
              hint: 'Saves display name, bio, and fellowship details',
              excludeSemantics: true,
              onTap: saving ? null : save,
              child: FilledButton(
                onPressed: saving ? null : save,
                child: saving
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save profile'),
              ),
            ),
            Semantics(
              identifier: 'profile_cancel_button',
              button: true,
              label: 'Cancel',
              hint: 'Closes the profile sheet without saving',
              child: TextButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Cancel'),
              ),
            ),
            Semantics(
              identifier: 'delete_my_account_button',
              button: true,
              label: 'Delete account',
              hint:
                  'Opens account deletion. You can cancel before anything is deleted.',
              child: TextButton(
                onPressed: () => showAccountDeletionDialog(context, ref),
                child: const Text('Delete my account'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _showAvatarPicker(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => Semantics(
        identifier: 'avatar_picker_sheet',
        namesRoute: true,
        label: 'Avatar picker',
        explicitChildNodes: true,
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                identifier: 'avatar_source_camera',
                button: true,
                label: 'Camera',
                child: ListTile(
                  title: const Text('Camera'),
                  onTap: () => Navigator.of(sheetContext).pop(),
                ),
              ),
              Semantics(
                identifier: 'avatar_source_gallery',
                button: true,
                label: 'Gallery',
                child: ListTile(
                  title: const Text('Gallery'),
                  onTap: () => Navigator.of(sheetContext).pop(),
                ),
              ),
              Semantics(
                identifier: 'avatar_picker_close_button',
                button: true,
                label: 'Close avatar picker',
                child: TextButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  child: const Text('Close'),
                ),
              ),
            ],
          ),
        ),
      ),
    );

/// Opens the editable profile sheet for the active persona.
Future<void> showMemberProfileSheet(BuildContext context, String memberId) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: MemberProfileSheet(memberId: memberId),
      ),
    );

/// Profile shortcut on the home chrome.
class MemberProfileButton extends ConsumerWidget {
  /// Creates the button.
  const MemberProfileButton({required this.memberId, super.key});

  /// Active persona.
  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final row = ref.watch(memberProfilesProvider).byId[memberId];
    final label = row?.displayName ?? memberId;
    return Semantics(
      identifier: RefugeSemantics.profileAvatarButton,
      button: true,
      label: 'Open profile',
      hint: 'Opens your member profile',
      child: Tooltip(
        message: 'Open profile',
        child: TextButton.icon(
          onPressed: () => showMemberProfileSheet(context, memberId),
          icon: MemberInitialsAvatar(displayName: label, radius: 16),
          label: Text(label),
        ),
      ),
    );
  }
}
