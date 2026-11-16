import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import 'exercise_processor.dart';
import 'feedback_cue.dart';
import 'pose_geometry.dart';
import 'setup_guide.dart';

/// Leg raises and knee raises, counted from the hip.
///
/// ## The angles
///
/// Shoulder-hip-knee: nearly straight with the legs down, closing as they
/// come up. Read to the **knee**, not the ankle, for two reasons. A thigh is
/// a thigh whether the leg below it is straight or tucked, so one measurement
/// serves the straight-leg raise and the knee raise alike; and it keeps
/// measuring the hip honestly when somebody bends their knees to make a leg
/// raise easier - which is then a form fault to mention, not a different
/// number to score.
///
/// Being a joint angle, it reads the same lying on the floor and hanging
/// from a bar, so both are this one processor. Side-on in either case: from
/// the front the legs come straight at the camera.
///
/// From the geometry: legs down is 165-180, thighs level with the hips (or
/// legs upright, lying down) is 90. Full marks at 105, half at 130. The
/// straight-leg version asks for the legs to come back to 155; the knee
/// raise to 150.
///
/// ## The form checks
///
///   * **Knees bending**, in the straight-leg version only: hip-knee-ankle
///     below [_minKneeAngle].
///   * **Swinging**, hanging only: the torso moving more than
///     [_maxTorsoSwing] from where it hung at rest. A little lean back as the
///     legs come up is how the body balances, so the allowance is generous.
///     Whether the user is hanging is read from the torso itself - upright at
///     rest means a bar, flat means the floor - so the two need no separate
///     setting.
///
/// A lower back arching off the floor is the other classic fault and is not
/// here: ML Kit has no landmark on the spine to see it with.
class LegRaiseProcessor extends ExerciseProcessor {
  /// Straight legs - `leg_raise_v1`.
  LegRaiseProcessor() : _bentKnees = false;

  /// Knees tucked - `knee_raise_v1`. The same count, without the straight-leg
  /// check and in words that fit.
  LegRaiseProcessor.kneeRaise() : _bentKnees = true;

  final bool _bentKnees;

  @override
  String get algorithm => _bentKnees ? 'knee_raise_v1' : 'leg_raise_v1';

  @override
  double get restAngle => _bentKnees ? 150 : 155;

  @override
  double get milestone1Angle => 130;

  @override
  double get milestone2Angle => 105;

  @override
  Duration get minRepDuration => const Duration(milliseconds: 600);

  /// Much narrower than the default 15, because [restAngle] already sits
  /// twenty degrees and more under where the legs really rest. Anything that
  /// gets past it is a lift somebody meant, and with the default there would
  /// be almost no room left between "worth mentioning" and "counted" - a
  /// knee raise that stopped at 140 would be ignored in silence.
  @override
  double get noticeableDip => 5;

  @override
  String get setupHintKey => 'msg_ai_leg_raise_setup';

  /// Lying down for a leg raise, hanging for a knee raise: what most of the
  /// catalog's exercises on each algorithm are.
  @override
  SetupGuide? get setupGuide =>
      _bentKnees ? kneeRaiseSetupGuide : legRaiseSetupGuide;

  /// The one exercise on each algorithm done in the other posture, by its
  /// catalog id (see `sql_script/assign_camera_batch1.sql`): Hanging Leg
  /// Raise (7) and Lying Floor Knee Tuck (20).
  static const int hangingLegRaiseId = 7;
  static const int lyingKneeTuckId = 20;

  @override
  SetupGuide? setupGuideFor(int exerciseId) {
    if (!_bentKnees && exerciseId == hangingLegRaiseId) {
      return hangingLegRaiseSetupGuide;
    }
    if (_bentKnees && exerciseId == lyingKneeTuckId) {
      return lyingKneeTuckSetupGuide;
    }
    return setupGuide;
  }

  @override
  String get rangeLabelKey => 'label_ai_range';

  @override
  FeedbackCue get shallowCue =>
      _bentKnees ? FeedbackCue.raiseKneesHigher : FeedbackCue.raiseLegsHigher;

  @override
  FeedbackCue? get incompleteReturnCue => FeedbackCue.lowerLegsFully;

  /// Hip-knee-ankle below this is a bent knee. Not 180: legs soften a little
  /// on the way down without anyone cheating.
  static const double _minKneeAngle = 150;

  /// Degrees from vertical within which a torso at rest is hanging, not
  /// lying down.
  static const double _uprightWithin = 35;

  static const double _maxTorsoSwing = 25;
  static const int _formDebounceFrames = 3;

  int _kneeFrames = 0;
  int _swingFrames = 0;

  /// How the torso leaned with the legs down. Null until seen at rest.
  double? _restLean;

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
    final side = clearestSide(
      pose,
      leftFirst: PoseLandmarkType.leftShoulder,
      leftVertex: PoseLandmarkType.leftHip,
      leftLast: PoseLandmarkType.leftKnee,
      rightFirst: PoseLandmarkType.rightShoulder,
      rightVertex: PoseLandmarkType.rightHip,
      rightLast: PoseLandmarkType.rightKnee,
      current: _side,
    );
    _side = side?.id;
    _confidence = side?.confidence;
    return side?.angle;
  }

  @override
  FeedbackCue? checkForm(Pose pose, double angle, RepStage stage) {
    final side = _side;
    if (side == null) return null;

    final shoulder = sideLandmark(pose, side,
        left: PoseLandmarkType.leftShoulder,
        right: PoseLandmarkType.rightShoulder);
    final hip = sideLandmark(pose, side,
        left: PoseLandmarkType.leftHip, right: PoseLandmarkType.rightHip);
    if (!allConfident([shoulder, hip])) {
      _kneeFrames = 0;
      _swingFrames = 0;
      return null;
    }

    final lean = leanFromVertical(shoulder!, hip!);

    if (angle >= restAngle) {
      final before = _restLean;
      _restLean = before == null ? lean : before + 0.3 * (lean - before);
      _kneeFrames = 0;
      _swingFrames = 0;
      return null;
    }

    final rest = _restLean;
    final hanging = rest != null && rest.abs() < _uprightWithin;
    if (hanging && (lean - rest).abs() > _maxTorsoSwing) {
      _swingFrames += 1;
      if (_swingFrames >= _formDebounceFrames) {
        _swingFrames = 0;
        return FeedbackCue.noSwing;
      }
    } else {
      _swingFrames = 0;
    }

    if (!_bentKnees) {
      final knee = sideLandmark(pose, side,
          left: PoseLandmarkType.leftKnee, right: PoseLandmarkType.rightKnee);
      final ankle = sideLandmark(pose, side,
          left: PoseLandmarkType.leftAnkle,
          right: PoseLandmarkType.rightAnkle);
      if (allConfident([knee, ankle]) &&
          jointAngle(hip, knee!, ankle!) < _minKneeAngle) {
        _kneeFrames += 1;
        if (_kneeFrames >= _formDebounceFrames) {
          _kneeFrames = 0;
          return FeedbackCue.legsStraight;
        }
      } else {
        _kneeFrames = 0;
      }
    }

    return null;
  }

  @override
  void reset() {
    super.reset();
    _kneeFrames = 0;
    _swingFrames = 0;
    _restLean = null;
    _side = null;
    _confidence = null;
  }
}
