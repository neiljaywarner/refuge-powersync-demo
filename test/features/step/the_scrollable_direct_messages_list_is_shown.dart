// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/messages/direct_messages_list.dart';
import 'package:refuge_powersync_demo/src/ui/refuge_theme.dart';
import 'package:refuge_ui/refuge_ui.dart';

/// Usage: the scrollable direct messages list is shown
Future<void> theScrollableDirectMessagesListIsShown(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: refugeTheme(SensoryMode.sage),
      home: Scaffold(
        body: DirectMessagesList(
          messagesEnabled: true,
          personaId: 'maya',
          messages: [
            for (var i = 1; i <= 20; i++)
              DirectMessageRow(
                id: 'dm-maya-$i',
                senderName: 'Alex',
                body: 'Note $i',
                createdAt: DateTime.utc(2026, 12, 16, 18, i),
                personaId: 'maya',
              ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
