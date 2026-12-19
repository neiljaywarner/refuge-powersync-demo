// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import '../ui/demo_session.dart';
import '../ui/refuge_theme.dart';

/// One fellowship space shown in the directory list.
class CommunitySpace {
  /// Creates a space row.
  const CommunitySpace({
    required this.id,
    required this.slug,
    required this.title,
    required this.description,
    required this.sortOrder,
  });

  /// Stable row id (matches `sanctuary_spaces.id`).
  final String id;

  /// URL-friendly slug.
  final String slug;

  /// Display title.
  final String title;

  /// Short description.
  final String description;

  /// Ascending display order.
  final int sortOrder;
}

/// Default demo spaces, including the feed default [`ReflectionNote.spaceId`].
const demoCommunitySpacesFixture = [
  CommunitySpace(
    id: 'space-notes',
    slug: 'notes',
    title: 'Reading table',
    description: 'A shared reading table',
    sortOrder: 0,
  ),
  CommunitySpace(
    id: 'space-prayer',
    slug: 'prayer',
    title: 'Prayer',
    description: 'Requests and thanks',
    sortOrder: 1,
  ),
  CommunitySpace(
    id: 'space-study',
    slug: 'study',
    title: 'Study',
    description: 'Passages and questions',
    sortOrder: 2,
  ),
  CommunitySpace(
    id: 'space-general-chat',
    slug: 'general_chat',
    title: 'General Chat',
    description: 'Open conversation for the community',
    sortOrder: 3,
  ),
  CommunitySpace(
    id: 'space-memes',
    slug: 'memes',
    title: 'Memes',
    description: 'Light images and gentle humor',
    sortOrder: 4,
  ),
];

/// Tenant-overridable space list (fixture when PowerSync is not attached).
final communitySpacesProvider = Provider<List<CommunitySpace>>(
  (ref) => demoCommunitySpacesFixture,
);

/// Orders spaces by [CommunitySpace.sortOrder] ascending.
List<CommunitySpace> sortCommunitySpaces(Iterable<CommunitySpace> spaces) =>
    [...spaces]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

/// Applies the home feed space filter when [selectedSpaceId] is non-null.
List<ReflectionNote> filterReflectionsBySpace({
  required List<ReflectionNote> reflections,
  required String? selectedSpaceId,
}) {
  if (selectedSpaceId == null) return reflections;
  return [
    for (final note in reflections)
      if (note.spaceId == selectedSpaceId) note,
  ];
}

/// Active space filter. Null means all spaces.
class SelectedSpaceIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  /// Selects [spaceId], or clears when already selected.
  void toggle(String spaceId) => state = state == spaceId ? null : spaceId;

  /// Clears the filter (all spaces).
  void clear() => state = null;
}

/// Selected space id for the home feed. Null shows every space.
final selectedSpaceIdProvider =
    NotifierProvider<SelectedSpaceIdNotifier, String?>(
      SelectedSpaceIdNotifier.new,
    );

/// Lists spaces and drives [selectedSpaceIdProvider].
class SpacesDirectory extends HookConsumerWidget {
  /// Creates the directory.
  const SpacesDirectory({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final metrics = RefugeMetrics.of(context);
    final spaces = sortCommunitySpaces(ref.watch(communitySpacesProvider));
    final selectedId = ref.watch(selectedSpaceIdProvider);
    final notifier = ref.read(selectedSpaceIdProvider.notifier);

    return Semantics(
      identifier: 'spaces_tab',
      container: true,
      label: 'Spaces',
      hint: 'Fellowship spaces that filter the home feed',
      child: Column(
        key: const Key('belong_spaces_directory_list'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: metrics.gap,
            runSpacing: metrics.gap,
            children: [
              Semantics(
                identifier: 'spaces_filter_all',
                button: true,
                label: 'All spaces',
                selected: selectedId == null,
                child: FilterChip(
                  key: const Key('spaces_filter_all'),
                  label: Text('All spaces', style: theme.textTheme.labelLarge),
                  selected: selectedId == null,
                  onSelected: (_) => notifier.clear(),
                ),
              ),
            ],
          ),
          metrics.gapBox,
          for (final space in spaces) ...[
            Semantics(
              identifier: 'space_tile_${space.slug}',
              button: true,
              selected: selectedId == space.id,
              label: '${space.title}. ${space.description}',
              hint: 'Toggles the ${space.title} feed filter',
              onTap: () => notifier.toggle(space.id),
              excludeSemantics: true,
              child: Card(
                key: Key('spaces_directory_card_${space.id}'),
                color: selectedId == space.id
                    ? theme.colorScheme.primaryContainer
                    : null,
                child: InkWell(
                  onTap: () => notifier.toggle(space.id),
                  child: Padding(
                    padding: metrics.pagePadding,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(space.title, style: theme.textTheme.titleSmall),
                        metrics.gapBox,
                        Text(
                          space.description,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            metrics.gapBox,
          ],
        ],
      ),
    );
  }
}
