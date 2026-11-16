import 'dart:math' as math;

import 'package:bodify/posecoach/curl_processor.dart';
import 'package:bodify/posecoach/exercise_processor.dart';
import 'package:bodify/posecoach/exercise_processor_factory.dart';
import 'package:bodify/posecoach/feedback_cue.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

typedef _Point = ({double x, double y});

/// [v] turned through [degrees] in image space.
_Point _turn(_Point v, double degrees) {
  final r = degrees * math.pi / 180;
  return (
    x: v.x * math.cos(r) - v.y * math.sin(r),
    y: v.x * math.sin(r) + v.y * math.cos(r),
  );
}

_Point _from(_Point origin, _Point direction, double length) =>
    (x: origin.x + direction.x * length, y: origin.y + direction.y * length);

_Point _unit(_Point from, _Point to) {
  final dx = to.x - from.x;
  final dy = to.y - from.y;
  final length = math.sqrt(dx * dx + dy * dy);
  return (x: dx / length, y: dy / length);
}

/// One frame of a curl seen side-on, built from the three things the
/// processor judges: the elbow angle, how far the upper arm has swung away
/// from the torso ([drift]), and how the torso leans ([lean], degrees from
/// vertical, positive towards the way the user faces).
///
/// Only the left arm is visible, as for someone standing with their left
/// side to the phone. [facingLeft] turns the same person round.
Pose _frame(
  double elbowAngle, {
  double drift = 5,
  double lean = 0,
  bool facingLeft = false,
}) {
  final f = facingLeft ? -1.0 : 1.0;
  const hip = (x: 300.0, y: 600.0);
  final l = lean * math.pi / 180;
  final shoulder =
      (x: hip.x + f * 250 * math.sin(l), y: hip.y - 250 * math.cos(l));

  // The upper arm hangs along the torso, swung forward by the drift.
  final elbow = _from(shoulder, _turn(_unit(shoulder, hip), -f * drift), 150);
  // The forearm leaves the elbow at the elbow angle, on the front of the body.
  final wrist = _from(elbow, _turn(_unit(elbow, shoulder), f * elbowAngle), 130);

  PoseLandmark at(PoseLandmarkType type, _Point p) =>
      PoseLandmark(type: type, x: p.x, y: p.y, z: 0, likelihood: 0.99);

  return Pose(landmarks: {
    PoseLandmarkType.leftShoulder: at(PoseLandmarkType.leftShoulder, shoulder),
    PoseLandmarkType.leftElbow: at(PoseLandmarkType.leftElbow, elbow),
    PoseLandmarkType.leftWrist: at(PoseLandmarkType.leftWrist, wrist),
    PoseLandmarkType.leftHip: at(PoseLandmarkType.leftHip, hip),
  });
}

List<ProcessorResult> _play(CurlProcessor processor, List<Pose> frames) {
  final t0 = DateTime(2026, 1, 1);
  const step = Duration(microseconds: 1000000 ~/ 15);
  return [
    for (var i = 0; i < frames.length; i++)
      processor.process(frames[i], at: t0.add(step * i)),
  ];
}

/// Arm hanging, up to [top] and held, back down - about 1.5 s at 15 fps.
///
/// [drift] and [lean] are where the elbow and the torso have got to by the
/// top of the curl. They build up with the arm, the way a real swing does,
/// from the arm hanging at the side and the torso standing at [restLean].
List<Pose> _curl(
  double top, {
  double drift = 5,
  double lean = 0,
  double restLean = 0,
  bool facingLeft = false,
}) {
  Pose rest() => _frame(165, lean: restLean, facingLeft: facingLeft);
  Pose moving(double a) {
    final done = ((165 - a) / (165 - top)).clamp(0.0, 1.0);
    return _frame(
      a,
      drift: 5 + (drift - 5) * done,
      lean: restLean + (lean - restLean) * done,
      facingLeft: facingLeft,
    );
  }

  final up = <double>[150, 130, 110, 90, 70].where((a) => a > top).toList();
  return [
    for (var i = 0; i < 3; i++) rest(),
    for (final a in up) moving(a),
    for (var i = 0; i < 4; i++) moving(top),
    for (final a in up.reversed) moving(a),
    for (var i = 0; i < 3; i++) rest(),
  ];
}

Iterable<FeedbackCue> _cues(List<ProcessorResult> results) =>
    results.map((r) => r.cue).whereType<FeedbackCue>();

void main() {
  test('the synthetic frame measures the elbow angle it was built with', () {
    final processor = CurlProcessor();
    for (final angle in <double>[170, 100, 60, 45]) {
      expect(processor.primaryAngle(_frame(angle)), closeTo(angle, 0.01));
      expect(processor.primaryAngle(_frame(angle, facingLeft: true)),
          closeTo(angle, 0.01));
    }
  });

  test('a full curl scores 100', () {
    final processor = CurlProcessor();
    final results = _play(processor, _curl(50));
    expect(processor.repScores, [100]);
    expect(_cues(results), isEmpty);
  });

  test('a curl that stops with the forearm just past level scores 50', () {
    final processor = CurlProcessor();
    _play(processor, _curl(85));
    expect(processor.repScores, [50]);
  });

  test('a curl that stops short is cued in its own words, not counted', () {
    final processor = CurlProcessor();
    final results = _play(processor, _curl(120));
    expect(processor.repCount, 0);
    expect(_cues(results), contains(FeedbackCue.curlHigher));
    expect(_cues(results), isNot(contains(FeedbackCue.goDeeper)));
  });

  test('facing the other way counts just the same', () {
    final processor = CurlProcessor();
    final results = _play(processor, [
      for (var i = 0; i < 5; i++) ..._curl(50, facingLeft: true),
    ]);
    expect(processor.repCount, 5);
    expect(_cues(results), isEmpty);
  });

  test('half reps off the top are not counted, and the user is told why', () {
    final processor = CurlProcessor();
    final results = _play(processor, [
      for (var i = 0; i < 3; i++) _frame(165),
      // Up, down only to 120, up again, down only to 120 - never straight.
      for (var rep = 0; rep < 3; rep++) ...[
        for (final a in <double>[110, 80, 50, 50, 50, 80, 110, 120])
          _frame(a),
      ],
    ]);
    expect(processor.repCount, 0);
    expect(_cues(results), contains(FeedbackCue.extendArms));
  });

  group('form', () {
    test('the elbow swinging away from the body is cued', () {
      final processor = CurlProcessor();
      final results = _play(processor, _curl(50, drift: 40));
      expect(_cues(results), contains(FeedbackCue.pinElbows));
      // Still a rep - the cue corrects form, it does not void the curl.
      expect(processor.repCount, 1);
    });

    test('a little drift at the top says nothing', () {
      final processor = CurlProcessor();
      expect(_cues(_play(processor, _curl(50, drift: 18))), isEmpty);
    });

    test('rocking the torso back to throw the weight is cued', () {
      final processor = CurlProcessor();
      final results = _play(processor, _curl(50, lean: -20));
      expect(_cues(results), contains(FeedbackCue.noSwing));
    });

    test('rocking forward into the lift is cued too', () {
      final processor = CurlProcessor();
      final results = _play(processor, _curl(50, lean: 22));
      expect(_cues(results), contains(FeedbackCue.noSwing));
    });

    test('standing at an angle throughout is not swinging', () {
      // A torso that leans eighteen degrees and stays there has not moved -
      // the same reading a phone propped off level gives an upright one. It
      // is past the swing allowance measured from vertical, and well inside
      // it measured from where the torso stood.
      final processor = CurlProcessor();
      final results = _play(processor, _curl(50, lean: 18, restLean: 18));
      expect(_cues(results), isEmpty);
    });

    test('with no rest posture seen yet, swinging is not judged', () {
      final processor = CurlProcessor();
      final frames = [for (var i = 0; i < 6; i++) _frame(90, lean: -25)];
      expect(_cues(_play(processor, frames)),
          isNot(contains(FeedbackCue.noSwing)));
    });
  });

  test('reset forgets the rest posture along with the count', () {
    final processor = CurlProcessor();
    _play(processor, _curl(50));
    processor.reset();
    expect(processor.repCount, 0);
    final frames = [for (var i = 0; i < 6; i++) _frame(90, lean: -25)];
    expect(
        _cues(_play(processor, frames)), isNot(contains(FeedbackCue.noSwing)));
  });

  test('the catalog name curl_v1 builds this processor', () {
    final processor = processorFor('curl_v1');
    expect(processor, isA<CurlProcessor>());
    expect(processor!.algorithm, 'curl_v1');
    expect(processor.setupHintKey, 'msg_ai_curl_setup');
    expect(processor.rangeLabelKey, 'label_ai_range');
  });
}
