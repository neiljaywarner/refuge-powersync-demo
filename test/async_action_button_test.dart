import 'dart:async';

// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/widgets/async_action_button.dart';

void main() {
  Widget harness(Widget child) => MaterialApp(home: Scaffold(body: child));

  Finder spinner() => find.byKey(const Key('async_action_button_spinner'));

  FilledButton filled(WidgetTester tester) =>
      tester.widget<FilledButton>(find.byType(FilledButton));

  testWidgets('shows the idle label and stays enabled', (tester) async {
    await tester.pumpWidget(
      harness(AsyncActionButton(onPressed: () async {}, label: 'Save')),
    );

    expect(find.text('Save'), findsOneWidget);
    expect(spinner(), findsNothing);
    expect(filled(tester).onPressed, isNotNull);
  });

  testWidgets('rapid double-tap invokes onPressed only once while in flight', (
    tester,
  ) async {
    final gate = Completer<void>();
    var calls = 0;

    await tester.pumpWidget(
      harness(
        AsyncActionButton(
          onPressed: () {
            calls += 1;
            return gate.future;
          },
          label: 'Send',
        ),
      ),
    );

    await tester.tap(find.text('Send'));
    await tester.tap(find.byType(AsyncActionButton), warnIfMissed: false);
    await tester.pump();

    expect(calls, 1);
    expect(spinner(), findsOneWidget);
    expect(find.text('Send'), findsNothing);
    expect(filled(tester).onPressed, isNull);

    gate.complete();
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(spinner(), findsNothing);
    expect(find.text('Send'), findsOneWidget);
    expect(filled(tester).onPressed, isNotNull);
  });

  testWidgets('re-enables after the action completes', (tester) async {
    final gate = Completer<void>();

    await tester.pumpWidget(
      harness(
        AsyncActionButton(onPressed: () => gate.future, label: 'Continue'),
      ),
    );

    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(spinner(), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();

    expect(spinner(), findsNothing);
    expect(find.text('Continue'), findsOneWidget);
    expect(filled(tester).onPressed, isNotNull);
  });

  testWidgets('re-enables after the action throws', (tester) async {
    final gate = Completer<void>();

    await tester.pumpWidget(
      harness(AsyncActionButton(onPressed: () => gate.future, label: 'Retry')),
    );

    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(spinner(), findsOneWidget);
    expect(filled(tester).onPressed, isNull);

    gate.completeError(StateError('network'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(spinner(), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    expect(filled(tester).onPressed, isNotNull);
  });

  testWidgets('completion after dispose does not throw', (tester) async {
    final gate = Completer<void>();

    await tester.pumpWidget(
      harness(AsyncActionButton(onPressed: () => gate.future, label: 'Hold')),
    );

    await tester.tap(find.text('Hold'));
    await tester.pump();
    expect(spinner(), findsOneWidget);

    await tester.pumpWidget(harness(const SizedBox.shrink()));
    gate.complete();
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('error after dispose does not throw', (tester) async {
    final gate = Completer<void>();

    await tester.pumpWidget(
      harness(AsyncActionButton(onPressed: () => gate.future, label: 'Hold')),
    );

    await tester.tap(find.text('Hold'));
    await tester.pump();

    await tester.pumpWidget(harness(const SizedBox.shrink()));
    gate.completeError(StateError('gone'));
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('null onPressed disables the button', (tester) async {
    await tester.pumpWidget(
      harness(const AsyncActionButton(onPressed: null, label: 'Save')),
    );

    expect(filled(tester).onPressed, isNull);
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(spinner(), findsNothing);
  });

  testWidgets('announces the busy semantics label while running', (
    tester,
  ) async {
    final gate = Completer<void>();
    final handle = tester.ensureSemantics();

    await tester.pumpWidget(
      harness(
        AsyncActionButton(
          onPressed: () => gate.future,
          label: 'Send',
          busyLabel: 'Sending',
        ),
      ),
    );

    expect(find.bySemanticsLabel('Send'), findsOneWidget);

    await tester.tap(find.text('Send'));
    await tester.pump();

    expect(find.bySemanticsLabel('Sending'), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
    handle.dispose();
  });

  testWidgets('child-only buttons keep the child accessible name while busy', (
    tester,
  ) async {
    final gate = Completer<void>();
    final handle = tester.ensureSemantics();

    await tester.pumpWidget(
      harness(
        AsyncActionButton(
          onPressed: () => gate.future,
          child: const Text('Save'),
        ),
      ),
    );

    expect(find.bySemanticsLabel('Save'), findsOneWidget);

    await tester.tap(find.byType(AsyncActionButton));
    await tester.pump();

    expect(spinner(), findsOneWidget);
    expect(find.bySemanticsLabel('Save'), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();

    expect(spinner(), findsNothing);
    expect(find.bySemanticsLabel('Save'), findsOneWidget);
    handle.dispose();
  });

  testWidgets(
    'label or semanticLabel replaces child semantics without duplicating',
    (tester) async {
      final handle = tester.ensureSemantics();

      await tester.pumpWidget(
        harness(
          Column(
            children: [
              AsyncActionButton(
                onPressed: () async {},
                label: 'Save',
                child: const Text('Save'),
              ),
              AsyncActionButton(
                onPressed: () async {},
                label: 'Visible',
                semanticLabel: 'Save',
                child: const Text('Visible'),
              ),
            ],
          ),
        ),
      );

      expect(find.bySemanticsLabel('Save'), findsNWidgets(2));
      expect(find.bySemanticsLabel('Visible'), findsNothing);
      handle.dispose();
    },
  );

  testWidgets('outlined and text variants render their labels', (tester) async {
    await tester.pumpWidget(
      harness(
        Column(
          children: [
            AsyncActionButton(
              onPressed: () async {},
              label: 'Outline',
              variant: .outlined,
            ),
            AsyncActionButton(
              onPressed: () async {},
              label: 'Plain',
              variant: .text,
            ),
          ],
        ),
      ),
    );

    expect(find.byType(OutlinedButton), findsOneWidget);
    expect(find.byType(TextButton), findsOneWidget);
    expect(find.text('Outline'), findsOneWidget);
    expect(find.text('Plain'), findsOneWidget);
  });
}
