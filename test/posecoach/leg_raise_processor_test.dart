import 'dart:math' as math;

import 'package:bodify/posecoach/exercise_processor.dart';
import 'package:bodify/posecoach/exercise_processor_factory.dart';
import 'package:bodify/posecoach/feedback_cue.dart';
import 'package:bodify/posecoach/leg_raise_processor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

typedef _Point = ({double x, double y});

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

Pose _pose({
  required _Point shoulder,
  required _Point hip,
  required _Point knee,
  required _Point ankle,
}) {
  PoseLandmark at(PoseLandmarkType type, _Point p) =>
      PoseLandmark(type: type, x: p.x, y: p.y, z: 0, likelihood: 0.99);
  return Pose(landmarks: {
    PoseLandmarkType.leftShoulder: at(PoseLandmarkType.leftShoulder, shoulder),
    PoseLandmarkType.leftHip: at(PoseLandmarkType.leftHip, hip),
    PoseLandmarkType.leftKnee: at(PoseLandmarkType.leftKnee, knee),
    PoseLandmarkType.leftAnkle: at(PoseLandmarkType.leftAnkle, ankle),
  });
}

/// Lying on the back, seen side-on, built from the hip angle and the knee
/// angle. Legs flat on the floor is 180; legs straight up is 90. A knee
/// angle under 180 lets the shins drop back towards the floor, the way they
/// do when somebody bends their knees to make the raise easier. [hipsUp]
/// tips the torso about the shoulders, lifting the hips off the floor by
/// that many degrees - the thrust at the top of a leg raise with hip thrust.
Pose _lying(
  double hipAngle, {
  double kneeAngle = 178,
  double hipsUp = 0,
  bool headRight = false,
}) {
  final f = headRight ? -1.0 : 1.0;
  double rad(double degrees) => degrees * math.pi / 180;

  final shoulder = (x: 450.0 - f * 250, y: 700.0);
  final hip = (
    x: shoulder.x + f * 250 * math.cos(rad(hipsUp)),
    y: shoulder.y - 250 * math.sin(rad(hipsUp)),
  );

  // How far the thigh has come up off the line of the torso, and the shin
  // after it.
  final thighUp = 180 - hipAngle + hipsUp;
  final shinUp = thighUp - (180 - kneeAngle);
  final knee = (
    x: hip.x + f * 200 * math.cos(rad(thighUp)),
    y: hip.y - 200 * math.sin(rad(thighUp)),
  );
  final ankle = (
    x: knee.x + f * 200 * math.cos(rad(shinUp)),
    y: knee.y - 200 * math.sin(rad(shinUp)),
  );
  return _pose(shoulder: shoulder, hip: hip, knee: knee, ankle: ankle);
}

/// Hanging from a bar, seen side-on. [swing] tips the whole torso, degrees
/// from vertical, positive with the hips going the way the user faces.
Pose _hanging(
  double hipAngle, {
  double kneeAngle = 178,
  double swing = 0,
  bool facingLeft = false,
}) {
  final f = facingLeft ? -1.0 : 1.0;
  const shoulder = (x: 400.0, y: 200.0);
  final s = swing * math.pi / 180;
  final hip =
      (x: shoulder.x + f * 250 * math.sin(s), y: shoulder.y + 250 * math.cos(s));
  // The thigh leaves the hip at the hip angle, out in front of the body.
  final knee = _from(hip, _turn(_unit(hip, shoulder), f * hipAngle), 200);
  // The shin hangs from the knee, folding back under the thigh.
  final ankle = _from(knee, _turn(_unit(knee, hip), -f * kneeAngle), 200);
  return _pose(shoulder: shoulder, hip: hip, knee: knee, ankle: ankle);
}

List<ProcessorResult> _play(LegRaiseProcessor processor, List<Pose> frames) {
  final t0 = DateTime(2026, 1, 1);
  const step = Duration(microseconds: 1000000 ~/ 15);
  return [
    for (var i = 0; i < frames.length; i++)
      processor.process(frames[i], at: t0.add(step * i)),
  ];
}

/// Legs down, up to [top] and held, back down - 1.5 to 2 s at 15 fps, which
/// is what a controlled raise takes. [frame] draws one position, so the same
/// rep can be lying or hanging; its second argument is how far through the
/// lift the frame is, 0 to 1.
List<Pose> _raise(double top, Pose Function(double angle, double done) frame) {
  final up = <double>[160, 145, 130, 115, 100].where((a) => a > top).toList();
  Pose at(double a) => frame(a, ((172 - a) / (172 - top)).clamp(0.0, 1.0));
  return [
    for (var i = 0; i < 3; i++) at(172),
    for (final a in up) at(a),
    for (var i = 0; i < 8; i++) at(top),
    for (final a in up.reversed) at(a),
    for (var i = 0; i < 3; i++) at(172),
  ];
}

Iterable<FeedbackCue> _cues(List<ProcessorResult> results) =>
    results.map((r) => r.cue).whereType<FeedbackCue>();

void main() {
  test('the synthetic frames measure the hip angle they were built with', () {
    final processor = LegRaiseProcessor();
    for (final angle in <double>[172, 130, 100, 90]) {
      expect(processor.primaryAngle(_lying(angle)), closeTo(angle, 0.01));
      expect(processor.primaryAngle(_lying(angle, headRight: true)),
          closeTo(angle, 0.01));
      expect(processor.primaryAngle(_hanging(angle)), closeTo(angle, 0.01));
      expect(processor.primaryAngle(_hanging(angle, facingLeft: true)),
          closeTo(angle, 0.01));
    }
  });

  group('lying down', () {
    test('legs raised to upright score 100', () {
      final processor = LegRaiseProcessor();
      final results = _play(processor, _raise(92, (a, _) => _lying(a)));
      expect(processor.repScores, [100]);
      expect(_cues(results), isEmpty);
    });

    test('legs raised halfway score 50', () {
      final processor = LegRaiseProcessor();
      _play(processor, _raise(120, (a, _) => _lying(a)));
      expect(processor.repScores, [50]);
    });

    test('a raise that stops short is cued in its own words, not counted',
        () {
      final processor = LegRaiseProcessor();
      final results = _play(processor, _raise(137, (a, _) => _lying(a)));
      expect(processor.repCount, 0);
      expect(_cues(results), contains(FeedbackCue.raiseLegsHigher));
    });

    test('lying the other way round counts just the same', () {
      final processor = LegRaiseProcessor();
      _play(processor, [
        for (var i = 0; i < 4; i++)
          ..._raise(92, (a, _) => _lying(a, headRight: true)),
      ]);
      expect(processor.repCount, 4);
    });

    test('bending the knees is cued, and the hip is still what is scored',
        () {
      final processor = LegRaiseProcessor();
      final results = _play(
        processor,
        _raise(92, (a, done) => _lying(a, kneeAngle: 178 - 58 * done)),
      );
      expect(_cues(results), contains(FeedbackCue.legsStraight));
      expect(processor.repScores, [100]);
    });

    test('legs softening a little on the way says nothing', () {
      final processor = LegRaiseProcessor();
      final results = _play(
        processor,
        _raise(92, (a, done) => _lying(a, kneeAngle: 178 - 18 * done)),
      );
      expect(_cues(results), isEmpty);
    });

    test('lifting the hips off the floor at the top is not swinging', () {
      // The torso tips thirty degrees - more than a hanging body is allowed
      // to move - and it is the exercise, not a fault: swinging is something
      // only a body hanging from a bar can do.
      final processor = LegRaiseProcessor();
      final results = _play(processor, [
        for (var i = 0; i < 3; i++)
          ..._raise(92, (a, done) => _lying(a, hipsUp: 30 * done)),
      ]);
      expect(_cues(results), isNot(contains(FeedbackCue.noSwing)));
      expect(processor.repCount, 3);
    });

    test('turning back up before the legs are down is cued', () {
      final processor = LegRaiseProcessor();
      final results = _play(processor, [
        for (var i = 0; i < 3; i++) _lying(172),
        for (var rep = 0; rep < 3; rep++)
          for (final a in <double>[140, 115, 92, 92, 92, 115, 135, 142])
            _lying(a),
      ]);
      expect(processor.repCount, 0);
      expect(_cues(results), contains(FeedbackCue.lowerLegsFully));
    });
  });

  group('hanging', () {
    test('legs raised level score 100', () {
      final processor = LegRaiseProcessor();
      final results = _play(processor, _raise(92, (a, _) => _hanging(a)));
      expect(processor.repScores, [100]);
      expect(_cues(results), isEmpty);
    });

    test('swinging the torso is cued', () {
      final processor = LegRaiseProcessor();
      final results = _play(
        processor,
        _raise(92, (a, done) => _hanging(a, swing: -35 * done)),
      );
      expect(_cues(results), contains(FeedbackCue.noSwing));
    });

    test('and is seen just the same facing the other way', () {
      final processor = LegRaiseProcessor();
      final results = _play(
        processor,
        _raise(
            92, (a, done) => _hanging(a, swing: -35 * done, facingLeft: true)),
      );
      expect(_cues(results), contains(FeedbackCue.noSwing));
    });

    test('leaning back a little to balance the legs is not swinging', () {
      final processor = LegRaiseProcessor();
      final results = _play(
        processor,
        _raise(92, (a, done) => _hanging(a, swing: -15 * done)),
      );
      expect(_cues(results), isEmpty);
    });
  });

  group('knee raise', () {
    test('counts the same movement with the knees tucked', () {
      final processor = LegRaiseProcessor.kneeRaise();
      final results = _play(
        processor,
        _raise(92, (a, done) => _hanging(a, kneeAngle: 178 - 100 * done)),
      );
      expect(processor.repScores, [100]);
      // Bent knees are the exercise here, not a fault.
      expect(_cues(results), isEmpty);
    });

    test('puts a short rep in words that fit bent knees', () {
      final processor = LegRaiseProcessor.kneeRaise();
      final results = _play(
        processor,
        _raise(138, (a, done) => _hanging(a, kneeAngle: 178 - 80 * done)),
      );
      expect(processor.repCount, 0);
      expect(_cues(results), contains(FeedbackCue.raiseKneesHigher));
    });

    test('legs drifting a few degrees while hanging say nothing', () {
      final processor = LegRaiseProcessor.kneeRaise();
      final results = _play(processor, [
        for (var i = 0; i < 10; i++)
          for (final a in <double>[172, 160, 152, 160, 172]) _hanging(a),
      ]);
      expect(processor.repCount, 0);
      expect(_cues(results), isEmpty);
    });
  });

  test('the catalog names build the two versions', () {
    final legs = processorFor('leg_raise_v1');
    final knees = processorFor('knee_raise_v1');
    expect(legs, isA<LegRaiseProcessor>());
    expect(knees, isA<LegRaiseProcessor>());
    // Each set is stored under the name that scored it.
    expect(legs!.algorithm, 'leg_raise_v1');
    expect(knees!.algorithm, 'knee_raise_v1');
    expect(legs.rangeLabelKey, 'label_ai_range');
  });
}
