// Grapheme-safe initials require an explicit characters import.
// ignore: unnecessary_import
import 'package:characters/characters.dart';

/// One member row in the Phase 1 in-memory directory (Part of #101).
class MemberProfile {
  /// Creates a member profile.
  const MemberProfile({
    required this.id,
    required this.displayName,
    this.bio = '',
    this.pronouns,
    this.tagline,
    this.listedInDirectory = true,
    this.avatarUrl,
  });

  /// Stable member id (`maya`, `alex`, …).
  final String id;

  /// Name shown in the directory and on the profile sheet.
  final String displayName;

  /// Short biography. Empty when the member has not written one.
  final String bio;

  /// Optional pronouns shown on the read-only profile.
  final String? pronouns;

  /// Optional one-line tagline.
  final String? tagline;

  /// When false, the member is hidden from directory search results.
  final bool listedInDirectory;

  /// Remote avatar URL. Phase 1 falls back to [monogram] when this is null.
  final String? avatarUrl;

  /// Initials used when [avatarUrl] is unset.
  String get monogram => memberMonogram(displayName);

  /// True when a non-empty avatar URL is present.
  bool get hasAvatar => avatarUrl != null && avatarUrl!.trim().isNotEmpty;

  /// Copies with selective overrides. Pass empty strings to clear optionals
  /// through [copyWith] only when the caller supplies the new value.
  MemberProfile copyWith({
    String? displayName,
    String? bio,
    String? pronouns,
    String? tagline,
    bool? listedInDirectory,
    String? avatarUrl,
    bool clearPronouns = false,
    bool clearTagline = false,
    bool clearAvatarUrl = false,
  }) => MemberProfile(
    id: id,
    displayName: displayName ?? this.displayName,
    bio: bio ?? this.bio,
    pronouns: clearPronouns ? null : (pronouns ?? this.pronouns),
    tagline: clearTagline ? null : (tagline ?? this.tagline),
    listedInDirectory: listedInDirectory ?? this.listedInDirectory,
    avatarUrl: clearAvatarUrl ? null : (avatarUrl ?? this.avatarUrl),
  );
}

/// Demo seed for Maya, Alex, and Jordan. Names stay fictional.
const demoMemberProfiles = [
  MemberProfile(
    id: 'maya',
    displayName: 'Maya',
    bio: 'Hosts the reading table.',
    pronouns: 'she/her',
    tagline: 'Evening reader',
  ),
  MemberProfile(
    id: 'alex',
    displayName: 'Alex',
    bio: 'Keeps the welcome notes.',
    pronouns: 'they/them',
    tagline: 'Quiet helper',
  ),
  MemberProfile(
    id: 'jordan',
    displayName: 'Jordan',
    bio: 'Brings tea to study night.',
    tagline: 'Study night',
  ),
];

/// Inline error when a display name is blank after trim. Null when valid.
String? validateDisplayName(String value) =>
    value.trim().isEmpty ? 'Display name cannot be blank.' : null;

/// Space or member monogram: up to two grapheme initials.
///
/// Used when no avatar URL is set. Empty or whitespace-only labels yield `?`.
String memberMonogram(String label) {
  final trimmed = label.trim();
  if (trimmed.isEmpty) return '?';
  final parts = trimmed.split(RegExp(r'\s+')).where((part) => part.isNotEmpty);
  final chars = <String>[];
  for (final part in parts) {
    final first = part.characters.first;
    if (first.isEmpty) continue;
    chars.add(first.toUpperCase());
    if (chars.length == 2) break;
  }
  return chars.isEmpty ? '?' : chars.join();
}

/// Case-insensitive substring match against display name and bio.
bool memberMatchesQuery(MemberProfile profile, String query) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return true;
  return profile.displayName.toLowerCase().contains(needle) ||
      profile.bio.toLowerCase().contains(needle);
}
