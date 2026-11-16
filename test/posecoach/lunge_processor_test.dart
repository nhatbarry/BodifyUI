import 'dart:math' as math;

import 'package:bodify/posecoach/exercise_processor.dart';
import 'package:bodify/posecoach/exercise_processor_factory.dart';
import 'package:bodify/posecoach/feedback_cue.dart';
import 'package:bodify/posecoach/lunge_processor.dart';
import 'package:bodify/posecoach/pose_geometry.dart';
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

const double _shin = 200;

/// Landmarks for one leg, on whichever side of the body it belongs to.
Map<PoseLandmarkType, PoseLandmark> _legLandmarks(
  BodySideId side, {
  required _Point hip,
  required _Point knee,
  required _Point ankle,
  _Point? heel,
  _Point? toes,
  _Point? shoulder,
}) {
  final left = side == BodySideId.left;
  PoseLandmark at(PoseLandmarkType type, _Point p) =>
      PoseLandmark(type: type, x: p.x, y: p.y, z: 0, likelihood: 0.99);
  MapEntry<PoseLandmarkType, PoseLandmark> entry(
          PoseLandmarkType l, PoseLandmarkType r, _Point p) =>
      MapEntry(left ? l : r, at(left ? l : r, p));

  return Map.fromEntries([
    entry(PoseLandmarkType.leftHip, PoseLandmarkType.rightHip, hip),
    entry(PoseLandmarkType.leftKnee, PoseLandmarkType.rightKnee, knee),
    entry(PoseLandmarkType.leftAnkle, PoseLandmarkType.rightAnkle, ankle),
    if (heel != null)
      entry(PoseLandmarkType.leftHeel, PoseLandmarkType.rightHeel, heel),
    if (toes != null)
      entry(PoseLandmarkType.leftFootIndex, PoseLandmarkType.rightFootIndex,
          toes),
    if (shoulder != null)
      entry(PoseLandmarkType.leftShoulder, PoseLandmarkType.rightShoulder,
          shoulder),
  ]);
}

/// One frame of a lunge seen side-on, built from what the processor judges:
/// the front knee's angle, how far the torso leans, how far the front heel
/// has risen (in shin lengths) and how far the front shin tilts forward -
/// which is what carries the knee out over the toes.
///
/// The rear leg follows the front one down the way a real one does: level
/// with it standing, its knee near the floor at the bottom, its foot up on
/// the toes throughout. [front] says which leg is forward, [facingLeft]
/// turns the whole person round, and [rearFootOnBench] lifts the rear foot
/// a shin's height, as in a Bulgarian split squat.
Pose _frame(
  double frontKnee, {
  double lean = 15,
  double heelLift = 0,
  double shinTilt = 5,
  BodySideId front = BodySideId.left,
  bool facingLeft = false,
  bool rearFootOnBench = false,
}) {
  final f = facingLeft ? -1.0 : 1.0;
  final t = shinTilt * math.pi / 180;

  const ankle = (x: 500.0, y: 800.0);
  final knee =
      (x: ankle.x + f * _shin * math.sin(t), y: ankle.y - _shin * math.cos(t));
  // The thigh leaves the knee at the knee angle, going back and up.
  final hip = _from(knee, _turn(_unit(knee, ankle), f * frontKnee), 200);
  final l = lean * math.pi / 180;
  final shoulder =
      (x: hip.x + f * 250 * math.sin(l), y: hip.y - 250 * math.cos(l));
  final heel = (x: ankle.x - f * 20, y: ankle.y + 10 - heelLift * _shin);
  final toes = (x: ankle.x + f * 60, y: ankle.y + 10);

  // How far down the lunge is, 0 standing to 1 at the bottom.
  final down = ((170 - frontKnee) / 80).clamp(0.0, 1.0);
  final rearKnee =
      (x: hip.x - f * (30 + 70 * down), y: knee.y + 170 * down);
  final rearAnkle = rearFootOnBench
      ? (x: rearKnee.x - f * 190, y: ankle.y - _shin)
      : (x: rearKnee.x - f * (110 + 60 * down), y: 780 - 10 * down);

  final rear = front == BodySideId.left ? BodySideId.right : BodySideId.left;
  return Pose(landmarks: {
    ..._legLandmarks(front,
        hip: hip,
        knee: knee,
        ankle: ankle,
        heel: heel,
        toes: toes,
        shoulder: shoulder),
    ..._legLandmarks(rear, hip: hip, knee: rearKnee, ankle: rearAnkle),
  });
}

/// Standing tall with the feet together: both legs straight and level.
Pose _standing() {
  const hip = (x: 500.0, y: 400.0);
  return Pose(landmarks: {
    ..._legLandmarks(BodySideId.left,
        hip: hip,
        knee: (x: 505.0, y: 600.0),
        ankle: (x: 500.0, y: 800.0),
        shoulder: (x: 510.0, y: 150.0)),
    ..._legLandmarks(BodySideId.right,
        hip: hip,
        knee: (x: 495.0, y: 600.0),
        ankle: (x: 500.0, y: 800.0)),
  });
}

/// Standing on the left leg with the right knee driven up to hip height -
/// what the end of a reverse lunge often looks like, and what marching on
/// the spot looks like all the time.
Pose _kneeDrive() {
  const hip = (x: 500.0, y: 400.0);
  return Pose(landmarks: {
    ..._legLandmarks(BodySideId.left,
        hip: hip,
        knee: (x: 505.0, y: 600.0),
        ankle: (x: 500.0, y: 800.0),
        shoulder: (x: 510.0, y: 150.0)),
    ..._legLandmarks(BodySideId.right,
        hip: hip,
        knee: (x: 690.0, y: 420.0),
        ankle: (x: 690.0, y: 610.0)),
  });
}

List<ProcessorResult> _play(LungeProcessor processor, List<Pose> frames) {
  final t0 = DateTime(2026, 1, 1);
  const step = Duration(microseconds: 1000000 ~/ 15);
  return [
    for (var i = 0; i < frames.length; i++)
      processor.process(frames[i], at: t0.add(step * i)),
  ];
}

/// Standing, down to [bottom] and held, back up - about 1.6 s at 15 fps.
/// The faults named apply at the bottom only, where they are judged.
List<Pose> _lunge(
  double bottom, {
  double bottomLean = 20,
  double bottomHeelLift = 0,
  double bottomShinTilt = 5,
  BodySideId front = BodySideId.left,
  bool facingLeft = false,
  bool rearFootOnBench = false,
}) {
  Pose at(double a, {bool atBottom = false}) => _frame(
        a,
        lean: atBottom ? bottomLean : 15,
        heelLift: atBottom ? bottomHeelLift : 0,
        shinTilt: atBottom ? bottomShinTilt : 5,
        front: front,
        facingLeft: facingLeft,
        rearFootOnBench: rearFootOnBench,
      );
  final down = <double>[160, 145, 130, 115].where((a) => a > bottom).toList();
  return [
    for (var i = 0; i < 3; i++) at(172),
    for (final a in down) at(a),
    for (var i = 0; i < 4; i++) at(bottom, atBottom: true),
    for (final a in down.reversed) at(a),
    for (var i = 0; i < 3; i++) at(172),
  ];
}

Iterable<FeedbackCue> _cues(List<ProcessorResult> results) =>
    results.map((r) => r.cue).whereType<FeedbackCue>();

void main() {
  test('the synthetic frame measures the front knee it was built with', () {
    for (final angle in <double>[172, 130, 100, 90]) {
      expect(LungeProcessor().primaryAngle(_frame(angle)),
          closeTo(angle, 0.01));
      expect(LungeProcessor().primaryAngle(_frame(angle, facingLeft: true)),
          closeTo(angle, 0.01));
    }
  });

  test('a lunge to a level thigh scores 100', () {
    final processor = LungeProcessor();
    final results = _play(processor, _lunge(90));
    expect(processor.repScores, [100]);
    expect(_cues(results), isEmpty);
  });

  test('a half lunge scores 50', () {
    final processor = LungeProcessor();
    _play(processor, _lunge(115));
    expect(processor.repScores, [50]);
  });

  test('a lunge that stops short is cued, not counted', () {
    final processor = LungeProcessor();
    final results = _play(processor, _lunge(130));
    expect(processor.repCount, 0);
    expect(_cues(results), contains(FeedbackCue.goDeeper));
  });

  test('the knee bend of an ordinary step is not a lunge that stopped short',
      () {
    // A leg swinging through bends to about 140 before the foot lands.
    final processor = LungeProcessor();
    final results = _play(processor, _lunge(142));
    expect(processor.repCount, 0);
    expect(_cues(results), isEmpty);
  });

  test('ten lunges count ten', () {
    final processor = LungeProcessor();
    _play(processor, [for (var i = 0; i < 10; i++) ..._lunge(90)]);
    expect(processor.repCount, 10);
    expect(processor.score, 1000);
  });

  group('which leg', () {
    test('the front leg is read, whichever side of the body it is', () {
      for (final front in BodySideId.values) {
        final processor = LungeProcessor();
        expect(processor.primaryAngle(_frame(95, front: front)),
            closeTo(95, 0.01));
        expect(processor.activeSide, front == BodySideId.left ? 'L' : 'R');
      }
    });

    test('alternating legs counts every lunge', () {
      final processor = LungeProcessor();
      _play(processor, [
        for (var i = 0; i < 6; i++)
          ..._lunge(90, front: i.isEven ? BodySideId.left : BodySideId.right),
      ]);
      expect(processor.repCount, 6);
    });

    test('with the rear foot on a bench, the front leg is still the one read',
        () {
      final processor = LungeProcessor();
      for (final angle in <double>[172, 130, 95]) {
        expect(processor.primaryAngle(_frame(angle, rearFootOnBench: true)),
            closeTo(angle, 0.01));
      }
      processor.reset();
      _play(processor, [
        for (var i = 0; i < 3; i++) ..._lunge(90, rearFootOnBench: true),
      ]);
      expect(processor.repCount, 3);
    });

    test('a knee driven up between reps is not read as a lunge', () {
      // The lifted leg bends to a right angle with its knee the higher of
      // the two - everything the front leg of a lunge does, except that its
      // foot is in the air. Held for most of a second each time, so nothing
      // but the choice of leg stands between this and five counted reps.
      final processor = LungeProcessor();
      expect(processor.primaryAngle(_kneeDrive()), greaterThan(170));

      processor.reset();
      _play(processor, [
        for (var rep = 0; rep < 5; rep++) ...[
          for (var i = 0; i < 4; i++) _standing(),
          for (var i = 0; i < 12; i++) _kneeDrive(),
        ],
        for (var i = 0; i < 4; i++) _standing(),
      ]);
      expect(processor.repCount, 0);
    });
  });

  group('form', () {
    test('the front heel leaving the floor is cued', () {
      final processor = LungeProcessor();
      final results = _play(processor, _lunge(90, bottomHeelLift: 0.15));
      expect(_cues(results), contains(FeedbackCue.heelsDown));
      // Still a rep - the cue corrects form, it does not void the lunge.
      expect(processor.repCount, 1);
    });

    test('the knee out past the toes is cued', () {
      final processor = LungeProcessor();
      final results = _play(processor, _lunge(90, bottomShinTilt: 32));
      expect(_cues(results), contains(FeedbackCue.kneeBehindToes));
    });

    test('and is seen just the same facing the other way', () {
      final processor = LungeProcessor();
      final results =
          _play(processor, _lunge(90, bottomShinTilt: 32, facingLeft: true));
      expect(_cues(results), contains(FeedbackCue.kneeBehindToes));
    });

    test('a knee over the middle of the foot says nothing', () {
      final processor = LungeProcessor();
      expect(_cues(_play(processor, _lunge(90, bottomShinTilt: 15))), isEmpty);
    });

    test('folding forward at the bottom is cued', () {
      final processor = LungeProcessor();
      final results = _play(processor, _lunge(90, bottomLean: 55));
      expect(_cues(results), contains(FeedbackCue.chestUp));
    });

    test('an ordinary forward lean says nothing', () {
      final processor = LungeProcessor();
      expect(_cues(_play(processor, _lunge(90, bottomLean: 35))), isEmpty);
    });

    test('the rear heel, which is up by design, is never mentioned', () {
      final processor = LungeProcessor();
      final results = _play(processor, [
        for (var i = 0; i < 4; i++)
          ..._lunge(90, front: i.isEven ? BodySideId.left : BodySideId.right),
      ]);
      expect(_cues(results), isNot(contains(FeedbackCue.heelsDown)));
    });
  });

  test('dropping into the next rep without standing up is cued', () {
    final processor = LungeProcessor();
    final results = _play(processor, [
      for (var i = 0; i < 3; i++) _frame(172),
      for (var rep = 0; rep < 3; rep++) ...[
        for (final a in <double>[145, 115, 90, 90, 90, 115, 135, 145])
          _frame(a),
      ],
    ]);
    expect(_cues(results), contains(FeedbackCue.standTall));
  });

  test('the catalog name lunge_v1 builds this processor', () {
    final processor = processorFor('lunge_v1');
    expect(processor, isA<LungeProcessor>());
    expect(processor!.algorithm, 'lunge_v1');
    expect(processor.setupHintKey, 'msg_ai_lunge_setup');
  });
}
