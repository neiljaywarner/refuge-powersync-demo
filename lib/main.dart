// material_ui is not shipped in this Flutter SDK yet. The material library
// is the supported import until that package exists.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:refuge_core/refuge_core.dart';
import 'package:refuge_ui/refuge_ui.dart';

/// Public MIT Sanctuary shell.
///
/// Later milestones replace the static body with the PowerSync repository
/// and the HookConsumerWidget UI. This shell already consumes the Forgejo
/// packages so CI proves the hosted dependency edge.
class RefugePowerSyncDemoApp extends StatelessWidget {
  /// Creates the demo application.
  const RefugePowerSyncDemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    final flavor = DemoFlavor.bemademo;
    return MaterialApp(
      title: flavor.communityName,
      theme: SensoryThemeData.getTheme(SensoryMode.sage),
      home: Scaffold(
        appBar: AppBar(
          title: Text(flavor.communityName),
          actions: const [
            Padding(
              padding: EdgeInsets.only(right: 12),
              child: Center(
                child: LiveSyncStatusChip(state: SyncHealthState.offline),
              ),
            ),
          ],
        ),
        body: const Padding(
          padding: EdgeInsets.all(16),
          child: SanctuarySpaceHeader(
            title: 'Sanctuary',
            subtitle:
                'Self-hosted Postgres 16 and PowerSync Open Edition. '
                'Offline writes arrive in a later milestone.',
          ),
        ),
      ),
    );
  }
}

void main() {
  runApp(const RefugePowerSyncDemoApp());
}
