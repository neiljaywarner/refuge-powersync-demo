// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/spaces/spaces_directory.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';
import 'package:refuge_powersync_demo/src/ui/refuge_theme.dart';
import 'package:refuge_ui/refuge_ui.dart';

void main() {
  final clock = DateTime.utc(2026, 12, 6, 20, 31, 45);

  const unsortedSpaces = [
    CommunitySpace(
      id: 'space-study',
      slug: 'study',
      title: 'Study',
      description: 'Passages and questions',
      sortOrder: 2,
    ),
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
  ];

  final reflections = [
    ReflectionNote(
      id: 'r-notes',
      authorId: 'maya',
      authorName: 'Maya',
      spaceId: 'space-notes',
      body: 'Note alpha',
      createdAt: clock,
    ),
    ReflectionNote(
      id: 'r-prayer',
      authorId: 'alex',
      authorName: 'Alex',
      spaceId: 'space-prayer',
      body: 'Prayer beta',
      createdAt: clock,
    ),
    ReflectionNote(
      id: 'r-study',
      authorId: 'jordan',
      authorName: 'Jordan',
      spaceId: 'space-study',
      body: 'Study gamma',
      createdAt: clock,
    ),
  ];

  group('sortCommunitySpaces', () {
    test('orders by sortOrder ascending', () {
      final sorted = sortCommunitySpaces(unsortedSpaces);
      expect(sorted.map((s) => s.title).toList(), [
        'Reading table',
        'Prayer',
        'Study',
      ]);
      expect(sorted.map((s) => s.description).toList(), [
        'A shared reading table',
        'Requests and thanks',
        'Passages and questions',
      ]);
    });
  });

  group('filterReflectionsBySpace', () {
    test('returns all reflections when filter is null', () {
      expect(
        filterReflectionsBySpace(
          reflections: reflections,
          selectedSpaceId: null,
        ).map((n) => n.body),
        ['Note alpha', 'Prayer beta', 'Study gamma'],
      );
    });

    test('keeps only matching spaceId', () {
      expect(
        filterReflectionsBySpace(
          reflections: reflections,
          selectedSpaceId: 'space-prayer',
        ).map((n) => n.body),
        ['Prayer beta'],
      );
    });
  });

  Widget harness({required List<CommunitySpace> spaces}) {
    return ProviderScope(
      overrides: [
        communitySpacesProvider.overrideWithValue(spaces),
        featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
        demoSessionProvider.overrideWith(
          () => _FixedReflectionsSession(reflections),
        ),
      ],
      child: MaterialApp(
        theme: refugeTheme(SensoryMode.sage),
        home: const Scaffold(
          body: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [SpacesDirectory(), _FilteredReflectionList()],
            ),
          ),
        ),
      ),
    );
  }

  testWidgets(
    'directory lists spaces in sortOrder with titles and descriptions',
    (tester) async {
      await tester.pumpWidget(harness(spaces: unsortedSpaces));
      await tester.pumpAndSettle();

      final titles = tester
          .widgetList<Text>(find.byType(Text))
          .map((w) => w.data)
          .whereType<String>()
        .where(
          (t) => t == 'Reading table' || t == 'Prayer' || t == 'Study',
        )
        .toList();
    expect(titles, ['Reading table', 'Prayer', 'Study']);

      expect(find.text('A shared reading table'), findsOneWidget);
      expect(find.text('Requests and thanks'), findsOneWidget);
      expect(find.text('Passages and questions'), findsOneWidget);
    },
  );

  testWidgets('tapping a space filters reflections; clear restores all', (
    tester,
  ) async {
    await tester.pumpWidget(harness(spaces: demoCommunitySpacesFixture));
    await tester.pumpAndSettle();

    expect(find.text('Note alpha'), findsOneWidget);
    expect(find.text('Prayer beta'), findsOneWidget);
    expect(find.text('Study gamma'), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('spaces_directory_card_space-prayer')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Prayer beta'), findsOneWidget);
    expect(find.text('Note alpha'), findsNothing);
    expect(find.text('Study gamma'), findsNothing);

    await tester.tap(
      find.byKey(const Key('spaces_directory_card_space-prayer')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Note alpha'), findsOneWidget);
    expect(find.text('Prayer beta'), findsOneWidget);
    expect(find.text('Study gamma'), findsOneWidget);

    await tester.tap(find.text('All spaces'));
    await tester.pumpAndSettle();
    expect(find.text('Note alpha'), findsOneWidget);
    expect(find.text('Prayer beta'), findsOneWidget);
  });
}

class _FixedReflectionsSession extends DemoSessionNotifier {
  _FixedReflectionsSession(this.notes);

  final List<ReflectionNote> notes;

  @override
  DemoSession build() => DemoSession.initial.copyWith(reflections: notes);
}

class _FilteredReflectionList extends ConsumerWidget {
  const _FilteredReflectionList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(demoSessionProvider);
    final selected = ref.watch(selectedSpaceIdProvider);
    final visible = filterReflectionsBySpace(
      reflections: session.reflections,
      selectedSpaceId: selected,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final note in visible)
          Text(note.body, key: Key('body_${note.id}')),
      ],
    );
  }
}
