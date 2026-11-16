import 'dart:math' as math;

import 'package:bodify/posecoach/exercise_processor.dart';
import 'package:bodify/posecoach/exercise_processor_factory.dart';
import 'package:bodify/posecoach/feedback_cue.dart';
import 'package:bodify/posecoach/pushup_processor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

/// One frame of a push-up seen side-on, built from the two things the
/// processor judges: the elbow angle, and how far the hip sits off the
/// straight line from shoulder to ankle.
///
/// [hipDrop] is in pixels, positive towards the floor: a sag is positive, a
/// pike negative. [headRight] lays the same body down the other way round -
/// which way a user ends up facing depends on where they put the phone, and
/// nothing about their form changes with it.
Pose _frame(double elbowAngle, {double hipDrop = 0, bool headRight = false}) {
  final dir = headRight ? -1.0 : 1.0;
  // Shoulders a hand's height above the ankles, as they are with the arms
  // straight: the body line slopes, it is not level.
  final shoulder = (x: 400.0 - dir * 200, y: 300.0);
  final ankle = (x: 400.0 + dir * 200, y: 400.0);
  final hip = (x: 400.0, y: 350.0 + hipDrop);

  final elbow = (x: shoulder.x, y: shoulder.y + 100);
  final k = elbowAngle * math.pi / 180;
  final wrist = (x: elbow.x + 100 * math.sin(k), y: elbow.y - 100 * math.cos(k));

  PoseLandmark at(PoseLandmarkType type, ({double x, double y}) p) =>
      PoseLandmark(type: type, x: p.x, y: p.y, z: 0, likelihood: 0.99);

  return Pose(landmarks: {
    PoseLandmarkType.leftShoulder: at(PoseLandmarkType.leftShoulder, shoulder),
    PoseLandmarkType.leftElbow: at(PoseLandmarkType.leftElbow, elbow),
    PoseLandmarkType.leftWrist: at(PoseLandmarkType.leftWrist, wrist),
    PoseLandmarkType.leftHip: at(PoseLandmarkType.leftHip, hip),
    PoseLandmarkType.leftAnkle: at(PoseLandmarkType.leftAnkle, ankle),
  });
}

List<ProcessorResult> _play(PushUpProcessor processor, List<Pose> frames) {
  final t0 = DateTime(2026, 1, 1);
  const step = Duration(microseconds: 1000000 ~/ 15);
  return [
    for (var i = 0; i < frames.length; i++)
      processor.process(frames[i], at: t0.add(step * i)),
  ];
}

Iterable<FeedbackCue> _cues(List<ProcessorResult> results) =>
    results.map((r) => r.cue).whereType<FeedbackCue>();

/// Top, down to [bottom] and held, back up - about a second at 15 fps.
List<Pose> _pushUp(double bottom, {bool headRight = false}) => [
      for (final a in <double>[170, 170, 170, 150, 130, 110])
        _frame(a, headRight: headRight),
      for (var i = 0; i < 4; i++) _frame(bottom, headRight: headRight),
      for (final a in <double>[110, 130, 150, 170, 170, 170, 170])
        _frame(a, headRight: headRight),
    ];

void main() {
  test('the synthetic frame measures the elbow angle it was built with', () {
    final processor = PushUpProcessor();
    for (final angle in <double>[170, 120, 90, 70]) {
      expect(processor.primaryAngle(_frame(angle)), closeTo(angle, 0.01));
    }
  });

  test('a push-up to full depth scores 100', () {
    final processor = PushUpProcessor();
    _play(processor, _pushUp(85));
    expect(processor.repScores, [100]);
  });

  // The body-line check was once right for a user lying one way and exactly
  // backwards for one lying the other: the sign of the hip's offset followed
  // the direction of the shoulder-ankle line, so a sag read as a pike and the
  // user was told to drop hips that were already too low.
  for (final headRight in [false, true]) {
    final lying = headRight ? 'head to the right' : 'head to the left';

    group('lying with the $lying', () {
      test('sagging hips are told to come up', () {
        final processor = PushUpProcessor();
        final results = _play(processor, [
          for (var i = 0; i < 8; i++)
            _frame(170, hipDrop: 70, headRight: headRight),
        ]);
        expect(_cues(results), contains(FeedbackCue.raiseHips));
        expect(_cues(results), isNot(contains(FeedbackCue.lowerHips)));
      });

      test('piked hips are told to come down', () {
        final processor = PushUpProcessor();
        final results = _play(processor, [
          for (var i = 0; i < 8; i++)
            _frame(170, hipDrop: -70, headRight: headRight),
        ]);
        expect(_cues(results), contains(FeedbackCue.lowerHips));
        expect(_cues(results), isNot(contains(FeedbackCue.raiseHips)));
      });

      test('a straight body says nothing and the rep still counts', () {
        final processor = PushUpProcessor();
        final results = _play(processor, _pushUp(85, headRight: headRight));
        expect(_cues(results), isEmpty);
        expect(processor.repCount, 1);
      });
    });
  }

  test('ordinary wobble around the line says nothing', () {
    final processor = PushUpProcessor();
    final results = _play(processor, [
      for (var i = 0; i < 8; i++) _frame(170, hipDrop: i.isEven ? 25 : -25),
    ]);
    expect(_cues(results), isEmpty);
  });

  test('the catalog name pushup_v1 builds this processor', () {
    expect(processorFor('pushup_v1'), isA<PushUpProcessor>());
  });
}
