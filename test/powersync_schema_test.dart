import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/data/powersync_schema.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';

void main() {
  test('community without messages omits the direct_messages table', () {
    final schema = schemaFor(FeatureConfig.communityWithoutDirectMessages);
    final names = schema.tables.map((table) => table.name);
    expect(names, isNot(contains('direct_messages')));
    expect(names, contains('sanctuary_reflections'));
    expect(names, contains('sanctuary_comments'));
  });

  test('courses only syncs no community tables', () {
    final schema = schemaFor(FeatureConfig.coursesOnly);
    expect(schema.tables, isEmpty);
  });
}
