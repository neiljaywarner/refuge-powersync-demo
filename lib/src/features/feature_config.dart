import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_testing/refuge_testing.dart';

/// Which demo modules are switched on.
///
/// A module that is off is absent from navigation and from the sync table
/// list. Community off also hides messages and comments.
class FeatureConfig {
  /// Creates a module configuration.
  const FeatureConfig({
    required this.courses,
    required this.community,
    required this.directMessages,
    required this.comments,
  });

  /// Courses without the community tables.
  static const coursesOnly = FeatureConfig(
    courses: true,
    community: false,
    directMessages: false,
    comments: false,
  );

  /// Community, including messages and comments, without courses.
  static const communityOnly = FeatureConfig(
    courses: false,
    community: true,
    directMessages: true,
    comments: true,
  );

  /// Community feed and comments, with direct messages off.
  static const communityWithoutDirectMessages = FeatureConfig(
    courses: false,
    community: true,
    directMessages: false,
    comments: true,
  );

  /// Course module.
  final bool courses;

  /// Shared spaces, reflections, and the modules that hang off them.
  final bool community;

  /// Direct messages. Ignored when [community] is off.
  final bool directMessages;

  /// Nested comments. Ignored when [community] is off.
  final bool comments;

  /// Loads flags from a JSON object. Missing keys use the community-only defaults.
  factory FeatureConfig.fromJson(Map<String, Object?> json) {
    bool flag(String key, {required bool fallback}) {
      final value = json[key];
      return value is bool ? value : fallback;
    }

    return FeatureConfig(
      courses: flag('courses', fallback: false),
      community: flag('community', fallback: true),
      directMessages: flag('directMessages', fallback: true),
      comments: flag('comments', fallback: true),
    );
  }

  /// Messages are visible only inside an enabled community.
  bool get messagesEnabled => community && directMessages;

  /// Comments are visible only inside an enabled community.
  bool get showsComments => community && comments;

  /// Labels for the module rail, in display order.
  List<String> get navLabels => [
    if (courses) 'Courses',
    if (community) 'Community',
    if (messagesEnabled) 'Messages',
  ];

  /// PowerSync source tables this client configuration includes in its local
  /// schema (`schemaFor`) and upload allowlist (`planGatewayWrite` in M3).
  ///
  /// For strict courses-only deployments (`coursesOnly`), [syncTables] is empty
  /// on the client so no community tables are subscribed locally, and the host
  /// must also pair this flag with a server `sync-config.yaml` omitting
  /// community buckets (the checked-in `infra/powersync/sync-config.yaml` is the
  /// full community demo stream).
  List<String> get syncTables => [
    if (community) ...[
      'sanctuary_spaces',
      'sanctuary_reflections',
      if (showsComments) 'sanctuary_comments',
      if (messagesEnabled) 'direct_messages',
    ],
  ];
}

/// Active module configuration. Override it in tests and in app startup.
final featureConfigProvider = Provider<FeatureConfig>(
  (ref) => FeatureConfig.communityOnly,
);

/// Active tenant template pack. Override in tests and for white-label flows.
final tenantPackProvider = Provider<TenantPack>((ref) => TenantPack.belong);

/// When true, the demo skips an unsigned sign-in wall (Maestro precondition).
final demoSignedInProvider = Provider<bool>((ref) => true);
