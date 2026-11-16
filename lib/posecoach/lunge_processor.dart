import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import 'exercise_processor.dart';
import 'feedback_cue.dart';
import 'pose_geometry.dart';
import 'setup_guide.dart';
import 'squat_processor.dart';

/// Lunges and split squats, counted from the knee of the front leg.
///
/// ## Which leg
///
/// The squat reads whichever leg the camera sees best, because both knees do
/// the same thing. Here they do not, and the squat's notes list "two knees
/// at different angles, and which one the camera sees is luck" as the reason
/// these exercises were left out. So the leg is chosen by what it is doing,
/// not by how well it is seen:
///
///   * **A foot in the air is never the working leg.** One ankle well above
///     the other is a rear foot on a bench (the working leg is the other
///     one), or a knee driven up between reps (not a lunge at all). Reading
///     the lifted leg would count marching on the spot as lunges.
///   * **Otherwise the higher knee is the front leg.** The front shin stays
///     close to upright, so that knee keeps its height all the way down
///     while the rear knee drops to the floor. This needs no idea of which
///     way the user is facing.
///   * **Standing tall, the knees are level and neither rule speaks.** The
///     leg already being read is kept; with none yet, the straighter one -
///     in a split stance that is the front leg.
///
/// Side-on, like the squat, and for the same reason. Standing reads about
/// 170 and a rear knee on the floor puts the front knee at about 90, so
/// [milestone2Angle] at 100 is full depth with some room and
/// [milestone1Angle] at 125 a half lunge.
///
/// Walking lunges are not assigned this algorithm: three steps and the user
/// is out of frame.
///
/// ## The form checks
///
/// All three on the front leg, and only near the bottom - a foot in the
/// middle of a step tilts and leans in ways that are not faults:
///
///   * **The front heel lifting**, against how that foot sat while standing,
///     exactly as the squat does it. The rear heel is up by design and is
///     never looked at.
///   * **The knee out past the toes**, by more than [_kneePastToesTolerance]
///     of a shin. Some forward travel is fine; this much means the stride is
///     too short.
///   * **The chest dropping**, past [_maxTorsoLean]. Tighter than the squat's
///     55: a lunge has no bar pulling the torso forward.
class LungeProcessor extends ExerciseProcessor {
  @override
  String get algorithm => 'lunge_v1';

  @override
  double get restAngle => 160;

  @override
  double get milestone1Angle => 125;

  @override
  double get milestone2Angle => 100;

  @override
  Duration get minRepDuration => const Duration(milliseconds: 600);

  /// Wider than the default 15. Stepping forward bends the knee on its own -
  /// the leg swings through at 140 or so before the foot lands - and that is
  /// a step, not a lunge that stopped short.
  @override
  double get noticeableDip => 25;

  @override
  String get setupHintKey => 'msg_ai_lunge_setup';

  @override
  SetupGuide? get setupGuide => lungeSetupGuide;

  /// One Leg Dumbbell Squat (AKA Dumbbell Bulgarian Split Squat), the one
  /// lunge in the catalog done with the rear foot up on a bench (see
  /// `sql_script/assign_camera_batch1.sql`).
  static const int bulgarianSplitSquatId = 517;

  @override
  SetupGuide? setupGuideFor(int exerciseId) =>
      exerciseId == bulgarianSplitSquatId
          ? bulgarianSplitSquatSetupGuide
          : setupGuide;

  @override
  FeedbackCue? get incompleteReturnCue => FeedbackCue.standTall;

  /// How much higher one knee must be, in shin lengths, to be the front leg.
  static const double _frontKneeMargin = 0.25;

  /// How much higher one ankle must be, in shin lengths, for that foot to be
  /// off the floor. The rear foot of a lunge sits on its toes, a tenth or two
  /// of a shin up; a foot on a bench or a lifted knee is far more.
  static const double _liftedFootMargin = 0.35;

  static const double _maxTorsoLean = 45;
  static const double _heelLiftTolerance = 0.08;
  static const double _kneePastToesTolerance = 0.10;
  static const int _formDebounceFrames = 3;

  int _leanFrames = 0;
  int _heelFrames = 0;
  int _kneeFrames = 0;

  /// Heel height relative to the toes while standing, per side.
  final Map<BodySideId, double> _standingHeel = {};

  BodySideId? _side;
  double? _confidence;

  @override
  String? get activeSide => switch (_side) {
        BodySideId.left => 'L',
        BodySideId.right => 'R',
        null => null,
      };

  @override
  double? get activeConfidence => _confidence;

  @override
  double? primaryAngle(Pose pose) {
    final front = _frontLeg(
      _leg(pose, BodySideId.left),
      _leg(pose, BodySideId.right),
    );
    _side = front?.id;
    _confidence = front?.confidence;
    return front?.angle;
  }

  static BodySide? _leg(Pose pose, BodySideId side) {
    final hip = sideLandmark(pose, side,
        left: PoseLandmarkType.leftHip, right: PoseLandmarkType.rightHip);
    final knee = sideLandmark(pose, side,
        left: PoseLandmarkType.leftKnee, right: PoseLandmarkType.rightKnee);
    final ankle = sideLandmark(pose, side,
        left: PoseLandmarkType.leftAnkle, right: PoseLandmarkType.rightAnkle);
    if (!allConfident([hip, knee, ankle])) return null;
    return BodySide(side, hip!, knee!, ankle!);
  }

  BodySide? _frontLeg(BodySide? left, BodySide? right) {
    if (left == null || right == null) return left ?? right;

    final shin = (landmarkDistance(left.vertex, left.last) +
            landmarkDistance(right.vertex, right.last)) /
        2;
    if (shin >= 1) {
      // Image y grows downwards, so the higher joint has the smaller y.
      final leftFootHigher = (right.last.y - left.last.y) / shin;
      if (leftFootHigher > _liftedFootMargin) return right;
      if (leftFootHigher < -_liftedFootMargin) return left;

      final leftKneeHigher = (right.vertex.y - left.vertex.y) / shin;
      if (leftKneeHigher >= _frontKneeMargin) return left;
      if (leftKneeHigher <= -_frontKneeMargin) return right;
    }

    if (_side == BodySideId.left) return left;
    if (_side == BodySideId.right) return right;
    return left.angle >= right.angle ? left : right;
  }

  @override
  FeedbackCue? checkForm(Pose pose, double angle, RepStage stage) {
    final side = _side;
    if (side == null) return null;

    if (angle >= restAngle) {
      // Both feet, not just the one being read: with alternating lunges the
      // leg that steps forward next has to have been seen standing too.
      for (final each in BodySideId.values) {
        _rememberStandingFoot(pose, each);
      }
      _clearFaults();
      return null;
    }

    if (angle > milestone1Angle) {
      _clearFaults();
      return null;
    }

    final lift = _heelLift(pose, side);
    if (lift != null && lift > _heelLiftTolerance) {
      _heelFrames += 1;
      if (_heelFrames >= _formDebounceFrames) {
        _heelFrames = 0;
        return FeedbackCue.heelsDown;
      }
    } else {
      _heelFrames = 0;
    }

    final past = kneePastToes(pose, side);
    if (past != null && past > _kneePastToesTolerance) {
      _kneeFrames += 1;
      if (_kneeFrames >= _formDebounceFrames) {
        _kneeFrames = 0;
        return FeedbackCue.kneeBehindToes;
      }
    } else {
      _kneeFrames = 0;
    }

    final lean = SquatProcessor.torsoLean(pose, side);
    if (lean != null && lean > _maxTorsoLean) {
      _leanFrames += 1;
      if (_leanFrames >= _formDebounceFrames) {
        _leanFrames = 0;
        return FeedbackCue.chestUp;
      }
    } else {
      _leanFrames = 0;
    }

    return null;
  }

  /// How far the knee sits beyond the toes, in shin lengths - positive when
  /// it is out past them. Null when the foot is not seen.
  ///
  /// Which way is forward comes from the foot itself: toes point where the
  /// user is facing, whichever side of them the phone is on.
  static double? kneePastToes(Pose pose, BodySideId side) {
    final knee = sideLandmark(pose, side,
        left: PoseLandmarkType.leftKnee, right: PoseLandmarkType.rightKnee);
    final ankle = sideLandmark(pose, side,
        left: PoseLandmarkType.leftAnkle, right: PoseLandmarkType.rightAnkle);
    final heel = sideLandmark(pose, side,
        left: PoseLandmarkType.leftHeel, right: PoseLandmarkType.rightHeel);
    final toes = sideLandmark(pose, side,
        left: PoseLandmarkType.leftFootIndex,
        right: PoseLandmarkType.rightFootIndex);
    if (!allConfident([knee, ankle, heel, toes])) return null;

    final shin = landmarkDistance(knee!, ankle!);
    final facing = toes!.x - heel!.x;
    if (shin < 1 || facing == 0) return null;
    return (knee.x - toes.x) * (facing > 0 ? 1 : -1) / shin;
  }

  void _rememberStandingFoot(Pose pose, BodySideId side) {
    final now = SquatProcessor.heelAboveToes(pose, side);
    if (now == null) return;
    final before = _standingHeel[side];
    _standingHeel[side] = before == null ? now : before + 0.3 * (now - before);
  }

  double? _heelLift(Pose pose, BodySideId side) {
    final reference = _standingHeel[side];
    final now = SquatProcessor.heelAboveToes(pose, side);
    if (reference == null || now == null) return null;
    return now - reference;
  }

  void _clearFaults() {
    _leanFrames = 0;
    _heelFrames = 0;
    _kneeFrames = 0;
  }

  @override
  void reset() {
    super.reset();
    _clearFaults();
    _standingHeel.clear();
    _side = null;
    _confidence = null;
  }
}
