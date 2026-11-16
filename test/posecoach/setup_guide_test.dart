import 'package:bodify/common/app_colors.dart';
import 'package:bodify/core/app_locale.dart';
import 'package:bodify/core/app_strings.dart';
import 'package:bodify/posecoach/exercise_processor_factory.dart';
import 'package:bodify/posecoach/setup_guide.dart';
import 'package:bodify/posecoach/setup_guide_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Every guide, by name, with the algorithm that scores it and the point
/// that stays put while the figure moves.
final _guides = <(String, String, SetupGuide, Offset Function(GuideFigure))>[
  ('squat', 'squat_v1', squatSetupGuide, (f) => f.last), // ankle
  ('lunge', 'lunge_v1', lungeSetupGuide, (f) => f.last), // front ankle
  ('bulgarian split squat', 'lunge_v1', bulgarianSplitSquatSetupGuide,
      (f) => f.last),
  ('curl', 'curl_v1', curlSetupGuide, (f) => f.first), // shoulder
  ('seated curl', 'curl_v1', seatedCurlSetupGuide, (f) => f.first),
  ('push-up', 'pushup_v1', pushUpSetupGuide, (f) => f.last), // wrist
  ('leg raise', 'leg_raise_v1', legRaiseSetupGuide, (f) => f.vertex), // hip
  ('hanging leg raise', 'leg_raise_v1', hangingLegRaiseSetupGuide,
      (f) => f.first), // shoulder
  ('knee raise', 'knee_raise_v1', kneeRaiseSetupGuide, (f) => f.first),
  ('lying knee tuck', 'knee_raise_v1', lyingKneeTuckSetupGuide,
      (f) => f.vertex),
  ('sit-up', 'situp_v1', sitUpSetupGuide, (f) => f.vertex), // hip
];

/// Every point the figure is drawn from, head included.
List<Offset> _points(GuideFigure figure) => [
      figure.first,
      figure.vertex,
      figure.last,
      ...figure.joints,
      for (final (from, to) in figure.bones) ...[from, to],
      for (final (from, to) in figure.props) ...[from, to],
      figure.head + Offset(figure.headRadius, 0),
      figure.head - Offset(figure.headRadius, 0),
      figure.head + Offset(0, figure.headRadius),
      figure.head - Offset(0, figure.headRadius),
    ];

/// The guide over a plain screen of [size], as the camera screen hosts it.
Future<void> _pumpOverlay(
  WidgetTester tester, {
  required VoidCallback onDismiss,
  SetupGuide guide = squatSetupGuide,
  String hintKey = 'msg_ai_squat_setup',
  Size size = const Size(360, 780),
  double textScale = 1,
  bool reducedMotion = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(MaterialApp(
    theme: buildBodifyTheme(Brightness.dark),
    home: MediaQuery(
      data: MediaQueryData(
        size: size,
        textScaler: TextScaler.linear(textScale),
        disableAnimations: reducedMotion,
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: CameraSetupGuideOverlay(
          guide: guide,
          hintKey: hintKey,
          onDismiss: onDismiss,
        ),
      ),
    ),
  ));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleController.instance.setLanguage(AppLanguage.vietnamese);
    final font = FontLoader('BeVietnamPro');
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      font.addFont(rootBundle.load('assets/font/BeVietnamPro-$weight.ttf'));
    }
    await font.load();
  });

  for (final (name, algorithm, guide, anchor) in _guides) {
    group('the $name figure', () {
      final processor = processorFor(algorithm)!;

      test('shows a rep the algorithm itself would give full marks', () {
        // A guide that stopped at a depth the camera scores 50 would be
        // teaching the wrong rep.
        expect(guide.figureAt(0).angle,
            greaterThanOrEqualTo(processor.restAngle));
        expect(guide.figureAt(1).angle,
            lessThanOrEqualTo(processor.milestone2Angle));
      });

      test('closes the measured joint steadily on the way down', () {
        var previous = guide.figureAt(0).angle;
        for (var step = 1; step <= 20; step++) {
          final angle = guide.figureAt(step / 20).angle;
          expect(angle, lessThan(previous), reason: 'at ${step / 20}');
          previous = angle;
        }
      });

      test('keeps its limbs the same length - it bends, it does not stretch',
          () {
        final top = guide.figureAt(0);
        for (var step = 1; step <= 20; step++) {
          final figure = guide.figureAt(step / 20);
          expect((figure.first - figure.vertex).distance,
              closeTo((top.first - top.vertex).distance, 1e-9));
          expect((figure.vertex - figure.last).distance,
              closeTo((top.vertex - top.last).distance, 1e-9));
          for (var bone = 0; bone < figure.bones.length; bone++) {
            final (from, to) = figure.bones[bone];
            final (topFrom, topTo) = top.bones[bone];
            expect((from - to).distance,
                closeTo((topFrom - topTo).distance, 1e-9),
                reason: 'bone $bone at ${step / 20}');
          }
        }
      });

      test('keeps still what the exercise keeps still', () {
        // Feet on the floor, hands on the bar, hips on the mat.
        final start = anchor(guide.figureAt(0));
        for (var step = 1; step <= 20; step++) {
          final now = anchor(guide.figureAt(step / 20));
          expect((now - start).distance, closeTo(0, 1e-9));
        }
      });

      test('stays inside the frame it is drawn in, at every point of the rep',
          () {
        final inside = guide.viewport.deflate(0.02);
        for (var step = 0; step <= 20; step++) {
          for (final point in _points(guide.figureAt(step / 20))) {
            expect(point.dx, inInclusiveRange(inside.left, inside.right),
                reason: 'x at ${step / 20}');
            expect(point.dy, inInclusiveRange(inside.top, inside.bottom),
                reason: 'y at ${step / 20}');
            // Nothing through the floor, nothing above the bar.
            final floor = guide.floorY;
            if (floor != null) {
              expect(point.dy, lessThanOrEqualTo(floor),
                  reason: 'below the floor at ${step / 20}');
            }
            final bar = guide.barY;
            if (bar != null) {
              expect(point.dy, greaterThanOrEqualTo(bar),
                  reason: 'above the bar at ${step / 20}');
            }
          }
        }
      });

      test('treats anything outside 0..1 as the nearest end', () {
        expect(guide.figureAt(-3).angle, guide.figureAt(0).angle);
        expect(guide.figureAt(7).angle, guide.figureAt(1).angle);
      });
    });
  }

  group('the loop', () {
    test('starts and ends at the top, so it repeats without a jump', () {
      expect(guideProgress(0), 0);
      expect(guideProgress(0.9999), 0);
    });

    test('rests at the bottom, where the angle is worth reading', () {
      expect(guideProgress(0.5), 1);
      expect(guideProgress(0.55), 1);
    });

    test('goes down once and comes up once', () {
      var turns = 0;
      var rising = false;
      var previous = guideProgress(0);
      for (var step = 1; step <= 400; step++) {
        final now = guideProgress(step / 400);
        expect(now, inInclusiveRange(0.0, 1.0));
        if (now != previous) {
          final nowRising = now > previous;
          if (turns == 0 || nowRising != rising) turns++;
          rising = nowRising;
        }
        previous = now;
      }
      // One stretch of going down, one of coming back.
      expect(turns, 2);
    });
  });

  group('the overlay', () {
    testWidgets('says where the camera goes and how to move on',
        (tester) async {
      await _pumpOverlay(tester, onDismiss: () {});
      expect(find.text(tr('msg_ai_guide_title')), findsOneWidget);
      expect(find.text(tr('msg_ai_squat_setup')), findsOneWidget);
      expect(find.text(tr('msg_ai_guide_skip')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('goes away on a tap anywhere, the bare scrim included',
        (tester) async {
      var dismissed = 0;
      await _pumpOverlay(tester, onDismiss: () => dismissed++);

      // A corner: no text and no figure under the finger.
      await tester.tapAt(const Offset(6, 6));
      expect(dismissed, 1);
      await tester.tapAt(const Offset(354, 774));
      expect(dismissed, 2);
      await tester.tap(find.text(tr('msg_ai_guide_title')));
      expect(dismissed, 3);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('keeps the figure moving', (tester) async {
      await _pumpOverlay(tester, onDismiss: () {});
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('holds still on a device that asks for reduced motion',
        (tester) async {
      await _pumpOverlay(tester, onDismiss: () {}, reducedMotion: true);
      // With the loop running this would never settle.
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(find.text(tr('msg_ai_guide_title')), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final (name, size) in [
      ('a small phone', const Size(320, 568)),
      ('a phone on its side', const Size(640, 360)),
    ]) {
      for (final (guideName, algorithm, guide, _) in _guides) {
        testWidgets('fits $name at 200% text ($guideName)', (tester) async {
          await _pumpOverlay(
            tester,
            onDismiss: () {},
            guide: guide,
            hintKey: processorFor(algorithm)!.setupHintKey,
            size: size,
            textScale: 2,
          );
          // Halfway round the loop: the figure at the bottom of the rep.
          await tester.pump(const Duration(milliseconds: 1600));
          expect(tester.takeException(), isNull);
          expect(find.text(tr('msg_ai_guide_skip')), findsOneWidget);
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    }

    testWidgets('draws a standing figure tall and a lying one wide',
        (tester) async {
      // The squat's frame is the one that was approved; it must not move.
      for (final guide in [
        squatSetupGuide,
        lungeSetupGuide,
        bulgarianSplitSquatSetupGuide,
        curlSetupGuide,
        seatedCurlSetupGuide,
      ]) {
        final size = guideFrameSize(guide);
        expect(size.width, closeTo(215, 1e-9));
        expect(size.height, 250);
      }
      final hanging = guideFrameSize(kneeRaiseSetupGuide);
      expect(hanging.height, 250);
      expect(hanging.width, lessThan(hanging.height));
      for (final guide in [
        pushUpSetupGuide,
        legRaiseSetupGuide,
        sitUpSetupGuide,
      ]) {
        final size = guideFrameSize(guide);
        expect(size.width, 290);
        expect(size.height, lessThan(size.width));
      }

      // And the overlay lays the frame out at that size.
      await _pumpOverlay(
        tester,
        onDismiss: () {},
        guide: pushUpSetupGuide,
        hintKey: 'msg_ai_pushup_setup',
      );
      expect(tester.getSize(find.byKey(const ValueKey('setup-guide-frame'))),
          guideFrameSize(pushUpSetupGuide));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  test('every algorithm brings its own guide', () {
    for (final (algorithm, guide) in [
      ('squat_v1', squatSetupGuide),
      ('lunge_v1', lungeSetupGuide),
      ('curl_v1', curlSetupGuide),
      ('pushup_v1', pushUpSetupGuide),
      ('leg_raise_v1', legRaiseSetupGuide),
      ('knee_raise_v1', kneeRaiseSetupGuide),
      ('situp_v1', sitUpSetupGuide),
    ]) {
      expect(processorFor(algorithm)!.setupGuide, same(guide),
          reason: algorithm);
    }
    expect({for (final (_, _, guide, _) in _guides) guide}, hasLength(11));
  });

  test('every camera exercise in the catalog sees its own posture', () {
    // Ids from sql_script/assign_camera_batch1.sql and assign_squat_v1.sql.
    final expected = <(String, int, SetupGuide)>[
      for (final id in [526, 506, 510, 511, 519, 675, 528, 643])
        ('squat_v1', id, squatSetupGuide),
      for (final id in [535, 530, 513, 514, 529, 524, 532, 685, 522, 539])
        ('lunge_v1', id, lungeSetupGuide),
      ('lunge_v1', 517, bulgarianSplitSquatSetupGuide),
      for (final id in [51, 50, 67, 58, 197, 382])
        ('curl_v1', id, curlSetupGuide),
      for (final id in [63, 194, 195, 613, 615])
        ('curl_v1', id, seatedCurlSetupGuide),
      for (final id in [171, 614, 373, 219, 374])
        ('pushup_v1', id, pushUpSetupGuide),
      for (final id in [4, 28, 42, 31])
        ('leg_raise_v1', id, legRaiseSetupGuide),
      ('leg_raise_v1', 7, hangingLegRaiseSetupGuide),
      for (final id in [17, 605]) ('knee_raise_v1', id, kneeRaiseSetupGuide),
      ('knee_raise_v1', 20, lyingKneeTuckSetupGuide),
      for (final id in [12, 16]) ('situp_v1', id, sitUpSetupGuide),
    ];
    for (final (algorithm, id, guide) in expected) {
      expect(processorFor(algorithm)!.setupGuideFor(id), same(guide),
          reason: '$algorithm, exercise $id');
    }
    // The hanging and lying exceptions belong to one algorithm each: the
    // same id on the other one is not special.
    expect(processorFor('knee_raise_v1')!.setupGuideFor(7),
        same(kneeRaiseSetupGuide));
    expect(processorFor('leg_raise_v1')!.setupGuideFor(20),
        same(legRaiseSetupGuide));
  });
}
