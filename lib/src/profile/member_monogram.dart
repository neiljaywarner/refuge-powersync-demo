// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'member_profile.dart';

/// Circle avatar that falls back to a monogram when no avatar URL is set.
class MemberMonogram extends StatelessWidget {
  /// Creates a monogram avatar for [displayName].
  const MemberMonogram({
    required this.displayName,
    this.avatarUrl,
    this.radius = 24,
    super.key,
  });

  /// Label used for initials.
  final String displayName;

  /// Optional photo URL. Initials show when this is null or blank.
  final String? avatarUrl;

  /// Circle radius.
  final double radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final url = avatarUrl?.trim();
    final initials = memberMonogram(displayName);
    final avatar = url == null || url.isEmpty
        ? CircleAvatar(
            radius: radius,
            child: Text(initials, style: theme.textTheme.titleMedium),
          )
        : CircleAvatar(radius: radius, backgroundImage: NetworkImage(url));
    return Semantics(
      label: url == null || url.isEmpty
          ? 'Avatar initials $initials'
          : 'Avatar photo for $displayName',
      image: true,
      child: avatar,
    );
  }
}
