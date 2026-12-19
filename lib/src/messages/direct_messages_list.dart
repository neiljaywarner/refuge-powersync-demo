// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:refuge_ui/refuge_ui.dart';

import '../ui/refuge_theme.dart';

/// One `direct_messages` row shown for a demo persona.
@immutable
class DirectMessageRow {
  /// Creates a message row.
  const DirectMessageRow({
    required this.id,
    required this.senderName,
    required this.body,
    required this.createdAt,
    required this.personaId,
  });

  /// Deterministic client id.
  final String id;

  /// Sender label from `sender_name`.
  final String senderName;

  /// Message text.
  final String body;

  /// UTC creation instant from `created_at`.
  final DateTime createdAt;

  /// Demo persona this row belongs to (sender or recipient).
  final String personaId;
}

/// Compact UTC label for a message timestamp.
String formatDirectMessageTimestamp(DateTime createdAt) {
  final utc = createdAt.toUtc();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${utc.year}-${two(utc.month)}-${two(utc.day)} '
      '${two(utc.hour)}:${two(utc.minute)} UTC';
}

/// Rows that belong to [personaId], in the order they were given.
List<DirectMessageRow> directMessagesForPersona(
  List<DirectMessageRow> messages,
  String personaId,
) => [
  for (final message in messages)
    if (message.personaId == personaId) message,
];

/// Lists local direct messages when the module is on.
class DirectMessagesList extends StatelessWidget {
  /// Creates the list.
  const DirectMessagesList({
    super.key,
    required this.messagesEnabled,
    required this.personaId,
    required this.messages,
  });

  /// When false, the widget occupies no space and shows no Messages label.
  final bool messagesEnabled;

  /// Selected demo persona.
  final String personaId;

  /// Candidate `direct_messages` rows.
  final List<DirectMessageRow> messages;

  @override
  Widget build(BuildContext context) {
    if (!messagesEnabled) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final metrics = RefugeMetrics.of(context);
    final visible = directMessagesForPersona(messages, personaId);

    final children = <Widget>[
      Semantics(
        header: true,
        child: Text('Messages', style: theme.textTheme.titleLarge),
      ),
      metrics.gapBox,
      if (visible.isEmpty)
        const EmptyStateCard(
          icon: Icons.mail_outline_rounded,
          title: 'No messages yet',
          message: 'Notes for this person will appear here.',
        )
      else
        for (final message in visible) _DirectMessageTile(message: message),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedHeight) {
          return Column(
            crossAxisAlignment: .stretch,
            mainAxisSize: .min,
            children: children,
          );
        }
        return ListView(children: children);
      },
    );
  }
}

class _DirectMessageTile extends StatelessWidget {
  const _DirectMessageTile({required this.message});

  final DirectMessageRow message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final metrics = RefugeMetrics.of(context);
    final timestamp = formatDirectMessageTimestamp(message.createdAt);
    final label =
        'Message from ${message.senderName} at $timestamp: ${message.body}';
    return Semantics(
      key: Key('direct_message_${message.id}'),
      container: true,
      excludeSemantics: true,
      label: label,
      child: Card(
        child: Padding(
          padding: metrics.pagePadding,
          child: Column(
            crossAxisAlignment: .stretch,
            children: [
              Text(message.senderName, style: theme.textTheme.titleSmall),
              metrics.gapBox,
              Text(message.body, style: theme.textTheme.bodyLarge),
              metrics.gapBox,
              Text(timestamp, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}
