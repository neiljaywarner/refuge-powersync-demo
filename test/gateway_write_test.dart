import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/data/gateway_write.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';

void main() {
  test('PUT, PATCH, and DELETE encode ids and match server contract', () {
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

    final patch = planGatewayWrite(
      op: 'patch',
      table: 'sanctuary_reflections',
      id: 'row/with space',
      opData: const {'body': 'Edited note'},
      config: FeatureConfig.communityOnly,
    );
    expect(patch.method, 'PATCH');
    expect(patch.path, '/api/crud/sanctuary_reflections/row%2Fwith%20space');
    expect(patch.body, {'body': 'Edited note', 'id': 'row/with space'});

    final delete = planGatewayWrite(
      op: 'DELETE',
      table: 'sanctuary_reflections',
      id: 'reflection-1',
      config: FeatureConfig.communityOnly,
    );
    expect(delete.method, 'DELETE');
    expect(delete.body, isNull);
  });

  test(
    'disabled table throws StateError and bad id or op throws ArgumentError',
    () {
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
      expect(
        () => planGatewayWrite(
          op: 'PUT',
          table: 'sanctuary_reflections',
          id: '',
          opData: const {'body': 'empty'},
          config: FeatureConfig.communityOnly,
        ),
        throwsArgumentError,
      );
      expect(
        () => planGatewayWrite(
          op: 'TRUNCATE',
          table: 'sanctuary_reflections',
          id: 'reflection-1',
          config: FeatureConfig.communityOnly,
        ),
        throwsArgumentError,
      );
    },
  );
}
