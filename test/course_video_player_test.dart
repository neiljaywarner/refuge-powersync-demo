// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/courses/course_video_playback.dart';
import 'package:refuge_powersync_demo/src/courses/course_video_player.dart';

void main() {
  const sampleId = 'DS00Spx1CV902MCtPj5WknGlR102V5HFkDe';

  Widget app(CourseVideoPlayback playback) => MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: CourseVideoPlayer(
          playback: playback,
          lessonTitle: 'Lesson 1: Welcome',
        ),
      ),
    ),
  );

  testWidgets('unconfigured playback renders the offline fallback stub', (
    tester,
  ) async {
    await tester.pumpWidget(app(CourseVideoPlayback.unconfigured));

    expect(
      find.bySemanticsIdentifier(CourseVideoPlayer.cardSemanticsId),
      findsOneWidget,
    );
    expect(
      find.bySemanticsIdentifier(CourseVideoPlayer.fallbackSemanticsId),
      findsOneWidget,
    );
    expect(find.text(CourseVideoPlayer.fallbackMessage), findsOneWidget);
    expect(find.text('Play'), findsNothing);
    expect(
      find.bySemanticsIdentifier(CourseVideoPlayer.playSemanticsId),
      findsNothing,
    );
    final fallbackSemantics = tester.widget<Semantics>(
      find.bySemanticsIdentifier(CourseVideoPlayer.fallbackSemanticsId),
    );
    expect(fallbackSemantics.properties.label, isNull);
    expect(fallbackSemantics.properties.liveRegion, isTrue);
  });

  testWidgets('invalid playback id falls back without crashing', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(const CourseVideoPlayback(muxPlaybackId: '../secret')),
    );

    expect(find.text(CourseVideoPlayer.fallbackMessage), findsOneWidget);
    expect(find.text('Play'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('configured playback shows preview, duration, and play', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        const CourseVideoPlayback(muxPlaybackId: sampleId, durationSeconds: 95),
      ),
    );

    expect(find.text('Lesson video'), findsOneWidget);
    expect(find.text('Duration 1:35'), findsOneWidget);
    expect(find.text('Play'), findsOneWidget);
    expect(
      find.bySemanticsIdentifier(CourseVideoPlayer.playSemanticsId),
      findsOneWidget,
    );
    expect(find.text(CourseVideoPlayer.fallbackMessage), findsNothing);
  });

  testWidgets('play reveals the in-card playback surface', (tester) async {
    await tester.pumpWidget(
      app(const CourseVideoPlayback(muxPlaybackId: sampleId)),
    );

    await tester.tap(find.text('Play'));
    await tester.pump();

    expect(find.text(CourseVideoPlayer.playingMessage), findsOneWidget);
    expect(
      find.bySemanticsIdentifier(CourseVideoPlayer.playerSemanticsId),
      findsOneWidget,
    );
    expect(find.text('Play'), findsNothing);
    final playerSemantics = tester.widget<Semantics>(
      find.bySemanticsIdentifier(CourseVideoPlayer.playerSemanticsId),
    );
    expect(playerSemantics.properties.label, isNull);
    expect(playerSemantics.properties.liveRegion, isTrue);
  });

  testWidgets('null thumbnail uses neutral preview label, not offline', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        const CourseVideoPlayback(
          videoUrl: 'https://cdn.example/lesson.mp4',
        ),
      ),
    );

    expect(
      find.bySemanticsLabel(CourseVideoPlayer.previewPlaceholderMessage),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(CourseVideoPlayer.offlinePreviewMessage),
      findsNothing,
    );
  });

  testWidgets('large text on a narrow surface does not overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      app(
        const CourseVideoPlayback(muxPlaybackId: sampleId, durationSeconds: 95),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Lesson video'), findsOneWidget);
    expect(find.text('Play'), findsOneWidget);
  });
}
