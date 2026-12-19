import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/courses/course_video_playback.dart';

void main() {
  const sampleId = 'DS00Spx1CV902MCtPj5WknGlR102V5HFkDe';

  group('sanitizeMuxPlaybackId', () {
    test('accepts a trimmed alphanumeric playback id', () {
      expect(sanitizeMuxPlaybackId('  $sampleId  '), sampleId);
    });

    test('rejects empty, short, and unsafe playback ids', () {
      expect(sanitizeMuxPlaybackId(null), isNull);
      expect(sanitizeMuxPlaybackId(''), isNull);
      expect(sanitizeMuxPlaybackId('   '), isNull);
      expect(sanitizeMuxPlaybackId('short'), isNull);
      expect(sanitizeMuxPlaybackId('../etc/passwd'), isNull);
      expect(sanitizeMuxPlaybackId('abc/defghi'), isNull);
      expect(sanitizeMuxPlaybackId('id with spaces'), isNull);
      expect(sanitizeMuxPlaybackId('id.m3u8xxxx'), isNull);
      expect(sanitizeMuxPlaybackId('https://evil.example/x'), isNull);
      expect(sanitizeMuxPlaybackId('id?token=secret'), isNull);
    });
  });

  group('Mux URL helpers', () {
    test('builds the HLS playback URL for a valid playback id', () {
      expect(muxPlaybackUrl(sampleId), 'https://stream.mux.com/$sampleId.m3u8');
    });

    test('builds the thumbnail URL for a valid playback id', () {
      expect(
        muxThumbnailUrl(sampleId),
        'https://image.mux.com/$sampleId/thumbnail.jpg',
      );
    });

    test('returns null URLs when the playback id is invalid', () {
      expect(muxPlaybackUrl('bad/id'), isNull);
      expect(muxThumbnailUrl('bad/id'), isNull);
      expect(muxPlaybackUrl(null), isNull);
      expect(muxThumbnailUrl(''), isNull);
    });
  });

  group('sanitizeCourseVideoUrl', () {
    test('accepts HTTPS URLs without credentials', () {
      expect(
        sanitizeCourseVideoUrl(' https://cdn.example/lesson.mp4 '),
        Uri.parse('https://cdn.example/lesson.mp4'),
      );
    });

    test('rejects non-HTTPS, hostless, and credentialed URLs', () {
      expect(sanitizeCourseVideoUrl(null), isNull);
      expect(sanitizeCourseVideoUrl(''), isNull);
      expect(sanitizeCourseVideoUrl('http://cdn.example/lesson.mp4'), isNull);
      expect(sanitizeCourseVideoUrl('javascript:alert(1)'), isNull);
      expect(sanitizeCourseVideoUrl('file:///tmp/lesson.mp4'), isNull);
      expect(sanitizeCourseVideoUrl('https://'), isNull);
      expect(
        sanitizeCourseVideoUrl('https://user:pass@cdn.example/lesson.mp4'),
        isNull,
      );
    });
  });

  group('formatCourseVideoDuration', () {
    test('formats minutes and hours', () {
      expect(formatCourseVideoDuration(95), '1:35');
      expect(formatCourseVideoDuration(3661), '1:01:01');
      expect(formatCourseVideoDuration(0), '0:00');
    });

    test('rejects missing and negative durations', () {
      expect(formatCourseVideoDuration(null), isNull);
      expect(formatCourseVideoDuration(-1), isNull);
    });
  });

  group('CourseVideoPlayback', () {
    test('prefers a valid Mux playback id over videoUrl', () {
      const playback = CourseVideoPlayback(
        muxPlaybackId: sampleId,
        videoUrl: 'https://cdn.example/lesson.mp4',
        durationSeconds: 95,
      );
      expect(playback.isConfigured, isTrue);
      expect(
        playback.playbackUri,
        Uri.parse('https://stream.mux.com/$sampleId.m3u8'),
      );
      expect(
        playback.thumbnailUri,
        Uri.parse('https://image.mux.com/$sampleId/thumbnail.jpg'),
      );
      expect(playback.durationLabel, '1:35');
    });

    test('falls back to a sanitized HTTPS videoUrl', () {
      const playback = CourseVideoPlayback(
        muxPlaybackId: 'bad/id',
        videoUrl: 'https://cdn.example/lesson.mp4',
      );
      expect(playback.sanitizedPlaybackId, isNull);
      expect(playback.thumbnailUri, isNull);
      expect(playback.playbackUri, Uri.parse('https://cdn.example/lesson.mp4'));
    });

    test('unconfigured stub has no playback or thumbnail URI', () {
      expect(CourseVideoPlayback.unconfigured.isConfigured, isFalse);
      expect(CourseVideoPlayback.unconfigured.playbackUri, isNull);
      expect(CourseVideoPlayback.unconfigured.thumbnailUri, isNull);
    });

    test('fromLesson copies optional video metadata', () {
      final playback = CourseVideoPlayback.fromLesson(demoCourseLesson);
      expect(playback.muxPlaybackId, demoCourseLesson.muxPlaybackId);
      expect(playback.durationSeconds, 95);
      expect(playback.isConfigured, isTrue);
    });
  });
}
