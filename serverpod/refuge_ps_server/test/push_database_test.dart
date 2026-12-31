import 'package:refuge_ps_server/src/crud/crud_gateway.dart';
import 'package:refuge_ps_server/src/push/push_api.dart';
import 'package:test/test.dart';

import 'integration/test_tools/serverpod_test_tools.dart';

void main() {
  withServerpod('push database', (sessionBuilder, endpoints) {
    test('stores devices and claims each delivery once', () async {
      final sql = SessionCrudSql(sessionBuilder.build());
      await PushDatabaseSchema().ensure(sql);
      final store = SqlPushDeviceStore(sql);
      await store.upsertDevice(
        const PushDevice(uid: 'test-a', enabled: true, schedule: 'twiceDaily', fcmToken: 'device'),
      );
      expect((await store.readDevice('test-a'))!.fcmToken, 'device');
      await store.upsertDevice(
        const PushDevice(uid: 'test-a', enabled: false, schedule: 'muted', fcmToken: ''),
      );
      expect((await store.readDevice('test-a'))!.enabled, isFalse);
      expect(await store.claimDelivery('test-message', 'test-a'), isTrue);
      expect(await store.claimDelivery('test-message', 'test-a'), isFalse);
      await store.releaseDelivery('test-message', 'test-a');
      expect(await store.claimDelivery('test-message', 'test-a'), isTrue);
    });
  });
}
