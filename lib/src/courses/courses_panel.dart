// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../features/feature_config.dart';
import 'course_video_playback.dart';
import 'course_video_player.dart';

/// Demo catalog lesson shown in the courses panel.
final courseLessonProvider = Provider<CourseLesson>((ref) => demoCourseLesson);

/// Short courses panel. Visible only when [FeatureConfig.courses] is on.
class CoursesPanel extends ConsumerWidget {
  /// Creates the courses panel.
  const CoursesPanel({super.key});

  /// Panel title. Distinct from the rail label `Courses`.
  static const title = 'Course lessons';

  /// One lesson line for the demo catalog.
  static const lessonLine = 'Lesson 1: Welcome';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(featureConfigProvider).courses) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final lesson = ref.watch(courseLessonProvider);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Text(title, style: theme.textTheme.titleMedium),
        Text(lesson.title, style: theme.textTheme.bodyMedium, softWrap: true),
        const SizedBox(height: 8),
        CourseVideoPlayer(playback: lesson.video, lessonTitle: lesson.title),
      ],
    );
  }
}
