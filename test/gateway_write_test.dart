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
    expect(() => planGatewayBatch(const []), throwsArgumentError);

    final left = <String, Object?>{'body': 'short'};
    final right = <String, Object?>{'body': 'short'};
    final snapshotted = [
      planGatewayWrite(
        op: 'PUT',
        table: 'sanctuary_reflections',
        id: 'reflection-left',
        opData: left,
        config: FeatureConfig.communityOnly,
      ),
      planGatewayWrite(
        op: 'PUT',
        table: 'sanctuary_reflections',
        id: 'reflection-right',
        opData: right,
        config: FeatureConfig.communityOnly,
      ),
    ];
    left['body'] = 'x' * 40000;
    right['body'] = 'x' * 40000;
    expect(planGatewayBatches(snapshotted), hasLength(1));
    expect(
      (planGatewayBatches(snapshotted).single['crud']! as List).first,
      containsPair('opData', {'body': 'short'}),
    );

    final tags = <Object?>['a'];
    final meta = <String, Object?>{'note': 'short'};
    final nested = [
      planGatewayWrite(
        op: 'PUT',
        table: 'sanctuary_reflections',
        id: 'reflection-tags',
        opData: {'body': 'short', 'tags': tags},
        config: FeatureConfig.communityOnly,
      ),
      planGatewayWrite(
        op: 'PUT',
        table: 'sanctuary_reflections',
        id: 'reflection-meta',
        opData: {'body': 'short', 'meta': meta},
        config: FeatureConfig.communityOnly,
      ),
    ];
    tags.add('x' * 40000);
    meta['note'] = 'x' * 40000;
    final postedNested = planGatewayBatches(nested);
    expect(postedNested, hasLength(1));
    expect(
      (postedNested.single['crud']! as List).first,
      containsPair('opData', {
        'body': 'short',
        'tags': ['a'],
      }),
    );
  });

  test(
    'uploads split at 50 operations and 64 KiB, then stop on failure',
    () async {
      final small = [
        for (var index = 0; index < gatewayBatchLimit + 1; index++)
          planGatewayWrite(
            op: 'DELETE',
            table: 'sanctuary_reflections',
            id: 'reflection-$index',
            config: FeatureConfig.communityOnly,
          ),
      ];
      final split = planGatewayBatches(small, uploadId: 'split');
      expect(split, hasLength(2));
      expect(split.first['uploadId'], startsWith('split:0:'));
      expect(split.last['uploadId'], startsWith('split:1:'));
      expect(
        (split.first['uploadId'] as String).length,
        'split:0:'.length + 64,
      );
      expect((split.first['crud']! as List).length, gatewayBatchLimit);
      expect((split.last['crud']! as List).length, 1);
      expect(() => planGatewayBatches(small), throwsArgumentError);
      expect(() => planGatewayBatch(small), throwsArgumentError);

      final bulky = planGatewayWrite(
        op: 'PUT',
        table: 'sanctuary_reflections',
        id: 'reflection-big',
        opData: {'body': 'x' * 40000},
        config: FeatureConfig.communityOnly,
      );
      final pair = planGatewayBatches([bulky, bulky], uploadId: 'pair');
      expect(pair, hasLength(2));
      expect(pair.first['uploadId'], startsWith('pair:0:'));
      expect(pair.last['uploadId'], startsWith('pair:1:'));
      expect(() => planGatewayBatches([bulky, bulky]), throwsArgumentError);

      GatewayWrite chunk(String body) => planGatewayWrite(
        op: 'PATCH',
        table: 'sanctuary_reflections',
        id: 'reflection-1',
        opData: {'body': body},
        config: FeatureConfig.communityOnly,
      );
      final repeated = [
        chunk('A' * 40000),
        chunk('B' * 40000),
        chunk('A' * 40000),
      ];
      expect(() => planGatewayBatches(repeated), throwsArgumentError);
      final named = planGatewayBatches(repeated, uploadId: 'aba');
      final retriedBodies = planGatewayBatches(repeated, uploadId: 'aba');
      expect(named.map((body) => '${body['uploadId']}'.substring(0, 6)), [
        'aba:0:',
        'aba:1:',
        'aba:2:',
      ]);
      expect(retriedBodies, named);
      final corrected = planGatewayBatches([
        chunk('C' * 40000),
        chunk('B' * 40000),
        chunk('A' * 40000),
      ], uploadId: 'aba');
      expect(corrected.first['uploadId'], isNot(named.first['uploadId']));
      expect(corrected[1]['uploadId'], named[1]['uploadId']);
      expect(corrected[2]['uploadId'], named[2]['uploadId']);
      final resumed = planGatewayBatches(
        [chunk('C' * 40000), chunk('A' * 40000)],
        uploadId: 'aba',
        committed: [named.first],
      );
      expect(resumed.first, named.first);
      expect(resumed[1]['uploadId'], startsWith('aba:1:'));
      expect(resumed[1]['uploadId'], isNot(named[1]['uploadId']));
      expect(resumed[2]['uploadId'], startsWith('aba:2:'));
      expect(resumed[2]['uploadId'], named[2]['uploadId']);
      expect(
        () => planGatewayBatches([
          planGatewayWrite(
            op: 'PUT',
            table: 'sanctuary_reflections',
            id: 'reflection-huge',
            opData: {'body': 'x' * gatewayBatchMaxBytes},
            config: FeatureConfig.communityOnly,
          ),
        ]),
        throwsArgumentError,
      );

      final posted = <Map<String, Object?>>[];
      await expectLater(
        postGatewayBatches(
          writes: small,
          uploadId: 'split',
          post:
              ({
                required String httpMethod,
                required String path,
                required Map<String, Object?> body,
              }) async {
                expect(httpMethod, small.first.httpMethod);
                expect(httpMethod, 'POST');
                expect(path, '/batch');
                posted.add(body);
                return posted.length == 1 ? 409 : 200;
              },
        ),
        throwsA(
          isA<GatewayUploadException>()
              .having((error) => error.mayCorrect, 'mayCorrect', isTrue)
              .having((error) => error.confirmed, 'confirmed', isEmpty)
              .having((error) => error.uncertain, 'uncertain', isEmpty)
              .having(
                (error) => error.pending,
                'pending',
                small.take(gatewayBatchLimit),
              )
              .having(
                (error) => error.unsent,
                'unsent',
                small.skip(gatewayBatchLimit),
              ),
        ),
      );
      expect(posted, hasLength(1));
      final resumedPosts = <Map<String, Object?>>[];
      Object? resumedFailure;
      try {
        await postGatewayBatches(
          writes: repeated,
          uploadId: 'aba',
          post:
              ({
                required String httpMethod,
                required String path,
                required Map<String, Object?> body,
              }) async {
                resumedPosts.add(body);
                return resumedPosts.length == 2 ? 409 : 200;
              },
        );
      } on GatewayUploadException catch (error) {
        resumedFailure = error;
        expect(error.mayCorrect, isTrue);
        expect(error.confirmed, [named.first]);
        expect(error.uncertain, isEmpty);
        expect(error.pending, [repeated[1]]);
        expect(error.unsent, [repeated.last]);
        final again = planGatewayBatches(
          [chunk('C' * 40000), ...error.unsent],
          uploadId: 'aba',
          committed: error.confirmed,
        );
        expect(again.first, named.first);
        expect(again[1]['uploadId'], isNot(named[1]['uploadId']));
      }
      expect(resumedFailure, isA<GatewayUploadException>());

      Object? unconfirmed;
      try {
        await postGatewayBatches(
          writes: repeated,
          uploadId: 'aba',
          post:
              ({
                required String httpMethod,
                required String path,
                required Map<String, Object?> body,
              }) async =>
                  body['uploadId'].toString().startsWith('aba:1:') ? 504 : 200,
        );
      } on GatewayUploadException catch (error) {
        unconfirmed = error;
        expect(error.mayCorrect, isFalse);
        expect(error.confirmed, [named.first]);
        expect(error.uncertain, hasLength(1));
        expect(error.uncertain.single.body, named[1]);
        expect(error.uncertain.single.writes, [repeated[1]]);
        expect(error.pending, isEmpty);
        expect(error.unsent, [repeated.last]);
        final kept = planGatewayBatches(
          [chunk('C' * 40000)],
          uploadId: 'aba',
          committed: [
            ...error.confirmed,
            for (final chunk in error.uncertain) chunk.body,
          ],
        );
        expect(kept[0], named[0]);
        expect(kept[1], named[1]);
        expect(kept[2]['uploadId'], isNot(named[2]['uploadId']));
      }
      expect(unconfirmed, isA<GatewayUploadException>());

      final stalled = unconfirmed! as GatewayUploadException;
      Object? resolved;
      try {
        await postGatewayBatches(
          writes: stalled.pending,
          unsent: stalled.unsent,
          confirmed: stalled.confirmed,
          uncertain: stalled.uncertain,
          uploadId: 'aba',
          replayUncertainFirst: !stalled.mayCorrect,
          post:
              ({
                required String httpMethod,
                required String path,
                required Map<String, Object?> body,
              }) async =>
                  body['uploadId'].toString().startsWith('aba:1:') ? 409 : 200,
        );
      } on GatewayUploadException catch (error) {
        resolved = error;
        expect(error.mayCorrect, isTrue);
        expect(error.confirmed, [named.first]);
        expect(error.uncertain, isEmpty);
        expect(error.pending, [repeated[1]]);
        expect(error.unsent, [repeated.last]);
      }
      expect(resolved, isA<GatewayUploadException>());

      Object? expired;
      try {
        await postGatewayBatches(
          writes: stalled.pending,
          unsent: stalled.unsent,
          confirmed: stalled.confirmed,
          uncertain: stalled.uncertain,
          uploadId: 'aba',
          replayUncertainFirst: !stalled.mayCorrect,
          post:
              ({
                required String httpMethod,
                required String path,
                required Map<String, Object?> body,
              }) async => 401,
        );
      } on GatewayUploadException catch (error) {
        expired = error;
        expect(error.mayCorrect, isFalse);
        expect(error.confirmed, stalled.confirmed);
        expect(error.uncertain, stalled.uncertain);
        expect(error.unsent, stalled.unsent);
      }
      expect(expired, isA<GatewayUploadException>());

      Object? dropped;
      try {
        await postGatewayBatches(
          writes: repeated,
          uploadId: 'aba',
          post:
              ({
                required String httpMethod,
                required String path,
                required Map<String, Object?> body,
              }) async {
                if (body['uploadId'].toString().startsWith('aba:1:')) {
                  throw StateError('socket closed');
                }
                return 200;
              },
        );
      } on GatewayUploadException catch (error) {
        dropped = error;
        expect(error.status, 0);
        expect(error.mayCorrect, isFalse);
        expect(error.cause, isA<StateError>());
        expect(error.confirmed, [named.first]);
        expect(error.uncertain.single.body, named[1]);
        expect(error.unsent, [repeated.last]);
      }
      expect(dropped, isA<GatewayUploadException>());

      GatewayWrite keyed(Map<String, Object?> data) => planGatewayWrite(
        op: 'PATCH',
        table: 'sanctuary_reflections',
        id: 'reflection-keys',
        opData: data,
        config: FeatureConfig.communityOnly,
      );
      final forward = planGatewayBatches([
        keyed({'b': 1, 'a': 2}),
      ], uploadId: 'keys');
      final backward = planGatewayBatches([
        keyed({'a': 2, 'b': 1}),
      ], uploadId: 'keys');
      expect(forward.single['uploadId'], backward.single['uploadId']);
      final ordered = planGatewayBatches([
        keyed({'a': 1}),
        keyed({'a': 2}),
      ], uploadId: 'order');
      final reversed = planGatewayBatches([
        keyed({'a': 2}),
        keyed({'a': 1}),
      ], uploadId: 'order');
      expect(ordered.single['uploadId'], isNot(reversed.single['uploadId']));

      final tagged = planGatewayBatches(small.take(2), uploadId: 'tx-7');
      final retried = planGatewayBatches(small.take(2), uploadId: 'tx-7');
      final later = planGatewayBatches(small.take(2), uploadId: 'tx-8');
      expect(tagged, retried);
      expect(tagged.single['uploadId'], startsWith('tx-7:0:'));
      expect(later.single['uploadId'], startsWith('tx-8:0:'));
      expect(
        () => planGatewayBatches(small.take(1), uploadId: ''),
        throwsArgumentError,
      );
      var idle = 0;
      await postGatewayBatches(
        writes: const [],
        post:
            ({
              required String httpMethod,
              required String path,
              required Map<String, Object?> body,
            }) async {
              idle++;
              return 200;
            },
      );
      expect(idle, 0);
      expect(
        () => planGatewayBatches([small.first], uploadId: 'a' * 62),
        throwsArgumentError,
      );
      final wide = List<GatewayWrite>.filled(
        gatewayBatchLimit * 10 + 1,
        small.first,
      );
      expect(
        () => planGatewayBatches(wide, uploadId: 'b' * 61),
        throwsArgumentError,
      );
      final fitted = planGatewayBatches(wide, uploadId: 'b' * 60);
      expect(fitted.last['uploadId'], startsWith('${'b' * 60}:10:'));
      expect((fitted.last['uploadId'] as String).length, 128);
    },
  );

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

  test(
    'replayUncertainFirst keeps pending tail and caller unsent on failure',
    () async {
      GatewayWrite note(String suffix) => planGatewayWrite(
        op: 'PUT',
        table: 'sanctuary_reflections',
        id: 'r-$suffix',
        opData: {'body': 'X' * 40000},
        config: FeatureConfig.communityOnly,
      );

      final w0 = note('0');
      final w1 = note('1');
      final u0 = note('2');
      final prior = GatewayChunk(
        body: planGatewayBatch([note('u')], uploadId: 'u'),
      );

      Object? failure;
      try {
        await postGatewayBatches(
          writes: [w0, w1],
          unsent: [u0],
          uncertain: [prior],
          uploadId: 'mix',
          replayUncertainFirst: true,
          post:
              ({
                required String httpMethod,
                required String path,
                required Map<String, Object?> body,
              }) async =>
                  body['uploadId'] == prior.body['uploadId'] ? 200 : 504,
        );
      } on GatewayUploadException catch (error) {
        failure = error;
        expect(error.status, 504);
        expect(error.mayCorrect, isFalse);
        expect(error.confirmed, [prior.body]);
        expect(error.uncertain.single.writes, [w0]);
        expect(error.pending, isEmpty);
        expect(error.unsent, [w1, u0]);
      }
      expect(failure, isA<GatewayUploadException>());
    },
  );
}
