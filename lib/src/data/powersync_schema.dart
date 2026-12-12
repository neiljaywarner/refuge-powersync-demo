import 'package:powersync/powersync.dart';

import '../features/feature_config.dart';

/// Local tables that mirror the Postgres community schema.
Schema schemaFor(FeatureConfig config) {
  const tables = {
    'sanctuary_spaces': [
      Column.text('slug'),
      Column.text('title'),
      Column.text('description'),
      Column.integer('sort_order'),
      Column.text('created_at'),
    ],
    'sanctuary_reflections': [
      Column.text('space_id'),
      Column.text('author_id'),
      Column.text('author_name'),
      Column.text('body'),
      Column.text('created_at'),
    ],
    'sanctuary_comments': [
      Column.text('reflection_id'),
      Column.text('parent_comment_id'),
      Column.text('author_id'),
      Column.text('author_name'),
      Column.text('body'),
      Column.text('created_at'),
    ],
    'direct_messages': [
      Column.text('sender_id'),
      Column.text('recipient_id'),
      Column.text('sender_name'),
      Column.text('body'),
      Column.text('created_at'),
    ],
    'member_profiles': [
      Column.text('display_name'),
      Column.integer('listed_in_directory'),
      Column.text('avatar_url'),
    ],
  };
  return Schema([
    for (final name in config.syncTables)
      if (tables.containsKey(name)) Table(name, tables[name]!),
  ]);
}
