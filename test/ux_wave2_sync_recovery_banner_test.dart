// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/ui/sync_recovery_banner.dart';

void main() {
  testWidgets('SyncRecoveryBanner stays hidden when online with no upload error', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SyncRecoveryBanner(isOffline: false))),
    );
    expect(find.byKey(const Key('sync_recovery_banner')), findsNothing);
  });

  testWidgets('SyncRecoveryBanner shows liveRegion offline copy and fires Reconnect', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      var reconnected = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SyncRecoveryBanner(isOffline: true, onReconnect: () => reconnected = true),
          ),
        ),
      );

      final banner = find.byKey(const Key('sync_recovery_banner'));
      expect(banner, findsOneWidget);
      expect(find.text('You are offline'), findsOneWidget);
      expect(
        tester
            .getSemantics(find.bySemanticsIdentifier('sync_recovery_banner'))
            .flagsCollection
            .isLiveRegion,
        isTrue,
      );

      await tester.tap(find.byKey(const Key('sync_recovery_reconnect_button')));
      await tester.pump();
      expect(reconnected, isTrue);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('SyncRecoveryBanner shows upload-failure recovery copy and fires Retry', (
    tester,
  ) async {
    var retried = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SyncRecoveryBanner(
            isOffline: false,
            uploadError: 'Your note could not upload. Try again when your signal returns.',
            onRetryUpload: () => retried = true,
          ),
        ),
      ),
    );

    expect(find.text('Sync paused'), findsOneWidget);
    expect(
      find.text('Your note could not upload. Try again when your signal returns.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('sync_recovery_retry_button')));
    await tester.pump();
    expect(retried, isTrue);
  });
}
