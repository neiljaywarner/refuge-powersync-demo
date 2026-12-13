import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/data/gateway_write.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';

void main() {
  test('PUT, PATCH, and DELETE post one crud item to /batch', () {
    final put = planGatewayWrite(
      op: 'PUT',
      table: 'sanctuary_reflections',
      id: 'reflection-1',
      opData: const {'body': 'A quiet note', 'author_id': 'maya'},
      config: FeatureConfig.communityOnly,
    );
    expect(put.method, 'PUT');
    expect(put.httpMethod, 'POST');
    expect(put.path, '/batch');
    expect(put.body, {
      'crud': [
        {
          'op': 'PUT',
          'table': 'sanctuary_reflections',
          'id': 'reflection-1',
          'opData': {'body': 'A quiet note', 'author_id': 'maya'},
        },
      ],
    });

    final patch = planGatewayWrite(
      op: 'patch',
      table: 'sanctuary_reflections',
      id: 'row/with space',
      opData: const {'body': 'Edited note'},
      config: FeatureConfig.communityOnly,
    );
    expect(patch.method, 'PATCH');
    expect(patch.path, '/batch');
    expect(patch.crudItem, {
      'op': 'PATCH',
      'table': 'sanctuary_reflections',
      'id': 'row/with space',
      'opData': {'body': 'Edited note'},
    });

    final delete = planGatewayWrite(
      op: 'DELETE',
      table: 'sanctuary_reflections',
      id: 'reflection-1',
      config: FeatureConfig.communityOnly,
    );
    expect(delete.method, 'DELETE');
    expect(delete.opData, isNull);
    expect(delete.crudItem.containsKey('opData'), isFalse);

    expect(planGatewayBatch([put, delete]), {
      'crud': [put.crudItem, delete.crudItem],
    });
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
