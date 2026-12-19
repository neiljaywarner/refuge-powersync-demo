// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/profile/profile.dart';
import 'package:refuge_powersync_demo/src/ui/refuge_theme.dart';
import 'package:refuge_ui/refuge_ui.dart';

void main() {
  MemberDirectoryController seeded() => MemberDirectoryController();

  Widget harness({
    required MemberDirectoryController controller,
    required Widget home,
    double textScale = 1,
  }) => MaterialApp(
    theme: refugeTheme(SensoryMode.sage),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Scaffold(body: home),
  );

  Future<void> tapKey(WidgetTester tester, Key key) async {
    final finder = find.byKey(key);
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await tester.pump();
  }

  test('monogram uses grapheme initials and a fallback glyph', () {
    expect(memberMonogram('Maya'), 'M');
    expect(memberMonogram('Alex River'), 'AR');
    expect(memberMonogram('  '), '?');
    expect(memberMonogram('Émile Dupont'), 'ÉD');
    expect(memberMonogram('😀 Helper'), '😀H');
  });

  test('blank display names fail validation', () {
    expect(validateDisplayName(''), 'Display name cannot be blank.');
    expect(validateDisplayName('   '), 'Display name cannot be blank.');
    expect(validateDisplayName('Maya'), isNull);
  });

  test('directory lists only members with listedInDirectory true', () {
    final controller = MemberDirectoryController(
      members: const [
        MemberProfile(id: 'maya', displayName: 'Maya', bio: 'Reader'),
        MemberProfile(
          id: 'jordan',
          displayName: 'Jordan',
          bio: 'Tea',
          listedInDirectory: false,
        ),
      ],
    );
    addTearDown(controller.dispose);
    expect(controller.visibleMembers.map((m) => m.id), ['maya']);
  });

  test('search matches display name or bio without regard to case', () {
    final controller = seeded();
    addTearDown(controller.dispose);
    controller.setQuery('READING');
    expect(controller.visibleMembers.map((m) => m.id), ['maya']);
    controller.setQuery('welcome');
    expect(controller.visibleMembers.map((m) => m.id), ['alex']);
    controller.setQuery('zzz');
    expect(controller.visibleMembers, isEmpty);
  });

  test('saving a display name updates the in-memory directory', () {
    final controller = seeded();
    addTearDown(controller.dispose);
    expect(
      controller.saveProfile(
        memberId: 'maya',
        displayName: 'Maya Field',
        bio: 'Hosts the reading table.',
        pronouns: 'she/her',
        tagline: 'Evening reader',
        listedInDirectory: true,
      ),
      isTrue,
    );
    expect(controller.memberById('maya')?.displayName, 'Maya Field');
    expect(
      controller.visibleMembers.map((m) => m.displayName),
      contains('Maya Field'),
    );
  });

  testWidgets('editing display name updates the directory immediately', (
    tester,
  ) async {
    final controller = seeded();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      harness(
        controller: controller,
        home: MemberProfileSheet(controller: controller, memberId: 'maya'),
      ),
    );

    await tester.enterText(
      find.byKey(const Key('member_profile_display_name')),
      'Maya Field',
    );
    await tapKey(tester, const Key('member_profile_save'));

    await tester.pumpWidget(
      harness(
        controller: controller,
        home: MemberDirectoryView(controller: controller),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('member_directory_row_maya')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('member_directory_row_maya')),
        matching: find.text('Maya Field'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('turning off listedInDirectory removes the member', (
    tester,
  ) async {
    final controller = seeded();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      harness(
        controller: controller,
        home: MemberProfileSheet(controller: controller, memberId: 'maya'),
      ),
    );

    await tapKey(tester, const Key('member_profile_listed'));
    await tapKey(tester, const Key('member_profile_save'));

    await tester.pumpWidget(
      harness(
        controller: controller,
        home: MemberDirectoryView(controller: controller),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('member_directory_row_maya')), findsNothing);
    expect(find.byKey(const Key('member_directory_row_alex')), findsOneWidget);
  });

  testWidgets('search filters the directory by name or bio', (tester) async {
    final controller = seeded();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      harness(
        controller: controller,
        home: MemberDirectoryView(controller: controller),
      ),
    );

    expect(find.byKey(const Key('member_directory_row_maya')), findsOneWidget);
    expect(find.byKey(const Key('member_directory_row_alex')), findsOneWidget);
    expect(
      find.byKey(const Key('member_directory_row_jordan')),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const Key('member_directory_search')),
      'tea',
    );
    await tester.pump();

    expect(
      find.byKey(const Key('member_directory_row_jordan')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('member_directory_row_maya')), findsNothing);
    expect(find.byKey(const Key('member_directory_row_alex')), findsNothing);

    await tester.enterText(
      find.byKey(const Key('member_directory_search')),
      'ALEX',
    );
    await tester.pump();
    expect(find.byKey(const Key('member_directory_row_alex')), findsOneWidget);
    expect(find.byKey(const Key('member_directory_row_jordan')), findsNothing);
  });

  testWidgets('tapping a listed member opens the read-only profile dialog', (
    tester,
  ) async {
    final controller = seeded();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      harness(
        controller: controller,
        home: MemberDirectoryView(controller: controller),
      ),
    );

    await tester.tap(find.byKey(const Key('member_directory_row_maya')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('other_member_profile_dialog')),
      findsOneWidget,
    );
    expect(find.text('Hosts the reading table.'), findsWidgets);
    expect(find.text('she/her'), findsOneWidget);
    expect(find.byKey(const Key('member_profile_save')), findsNothing);
  });

  testWidgets('blank display name shows an inline validation error', (
    tester,
  ) async {
    final controller = seeded();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      harness(
        controller: controller,
        home: MemberProfileSheet(controller: controller, memberId: 'maya'),
      ),
    );

    await tester.enterText(
      find.byKey(const Key('member_profile_display_name')),
      '   ',
    );
    await tapKey(tester, const Key('member_profile_save'));

    expect(find.text('Display name cannot be blank.'), findsOneWidget);
    expect(controller.memberById('maya')?.displayName, 'Maya');
  });

  testWidgets('profile sheet and dialog stay usable at text scale 3.0', (
    tester,
  ) async {
    final controller = seeded();
    addTearDown(controller.dispose);
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      harness(
        controller: controller,
        textScale: 3,
        home: MemberProfileSheet(controller: controller, memberId: 'maya'),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const Key('member_profile_sheet_scroll')),
      findsOneWidget,
    );
    await tester.drag(
      find.byKey(const Key('member_profile_sheet_scroll')),
      const Offset(0, -240),
    );
    await tester.pump();
    expect(find.byKey(const Key('member_profile_save')), findsOneWidget);

    await tester.pumpWidget(
      harness(
        controller: controller,
        textScale: 3,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showOtherMemberProfileDialog(
              context,
              controller.memberById('maya')!,
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const Key('other_member_profile_dialog')),
      findsOneWidget,
    );
  });

  testWidgets('directory search field shows pre-populated query on mount', (
    tester,
  ) async {
    final controller = seeded();
    addTearDown(controller.dispose);
    controller.setQuery('tea');

    await tester.pumpWidget(
      harness(
        controller: controller,
        home: MemberDirectoryView(controller: controller),
      ),
    );

    final field = tester.widget<TextField>(
      find.byKey(const Key('member_directory_search')),
    );
    expect(field.controller?.text, 'tea');
    expect(
      find.byKey(const Key('member_directory_row_jordan')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('member_directory_row_maya')), findsNothing);

    controller.setQuery('');
    await tester.pump();
    expect(field.controller?.text, isEmpty);
    expect(find.byKey(const Key('member_directory_row_maya')), findsOneWidget);
    expect(find.byKey(const Key('member_directory_row_alex')), findsOneWidget);
  });

  testWidgets(
    'changing memberId in place does not save the prior member text',
    (tester) async {
      final controller = seeded();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        harness(
          controller: controller,
          home: _ProfileMemberHost(controller: controller),
        ),
      );

      await tester.enterText(
        find.byKey(const Key('member_profile_display_name')),
        'Maya Tampered',
      );
      await tapKey(tester, const Key('switch_member_to_alex'));
      expect(
        tester
            .widget<TextField>(
              find.byKey(const Key('member_profile_display_name')),
            )
            .controller
            ?.text,
        'Alex',
      );
      await tapKey(tester, const Key('member_profile_save'));

      expect(controller.memberById('maya')?.displayName, 'Maya');
      expect(controller.memberById('alex')?.displayName, 'Alex');
    },
  );

  testWidgets('directory and sheet expose semantics actions and values', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final controller = seeded();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      harness(
        controller: controller,
        home: ListView(
          children: [
            SizedBox(
              height: 520,
              child: MemberProfileSheet(
                controller: controller,
                memberId: 'maya',
              ),
            ),
            SizedBox(
              height: 360,
              child: MemberDirectoryView(controller: controller),
            ),
          ],
        ),
      ),
    );

    final searchSemantics = tester
        .getSemantics(
          find.descendant(
            of: find.byKey(const Key('member_directory_search')),
            matching: find.byType(EditableText),
          ),
        )
        .getSemanticsData();
    expect(searchSemantics.flagsCollection.isTextField, isTrue);
    expect(searchSemantics.label, contains('Search'));

    await tester.tap(find.byKey(const Key('member_profile_display_name')));
    await tester.pump();

    final nameFieldSemantics = find.descendant(
      of: find.byKey(const Key('member_profile_display_name')),
      matching: find.byType(EditableText),
    );
    final nameSemantics = tester
        .getSemantics(nameFieldSemantics)
        .getSemanticsData();
    expect(nameSemantics.flagsCollection.isTextField, isTrue);
    expect(nameSemantics.value, contains('Maya'));
    expect(
      nameSemantics.hasAction(SemanticsAction.tap) ||
          nameSemantics.hasAction(SemanticsAction.setSelection) ||
          nameSemantics.hasAction(SemanticsAction.setText),
      isTrue,
    );

    final saveSemantics = tester
        .getSemantics(find.byKey(const Key('member_profile_save')))
        .getSemanticsData();
    expect(saveSemantics.hasAction(SemanticsAction.tap), isTrue);

    final listedSemantics = tester
        .getSemantics(
          find.descendant(
            of: find.byKey(const Key('member_profile_listed')),
            matching: find.byType(Switch),
          ),
        )
        .getSemanticsData();
    expect(listedSemantics.hasAction(SemanticsAction.tap), isTrue);

    final rowTileSemantics = tester
        .getSemantics(
          find.descendant(
            of: find.byKey(const Key('member_directory_row_maya')),
            matching: find.byType(ListTile),
          ),
        )
        .getSemanticsData();
    expect(rowTileSemantics.hasAction(SemanticsAction.tap), isTrue);
    final rowLabelSemantics = tester
        .getSemantics(find.byKey(const Key('member_directory_row_maya')))
        .getSemanticsData();
    expect(rowLabelSemantics.label, contains('Open profile for Maya'));

    handle.dispose();
  });
}

class _ProfileMemberHost extends StatefulWidget {
  const _ProfileMemberHost({required this.controller});

  final MemberDirectoryController controller;

  @override
  State<_ProfileMemberHost> createState() => _ProfileMemberHostState();
}

class _ProfileMemberHostState extends State<_ProfileMemberHost> {
  String _memberId = 'maya';

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: MemberProfileSheet(
          controller: widget.controller,
          memberId: _memberId,
        ),
      ),
      TextButton(
        key: const Key('switch_member_to_alex'),
        onPressed: () => setState(() => _memberId = 'alex'),
        child: const Text('Switch to Alex'),
      ),
    ],
  );
}
