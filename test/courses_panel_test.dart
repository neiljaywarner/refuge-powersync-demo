// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/courses/course_video_playback.dart';
import 'package:refuge_powersync_demo/src/courses/course_video_player.dart';
import 'package:refuge_powersync_demo/src/courses/courses_panel.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';

void main() {
  Widget panel(
    FeatureConfig config, {
    CourseLesson lesson = demoCourseLesson,
  }) => ProviderScope(
    overrides: [
      featureConfigProvider.overrideWithValue(config),
      courseLessonProvider.overrideWithValue(lesson),
    ],
    child: const MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: CoursesPanel())),
    ),
  );

  testWidgets('courses flag on shows the title and one lesson line', (
    tester,
  ) async {
    await tester.pumpWidget(panel(FeatureConfig.coursesOnly));
    expect(find.text(CoursesPanel.title), findsOneWidget);
    expect(find.text(CoursesPanel.lessonLine), findsOneWidget);
  });

  testWidgets('courses flag off hides the courses panel', (tester) async {
    await tester.pumpWidget(panel(FeatureConfig.communityOnly));
    expect(find.text(CoursesPanel.title), findsNothing);
    expect(find.text(CoursesPanel.lessonLine), findsNothing);
    expect(find.byType(CourseVideoPlayer), findsNothing);
  });

  testWidgets('courses-only demo reveals the lesson line', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          featureConfigProvider.overrideWithValue(FeatureConfig.coursesOnly),
        ],
        child: const RefugePowerSyncDemoApp(),
      ),
    );
    expect(find.text(CoursesPanel.lessonLine), findsOneWidget);
    expect(find.byType(CourseVideoPlayer), findsOneWidget);
  });

  testWidgets('community-only demo hides the lesson line', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
        ],
        child: const RefugePowerSyncDemoApp(),
      ),
    );
    expect(find.text(CoursesPanel.lessonLine), findsNothing);
    expect(find.byType(CourseVideoPlayer), findsNothing);
  });

  testWidgets('configured lesson shows the video card and play control', (
    tester,
  ) async {
    await tester.pumpWidget(panel(FeatureConfig.coursesOnly));

    expect(
      find.bySemanticsIdentifier(CourseVideoPlayer.cardSemanticsId),
      findsOneWidget,
    );
    expect(find.text('Play'), findsOneWidget);
    await tester.tap(find.text('Play'));
    await tester.pump();
    expect(find.text(CourseVideoPlayer.playingMessage), findsOneWidget);
  });

  testWidgets('unconfigured lesson shows the video fallback stub', (
    tester,
  ) async {
    await tester.pumpWidget(
      panel(
        FeatureConfig.coursesOnly,
        lesson: const CourseLesson(
          id: 'lesson-welcome',
          title: CoursesPanel.lessonLine,
        ),
      ),
    );

    expect(find.text(CoursesPanel.lessonLine), findsOneWidget);
    expect(find.text(CourseVideoPlayer.fallbackMessage), findsOneWidget);
    expect(find.text('Play'), findsNothing);
  });
}
