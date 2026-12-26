// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import 'course_video_playback.dart';

/// Accessible preview and stub playback card for a course lesson.
class CourseVideoPlayer extends HookWidget {
  /// Creates the player card.
  const CourseVideoPlayer({
    super.key,
    required this.playback,
    required this.lessonTitle,
  });

  /// Resolved playback sources. Unconfigured values render the offline stub.
  final CourseVideoPlayback playback;

  /// Lesson title announced with the card.
  final String lessonTitle;

  /// Card semantics identifier for Maestro and widget tests.
  static const cardSemanticsId = 'course_video_card';

  /// Play button semantics identifier.
  static const playSemanticsId = 'course_video_play_button';

  /// Fallback stub semantics identifier.
  static const fallbackSemanticsId = 'course_video_fallback';

  /// In-card playback surface semantics identifier.
  static const playerSemanticsId = 'course_video_player';

  /// Unconfigured and offline fallback copy.
  static const fallbackMessage =
      'Video is unavailable until a playback source is configured.';

  /// Copy shown after Play when a source is configured.
  static const playingMessage = 'Playing lesson video';

  /// Neutral copy shown when no thumbnail exists or while it is loading.
  static const previewPlaceholderMessage = 'Lesson video preview';

  /// Copy shown when the thumbnail cannot load.
  static const offlinePreviewMessage = 'Preview unavailable offline';

  @override
  Widget build(BuildContext context) {
    final playing = useState(false);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final configured = playback.isConfigured;
    final duration = playback.durationLabel;

    return Semantics(
      identifier: cardSemanticsId,
      container: true,
      explicitChildNodes: true,
      label: configured
          ? 'Lesson video for $lessonTitle'
          : 'Lesson video unavailable for $lessonTitle',
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: .stretch,
            children: [
              Text(
                'Lesson video',
                style: theme.textTheme.titleSmall,
                softWrap: true,
              ),
              const SizedBox(height: 8),
              _CourseVideoFrame(
                playback: playback,
                playing: playing.value && configured,
              ),
              if (duration != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Duration $duration',
                  style: theme.textTheme.bodySmall,
                  softWrap: true,
                ),
              ],
              const SizedBox(height: 8),
              if (!configured)
                Semantics(
                  identifier: fallbackSemanticsId,
                  liveRegion: true,
                  child: Text(
                    fallbackMessage,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    softWrap: true,
                  ),
                )
              else if (playing.value)
                Semantics(
                  identifier: playerSemanticsId,
                  liveRegion: true,
                  child: Text(
                    playingMessage,
                    style: theme.textTheme.bodyMedium,
                    softWrap: true,
                  ),
                )
              else
                Align(
                  alignment: Alignment.centerLeft,
                  child: Semantics(
                    identifier: playSemanticsId,
                    button: true,
                    label: 'Play lesson video',
                    hint: 'Starts the lesson video preview',
                    child: FilledButton.icon(
                      onPressed: () => playing.value = true,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Play'),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CourseVideoFrame extends StatelessWidget {
  const _CourseVideoFrame({required this.playback, required this.playing});

  final CourseVideoPlayback playback;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final thumbnail = playback.thumbnailUri;
    final neutralStub = _CourseVideoStubArt(
      playing: playing,
      configured: playback.isConfigured,
    );
    final offlineStub = _CourseVideoStubArt(
      playing: playing,
      configured: playback.isConfigured,
      offlineFailure: true,
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: thumbnail == null
            ? neutralStub
            : Image.network(
                thumbnail.toString(),
                fit: .cover,
                errorBuilder: (context, error, stackTrace) => offlineStub,
                loadingBuilder: (context, child, progress) {
                  if (progress == null) return child;
                  return ColoredBox(
                    color: scheme.surfaceContainerHighest,
                    child: neutralStub,
                  );
                },
              ),
      ),
    );
  }
}

class _CourseVideoStubArt extends StatelessWidget {
  const _CourseVideoStubArt({
    required this.playing,
    required this.configured,
    this.offlineFailure = false,
  });

  final bool playing;
  final bool configured;
  final bool offlineFailure;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final icon = playing
        ? Icons.ondemand_video
        : configured
        ? Icons.play_circle_outline
        : Icons.videocam_off_outlined;
    final label = configured
        ? (playing
              ? CourseVideoPlayer.playingMessage
              : offlineFailure
              ? CourseVideoPlayer.offlinePreviewMessage
              : CourseVideoPlayer.previewPlaceholderMessage)
        : CourseVideoPlayer.fallbackMessage;

    return Semantics(
      container: true,
      label: label,
      child: ColoredBox(
        color: scheme.primaryContainer,
        child: Center(
          child: Icon(icon, size: 40, color: scheme.onPrimaryContainer),
        ),
      ),
    );
  }
}
