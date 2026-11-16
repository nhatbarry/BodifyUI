import 'dart:math' as math;

import 'package:bodify/posecoach/exercise_processor.dart';
import 'package:bodify/posecoach/exercise_processor_factory.dart';
import 'package:bodify/posecoach/feedback_cue.dart';
import 'package:bodify/posecoach/situp_processor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

/// How steeply the thighs slope with the knees up and the feet flat.
const double _thighSlope = 50;
const double _shin = 200;

/// One frame of a sit-up seen side-on, built from the hip angle and how far
/// the feet have come off the floor (in shin lengths).
///
/// The legs stay where they are - knees up, feet flat - and the torso swings
/// from flat on the floor (130) to upright (40). Only the left side is
/// visible; [headRight] lays the same person down the other way round.
Pose _frame(double hipAngle, {double feetLift = 0, bool headRight = false}) {
  final f = headRight ? -1.0 : 1.0;
  double rad(double degrees) => degrees * math.pi / 180;

  const hip = (x: 450.0, y: 700.0);
  final knee = (
    x: hip.x + f * _shin * math.cos(rad(_thighSlope)),
    y: hip.y - _shin * math.sin(rad(_thighSlope)),
  );
  final ankle = (
    x: knee.x + f * _shin * math.cos(rad(_thighSlope)),
    y: hip.y - feetLift * _shin,
  );
  // The torso makes the hip angle with the thigh, on the head's side.
  final torso = rad(_thighSlope + hipAngle);
  final shoulder =
      (x: hip.x + f * 250 * math.cos(torso), y: hip.y - 250 * math.sin(torso));

  PoseLandmark at(PoseLandmarkType type, ({double x, double y}) p) =>
      PoseLandmark(type: type, x: p.x, y: p.y, z: 0, likelihood: 0.99);

  return Pose(landmarks: {
    PoseLandmarkType.leftShoulder: at(PoseLandmarkType.leftShoulder, shoulder),
    PoseLandmarkType.leftHip: at(PoseLandmarkType.leftHip, hip),
    PoseLandmarkType.leftKnee: at(PoseLandmarkType.leftKnee, knee),
    PoseLandmarkType.leftAnkle: at(PoseLandmarkType.leftAnkle, ankle),
  });
}

List<ProcessorResult> _play(SitUpProcessor processor, List<Pose> frames) {
  final t0 = DateTime(2026, 1, 1);
  const step = Duration(microseconds: 1000000 ~/ 15);
  return [
    for (var i = 0; i < frames.length; i++)
      processor.process(frames[i], at: t0.add(step * i)),
  ];
}

/// Lying back, up to [top] and held, back down - 1.5 to 2 s at 15 fps, which
/// is what a sit-up takes. [feetLift] is where the feet have got to by the
/// top.
List<Pose> _sitUp(double top, {double feetLift = 0, bool headRight = false}) {
  final up = <double>[115, 100, 85, 70].where((a) => a > top).toList();
  Pose at(double a) => _frame(
        a,
        feetLift: feetLift * ((128 - a) / (128 - top)).clamp(0.0, 1.0),
        headRight: headRight,
      );
  return [
    for (var i = 0; i < 3; i++) at(128),
    for (final a in up) at(a),
    for (var i = 0; i < 8; i++) at(top),
    for (final a in up.reversed) at(a),
    for (var i = 0; i < 3; i++) at(128),
  ];
}

Iterable<FeedbackCue> _cues(List<ProcessorResult> results) =>
    results.map((r) => r.cue).whereType<FeedbackCue>();

void main() {
  test('the synthetic frame measures the hip angle it was built with', () {
    final processor = SitUpProcessor();
    for (final angle in <double>[128, 90, 60, 45]) {
      expect(processor.primaryAngle(_frame(angle)), closeTo(angle, 0.01));
      expect(processor.primaryAngle(_frame(angle, headRight: true)),
          closeTo(angle, 0.01));
    }
  });

  test('sitting up to upright scores 100', () {
    final processor = SitUpProcessor();
    final results = _play(processor, _sitUp(50));
    expect(processor.repScores, [100]);
    expect(_cues(results), isEmpty);
  });

  test('sitting up halfway scores 50', () {
    final processor = SitUpProcessor();
    _play(processor, _sitUp(78));
    expect(processor.repScores, [50]);
  });

  test('a rise that stops short is cued in its own words, not counted', () {
    final processor = SitUpProcessor();
    final results = _play(processor, _sitUp(90));
    expect(processor.repCount, 0);
    expect(_cues(results), contains(FeedbackCue.sitUpHigher));
  });

  test('a crunch-sized lift counts nothing and says nothing', () {
    final processor = SitUpProcessor();
    final results = _play(processor, _sitUp(104));
    expect(processor.repCount, 0);
    expect(_cues(results), isEmpty);
  });

  test('lying the other way round counts just the same', () {
    final processor = SitUpProcessor();
    final results = _play(processor, [
      for (var i = 0; i < 5; i++) ..._sitUp(50, headRight: true),
    ]);
    expect(processor.repCount, 5);
    expect(_cues(results), isEmpty);
  });

  test('sit-ups without lying back down are not counted, and say why', () {
    final processor = SitUpProcessor();
    final results = _play(processor, [
      for (var i = 0; i < 3; i++) _frame(128),
      for (var rep = 0; rep < 3; rep++)
        for (final a in <double>[100, 75, 50, 50, 50, 75, 95, 100]) _frame(a),
    ]);
    expect(processor.repCount, 0);
    expect(_cues(results), contains(FeedbackCue.lieBackFully));
  });

  group('form', () {
    test('feet coming off the floor are cued', () {
      final processor = SitUpProcessor();
      final results = _play(processor, _sitUp(50, feetLift: 0.3));
      expect(_cues(results), contains(FeedbackCue.feetDown));
      // Still a rep - the cue corrects form, it does not void the sit-up.
      expect(processor.repCount, 1);
    });

    test('feet shifting a little say nothing', () {
      final processor = SitUpProcessor();
      expect(_cues(_play(processor, _sitUp(50, feetLift: 0.08))), isEmpty);
    });

    test('with no lying-back position seen yet, feet are not judged', () {
      final processor = SitUpProcessor();
      final frames = [for (var i = 0; i < 6; i++) _frame(70, feetLift: 0.4)];
      expect(_cues(_play(processor, frames)),
          isNot(contains(FeedbackCue.feetDown)));
    });
  });

  test('reset forgets where the feet rested along with the count', () {
    final processor = SitUpProcessor();
    _play(processor, _sitUp(50));
    processor.reset();
    expect(processor.repCount, 0);
    final frames = [for (var i = 0; i < 6; i++) _frame(70, feetLift: 0.4)];
    expect(
        _cues(_play(processor, frames)), isNot(contains(FeedbackCue.feetDown)));
  });

  test('the catalog name situp_v1 builds this processor', () {
    final processor = processorFor('situp_v1');
    expect(processor, isA<SitUpProcessor>());
    expect(processor!.algorithm, 'situp_v1');
    expect(processor.setupHintKey, 'msg_ai_situp_setup');
    expect(processor.rangeLabelKey, 'label_ai_range');
  });
}
