// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/messages/direct_messages_list.dart';
import 'package:refuge_powersync_demo/src/ui/refuge_theme.dart';
import 'package:refuge_ui/refuge_ui.dart';

void main() {
  final mayaNote = DirectMessageRow(
    id: 'dm-maya-1',
    senderName: 'Alex',
    body: 'Checking in after group.',
    createdAt: DateTime.utc(2026, 12, 16, 18, 30),
    personaId: 'maya',
  );
  final alexNote = DirectMessageRow(
    id: 'dm-alex-1',
    senderName: 'Jordan',
    body: 'A note meant for Alex.',
    createdAt: DateTime.utc(2026, 12, 16, 19, 5),
    personaId: 'alex',
  );

  Widget app({
    required bool messagesEnabled,
    required String personaId,
    required List<DirectMessageRow> messages,
  }) => MaterialApp(
    theme: refugeTheme(SensoryMode.sage),
    home: Scaffold(
      body: DirectMessagesList(
        messagesEnabled: messagesEnabled,
        personaId: personaId,
        messages: messages,
      ),
    ),
  );

  testWidgets(
    'lists direct messages for the selected persona when the module is on',
    (tester) async {
      await tester.pumpWidget(
        app(
          messagesEnabled: true,
          personaId: 'maya',
          messages: [mayaNote, alexNote],
        ),
      );

      expect(find.text('Messages'), findsOneWidget);
      expect(find.text('Alex'), findsOneWidget);
      expect(find.text('Checking in after group.'), findsOneWidget);
      expect(find.text('2026-12-16 18:30 UTC'), findsOneWidget);
      expect(find.text('A note meant for Alex.'), findsNothing);
      expect(find.text('Jordan'), findsNothing);
      expect(
        find.bySemanticsLabel(
          'Message from Alex at 2026-12-16 18:30 UTC: Checking in after group.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('renders nothing labeled Messages when the module is off', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        messagesEnabled: false,
        personaId: 'maya',
        messages: [mayaNote, alexNote],
      ),
    );

    expect(find.text('Messages'), findsNothing);
    expect(find.text('Checking in after group.'), findsNothing);
    expect(find.text('No messages yet'), findsNothing);
    expect(find.byType(DirectMessagesList), findsOneWidget);
    expect(find.byType(SizedBox), findsWidgets);
  });

  testWidgets(
    'shows a calm empty state when the module is on and no rows match',
    (tester) async {
      await tester.pumpWidget(
        app(messagesEnabled: true, personaId: 'maya', messages: [alexNote]),
      );

      expect(find.text('Messages'), findsOneWidget);
      expect(find.text('No messages yet'), findsOneWidget);
      expect(
        find.text('Notes for this person will appear here.'),
        findsOneWidget,
      );
      expect(find.text('A note meant for Alex.'), findsNothing);
    },
  );

  List<DirectMessageRow> twentyMayaNotes() => [
    for (var i = 1; i <= 20; i++)
      DirectMessageRow(
        id: 'dm-maya-$i',
        senderName: 'Alex',
        body: 'Note $i',
        createdAt: DateTime.utc(2026, 12, 16, 18, i),
        personaId: 'maya',
      ),
  ];

  void bindPhoneViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('heading semantics announce Messages once', (tester) async {
    final handle = tester.ensureSemantics();

    await tester.pumpWidget(
      app(messagesEnabled: true, personaId: 'maya', messages: [mayaNote]),
    );

    expect(find.bySemanticsLabel('Messages'), findsOneWidget);
    expect(find.bySemanticsLabel('Messages\nMessages'), findsNothing);
    expect(
      tester.getSemantics(find.text('Messages')),
      matchesSemantics(label: 'Messages', isHeader: true),
    );
    handle.dispose();
  });

  testWidgets(
    'scrolls to the 20th matching row on a phone-sized viewport without overflow',
    (tester) async {
      bindPhoneViewport(tester);

      await tester.pumpWidget(
        app(
          messagesEnabled: true,
          personaId: 'maya',
          messages: twentyMayaNotes(),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Note 1'), findsOneWidget);
      expect(find.text('Note 20'), findsNothing);

      await tester.scrollUntilVisible(
        find.text('Note 20'),
        300,
        scrollable: find.byType(Scrollable),
      );
      await tester.pumpAndSettle();

      expect(find.text('Note 20'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unconstrained host can scroll a long matching list without overflow',
    (tester) async {
      bindPhoneViewport(tester);

      await tester.pumpWidget(
        MaterialApp(
          theme: refugeTheme(SensoryMode.sage),
          home: Scaffold(
            body: SingleChildScrollView(
              child: DirectMessagesList(
                messagesEnabled: true,
                personaId: 'maya',
                messages: twentyMayaNotes(),
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(
        find.text('Note 20'),
        300,
        scrollable: find.byType(Scrollable),
      );
      await tester.pumpAndSettle();

      expect(find.text('Note 20'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
