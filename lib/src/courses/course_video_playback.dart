/// Capability-named course video playback helpers.
///
/// Mux HLS and thumbnail URLs are derived from a public playback id. Invalid
/// ids and non-HTTPS URLs resolve to an unconfigured stub so tests and offline
/// demos never need live secrets.
library;

/// Mux playback ids are URL path segments: letters and digits only.
final _muxPlaybackIdPattern = RegExp(r'^[A-Za-z0-9]{8,128}$');

/// Returns a trimmed Mux playback id, or `null` when [raw] is missing or unsafe.
String? sanitizeMuxPlaybackId(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  if (!_muxPlaybackIdPattern.hasMatch(trimmed)) return null;
  return trimmed;
}

/// HLS playback URL for a sanitized Mux [playbackId].
String? muxPlaybackUrl(String? playbackId) {
  final id = sanitizeMuxPlaybackId(playbackId);
  if (id == null) return null;
  return 'https://stream.mux.com/$id.m3u8';
}

/// Still thumbnail URL for a sanitized Mux [playbackId].
String? muxThumbnailUrl(String? playbackId) {
  final id = sanitizeMuxPlaybackId(playbackId);
  if (id == null) return null;
  return 'https://image.mux.com/$id/thumbnail.jpg';
}

/// Returns an HTTPS [Uri] for [raw], or `null` when the value is unsafe.
Uri? sanitizeCourseVideoUrl(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return null;
  if (uri.scheme != 'https') return null;
  if (uri.host.isEmpty) return null;
  if (uri.userInfo.isNotEmpty) return null;
  return uri;
}

/// Formats [durationSeconds] as `m:ss` or `h:mm:ss`. Invalid values yield `null`.
String? formatCourseVideoDuration(int? durationSeconds) {
  if (durationSeconds == null || durationSeconds < 0) return null;
  final hours = durationSeconds ~/ 3600;
  final minutes = (durationSeconds % 3600) ~/ 60;
  final seconds = durationSeconds % 60;
  final paddedSeconds = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    final paddedMinutes = minutes.toString().padLeft(2, '0');
    return '$hours:$paddedMinutes:$paddedSeconds';
  }
  return '$minutes:$paddedSeconds';
}

/// One catalog lesson with optional video metadata.
class CourseLesson {
  /// Creates a lesson row.
  const CourseLesson({
    required this.id,
    required this.title,
    this.muxPlaybackId,
    this.videoUrl,
    this.durationSeconds,
  });

  /// Stable lesson id.
  final String id;

  /// Display title. Matches the courses panel lesson line in the demo catalog.
  final String title;

  /// Public Mux playback id. Never a signing key or secret.
  final String? muxPlaybackId;

  /// Optional HTTPS fallback URL when no Mux playback id is present.
  final String? videoUrl;

  /// Optional runtime in seconds.
  final int? durationSeconds;

  /// Playback view derived from this lesson's optional video metadata.
  CourseVideoPlayback get video => CourseVideoPlayback.fromLesson(this);
}

/// Demo catalog lesson. The public Mux sample id needs no signing key.
const demoCourseLesson = CourseLesson(
  id: 'lesson-welcome',
  title: 'Lesson 1: Welcome',
  muxPlaybackId: 'DS00Spx1CV902MCtPj5WknGlR102V5HFkDe',
  durationSeconds: 95,
);

/// Resolved playback sources for a course lesson.
class CourseVideoPlayback {
  /// Creates a playback snapshot from optional lesson metadata.
  const CourseVideoPlayback({
    this.muxPlaybackId,
    this.videoUrl,
    this.durationSeconds,
  });

  /// Builds playback from [lesson] metadata.
  factory CourseVideoPlayback.fromLesson(CourseLesson lesson) =>
      CourseVideoPlayback(
        muxPlaybackId: lesson.muxPlaybackId,
        videoUrl: lesson.videoUrl,
        durationSeconds: lesson.durationSeconds,
      );

  /// Unkeyed stub used when no playback source is configured.
  static const unconfigured = CourseVideoPlayback();

  /// Public Mux playback id, if the lesson provided one.
  final String? muxPlaybackId;

  /// Optional HTTPS media URL used when Mux is not configured.
  final String? videoUrl;

  /// Optional runtime in seconds.
  final int? durationSeconds;

  /// Sanitized Mux playback id, or `null` when missing or invalid.
  String? get sanitizedPlaybackId => sanitizeMuxPlaybackId(muxPlaybackId);

  /// HLS or HTTPS playback [Uri], preferring a valid Mux playback id.
  Uri? get playbackUri {
    final muxUrl = muxPlaybackUrl(muxPlaybackId);
    if (muxUrl != null) return Uri.parse(muxUrl);
    return sanitizeCourseVideoUrl(videoUrl);
  }

  /// Mux thumbnail [Uri] when a valid playback id is present.
  Uri? get thumbnailUri {
    final url = muxThumbnailUrl(muxPlaybackId);
    if (url == null) return null;
    return Uri.parse(url);
  }

  /// True when a playable HTTPS source resolved.
  bool get isConfigured => playbackUri != null;

  /// Human duration label, or `null` when runtime is missing or invalid.
  String? get durationLabel => formatCourseVideoDuration(durationSeconds);
}
