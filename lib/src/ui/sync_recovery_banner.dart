// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Calm inline banner for offline reconnect and upload-failure recovery (`#243`).
class SyncRecoveryBanner extends StatelessWidget {
  /// Creates a [SyncRecoveryBanner].
  const SyncRecoveryBanner({
    super.key,
    required this.isOffline,
    this.uploadError,
    this.onReconnect,
    this.onRetryUpload,
  });

  /// Whether the device is currently offline.
  final bool isOffline;

  /// Optional plain-language description of the most recent failed upload.
  final String? uploadError;

  /// Invoked when the member taps Reconnect while offline.
  final VoidCallback? onReconnect;

  /// Invoked when the member taps Retry after an upload failure.
  final VoidCallback? onRetryUpload;

  @override
  Widget build(BuildContext context) {
    final trimmedError = uploadError?.trim() ?? '';
    final hasError = trimmedError.isNotEmpty;
    if (!isOffline && !hasError) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final title = isOffline ? 'You are offline' : 'Sync paused';
    final message = isOffline
        ? 'Your notes stay saved on this device and will sync once you reconnect.'
        : trimmedError;
    final icon = isOffline ? Icons.cloud_off_outlined : Icons.sync_problem_outlined;
    final bgColor = isOffline ? colors.surfaceContainerHighest : colors.errorContainer;
    final fgColor = isOffline ? colors.onSurface : colors.onErrorContainer;

    return Semantics(
      identifier: 'sync_recovery_banner',
      container: true,
      liveRegion: true,
      label: '$title. $message',
      child: Card(
        key: const Key('sync_recovery_banner'),
        elevation: 0,
        color: bgColor,
        shape: RoundedRectangleBorder(
          borderRadius: .circular(12),
          side: BorderSide(color: isOffline ? colors.outlineVariant : colors.error),
        ),
        child: Padding(
          padding: const .all(14),
          child: Row(
            crossAxisAlignment: .start,
            children: [
              ExcludeSemantics(child: Icon(icon, color: fgColor)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: fgColor,
                        fontWeight: .w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(message, style: theme.textTheme.bodyMedium?.copyWith(color: fgColor)),
                    if (isOffline && onReconnect != null) ...[
                      const SizedBox(height: 10),
                      OutlinedButton(
                        key: const Key('sync_recovery_reconnect_button'),
                        onPressed: onReconnect,
                        child: const Text('Reconnect'),
                      ),
                    ] else if (!isOffline && hasError && onRetryUpload != null) ...[
                      const SizedBox(height: 10),
                      FilledButton.tonal(
                        key: const Key('sync_recovery_retry_button'),
                        onPressed: onRetryUpload,
                        child: const Text('Retry'),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
