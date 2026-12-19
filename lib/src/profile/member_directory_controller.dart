import 'package:flutter/foundation.dart';

import 'member_profile.dart';

/// In-memory member directory store for Phase 1 (Part of #101).
///
/// Search results include only members with [MemberProfile.listedInDirectory].
class MemberDirectoryController extends ChangeNotifier {
  /// Creates a controller seeded with [members], or [demoMemberProfiles].
  MemberDirectoryController({List<MemberProfile>? members})
    : _byId = {
        for (final member in members ?? demoMemberProfiles) member.id: member,
      };

  final Map<String, MemberProfile> _byId;
  var _query = '';
  var _saving = false;

  /// Current search text.
  String get query => _query;

  /// True while a save is in flight. Extra taps are ignored.
  bool get saving => _saving;

  /// All stored members, listed or not, sorted by display name.
  List<MemberProfile> get members {
    final rows = _byId.values.toList()
      ..sort((a, b) => a.displayName.compareTo(b.displayName));
    return List<MemberProfile>.unmodifiable(rows);
  }

  /// Listed members matching [query] on display name or bio.
  List<MemberProfile> get visibleMembers => [
    for (final member in members)
      if (member.listedInDirectory && memberMatchesQuery(member, _query))
        member,
  ];

  /// Looks up one member by id.
  MemberProfile? memberById(String id) => _byId[id];

  /// Updates the directory search query and notifies listeners.
  void setQuery(String query) {
    if (_query == query) return;
    _query = query;
    notifyListeners();
  }

  /// Saves profile fields for [memberId]. Returns false when validation fails
  /// or a save is already running.
  bool saveProfile({
    required String memberId,
    required String displayName,
    required String bio,
    String? pronouns,
    String? tagline,
    required bool listedInDirectory,
  }) {
    if (_saving) return false;
    if (validateDisplayName(displayName) != null) return false;
    final existing = _byId[memberId];
    if (existing == null) return false;

    _saving = true;
    notifyListeners();
    try {
      final trimmedPronouns = pronouns?.trim();
      final trimmedTagline = tagline?.trim();
      _byId[memberId] = existing.copyWith(
        displayName: displayName.trim(),
        bio: bio.trim(),
        pronouns: trimmedPronouns,
        tagline: trimmedTagline,
        listedInDirectory: listedInDirectory,
        clearPronouns: trimmedPronouns == null || trimmedPronouns.isEmpty,
        clearTagline: trimmedTagline == null || trimmedTagline.isEmpty,
      );
      return true;
    } finally {
      _saving = false;
      notifyListeners();
    }
  }
}
