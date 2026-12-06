import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/data/gateway_write.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';

void main() {
  test('a put keeps the id and a delete has no body', () {
    final put = planGatewayWrite(
      op: 'PUT',
      table: 'sanctuary_reflections',
      id: 'reflection-1',
      opData: const {'body': 'A quiet note', 'author_id': 'maya'},
      config: FeatureConfig.communityOnly,
    );
    expect(put.method, 'PUT');
    expect(put.path, '/api/crud/sanctuary_reflections/reflection-1');
    expect(put.body?['id'], 'reflection-1');

    final delete = planGatewayWrite(
      op: 'DELETE',
      table: 'sanctuary_reflections',
      id: 'reflection-1',
      config: FeatureConfig.communityOnly,
    );
    expect(delete.method, 'DELETE');
    expect(delete.body, isNull);
  });

  test('a disabled direct message is not uploaded', () {
    expect(
      () => planGatewayWrite(
        op: 'PUT',
        table: 'direct_messages',
        id: 'dm-1',
        opData: const {'body': 'hidden'},
        config: FeatureConfig.communityWithoutDirectMessages,
      ),
      throwsStateError,
    );
  });
}
