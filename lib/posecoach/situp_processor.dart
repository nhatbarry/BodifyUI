import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import 'exercise_processor.dart';
import 'feedback_cue.dart';
import 'pose_geometry.dart';
import 'setup_guide.dart';

/// Sit-ups, counted from the hip.
///
/// ## The angles
///
/// Shoulder-hip-knee, the same three points as the leg raise, but here the
/// legs stay put and the torso travels. Lying back with the knees up and the
/// feet flat, the thighs slope at 45-60 degrees and the angle reads 120-135;
/// sitting up until the torso is upright closes it to 30-45.
///
/// The angle rather than how far the shoulders are off the floor, for the
/// reason the push-up gives: a height changes with where the phone is
/// propped, an angle between two limbs does not.
///
/// [restAngle] is 110, low enough that somebody lying with their heels
/// tucked close still reads as lying down. [milestone1Angle] at 85 is the
/// torso about halfway up; [milestone2Angle] at 65 is close to upright, with
/// room for legs set a little straighter than usual.
///
/// A crunch is deliberately not this algorithm: the shoulders lift a hand's
/// width and the angle moves about twenty degrees, which leaves too little
/// room between "at rest" and "counted" to set thresholds by reasoning alone.
/// It wants measuring on a real set first.
///
/// ## The form check
///
/// **Feet leaving the floor** - the legs swinging to help the trunk up. The
/// ankle is compared against where it rested while lying back, in shin
/// lengths, the way the squat compares a heel against how it stood.
///
/// Hands hauling on the neck is the other fault worth catching, and is left
/// out: it needs the ear and the shoulder placed to within a few degrees on
/// a body lying down, and nothing here has measured whether ML Kit can.
class SitUpProcessor extends ExerciseProcessor {
  @override
  String get algorithm => 'situp_v1';

  @override
  double get restAngle => 110;

  @override
  double get milestone1Angle => 85;

  @override
  double get milestone2Angle => 65;

  @override
  Duration get minRepDuration => const Duration(milliseconds: 600);

  /// Narrower than the default 15: [restAngle] is already ten degrees and
  /// more under lying flat, so a torso that reaches 100 has plainly been
  /// lifted. Not narrower still - a head and shoulders coming off the floor
  /// is not a sit-up that fell short.
  @override
  double get noticeableDip => 10;

  @override
  String get setupHintKey => 'msg_ai_situp_setup';

  @override
  SetupGuide? get setupGuide => sitUpSetupGuide;

  @override
  String get rangeLabelKey => 'label_ai_range';

  @override
  FeedbackCue get shallowCue => FeedbackCue.sitUpHigher;

  /// Sit-ups done without lying all the way back never close a rep, and the
  /// counter would otherwise stop without a word.
  @override
  FeedbackCue? get incompleteReturnCue => FeedbackCue.lieBackFully;

  /// How far the ankle may rise from where it rested, in shin lengths.
  static const double _feetLiftTolerance = 0.15;

  static const int _formDebounceFrames = 3;

  int _feetFrames = 0;

  /// Where the ankle sat in the image while lying back, per side. Null until
  /// seen at rest: with nothing to compare against, nothing is judged.
  final Map<BodySideId, double> _restAnkleY = {};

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

    final knee = sideLandmark(pose, side,
        left: PoseLandmarkType.leftKnee, right: PoseLandmarkType.rightKnee);
    final ankle = sideLandmark(pose, side,
        left: PoseLandmarkType.leftAnkle, right: PoseLandmarkType.rightAnkle);
    if (!allConfident([knee, ankle])) {
      _feetFrames = 0;
      return null;
    }

    if (angle >= restAngle) {
      final before = _restAnkleY[side];
      _restAnkleY[side] =
          before == null ? ankle!.y : before + 0.3 * (ankle!.y - before);
      _feetFrames = 0;
      return null;
    }

    final rest = _restAnkleY[side];
    final shin = landmarkDistance(knee!, ankle!);
    if (rest == null || shin < 1) {
      _feetFrames = 0;
      return null;
    }

    // Image y grows downwards, so a foot coming up has a smaller y.
    if ((rest - ankle.y) / shin > _feetLiftTolerance) {
      _feetFrames += 1;
      if (_feetFrames >= _formDebounceFrames) {
        _feetFrames = 0;
        return FeedbackCue.feetDown;
      }
    } else {
      _feetFrames = 0;
    }

    return null;
  }

  @override
  void reset() {
    super.reset();
    _feetFrames = 0;
    _restAnkleY.clear();
    _side = null;
    _confidence = null;
  }
}
