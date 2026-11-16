import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import 'exercise_processor.dart';
import 'feedback_cue.dart';
import 'pose_geometry.dart';
import 'setup_guide.dart';

/// Curls, counted from the elbow.
///
/// ## The angles
///
/// Shoulder-elbow-wrist again, as for the push-up, but the other way up: the
/// arm hangs nearly straight at rest and closes as the weight comes up. That
/// still fits the base class as it stands - a rep leaves the open position,
/// reaches a closed one and returns - so the "bottom" the base class talks
/// about is the top of the curl.
///
/// Read **side-on**, with the working arm towards the camera. A curl swings
/// the forearm straight at a camera in front of it: halfway up the forearm
/// points down the lens, shoulder, elbow and wrist land almost on one spot,
/// and the angle between them means nothing.
///
/// From the geometry: a hanging arm reads 160-175, a forearm level with the
/// floor 90, and a full squeeze 40-55. [restAngle] is 145 and not higher
/// because a curl is meant to stop a little short of straight - the catalog's
/// own instructions say to keep a slight bend so the tension stays on the
/// biceps. [milestone1Angle] at 100 counts a curl that got the forearm past
/// level; [milestone2Angle] at 65 leaves room for a camera that is not quite
/// side-on. A starting point, like the squat's, to be checked against the
/// tuning readout on a real set.
///
/// ## The form checks
///
/// The two ways a curl is cheated both happen in the plane a side-on camera
/// sees:
///
///   * **The elbow leaving the body.** The upper arm swinging forward lets
///     the shoulder lift the weight. Measured as the angle between the torso
///     and the upper arm, past [_maxElbowDrift] - a few degrees of drift at
///     the top is normal, thirty is the front delt doing the work.
///   * **The torso rocking.** Leaning back to throw the weight up. Measured
///     against how the torso stood at rest rather than against vertical, so
///     somebody who simply stands at a slight angle - or a phone propped a
///     little off level - is not told to stop swinging.
///
/// Elbows flaring sideways is not here: it happens along the camera's line
/// of sight.
class CurlProcessor extends ExerciseProcessor {
  @override
  String get algorithm => 'curl_v1';

  @override
  double get restAngle => 145;

  @override
  double get milestone1Angle => 100;

  @override
  double get milestone2Angle => 65;

  /// A strict curl takes a second or more. Half a second top to top is the
  /// weight being thrown, or a glitch.
  @override
  Duration get minRepDuration => const Duration(milliseconds: 500);

  @override
  String get setupHintKey => 'msg_ai_curl_setup';

  @override
  SetupGuide? get setupGuide => curlSetupGuide;

  /// The seated curls in the catalog, by id (see
  /// `sql_script/assign_camera_batch1.sql`): Seated Dumbbell Curl, Seated
  /// Hammer Curl, One-Arm Seated Dumbbell Curl, Seated Dumbbell Reverse Curl
  /// and Seated Zottman Curl. Sitting puts the elbow lower, so the camera
  /// goes lower too, and the figure shows a bench.
  static const Set<int> seatedIds = {63, 194, 195, 613, 615};

  @override
  SetupGuide? setupGuideFor(int exerciseId) =>
      seatedIds.contains(exerciseId) ? seatedCurlSetupGuide : setupGuide;

  @override
  String get rangeLabelKey => 'label_ai_range';

  @override
  FeedbackCue get shallowCue => FeedbackCue.curlHigher;

  /// Half reps off the top are the commonest way a set of curls goes wrong,
  /// and without this the counter just stops moving.
  @override
  FeedbackCue? get incompleteReturnCue => FeedbackCue.extendArms;

  /// Degrees between torso and upper arm past which the elbow has left the
  /// body.
  static const double _maxElbowDrift = 30;

  /// Degrees the torso may move from where it stood at rest.
  static const double _maxTorsoSwing = 15;

  static const int _formDebounceFrames = 3;

  int _driftFrames = 0;
  int _swingFrames = 0;

  /// How the torso leaned with the arm hanging - what a swing is measured
  /// from. Null until the user has been seen at rest.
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
      leftVertex: PoseLandmarkType.leftElbow,
      leftLast: PoseLandmarkType.leftWrist,
      rightFirst: PoseLandmarkType.rightShoulder,
      rightVertex: PoseLandmarkType.rightElbow,
      rightLast: PoseLandmarkType.rightWrist,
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
    final elbow = sideLandmark(pose, side,
        left: PoseLandmarkType.leftElbow, right: PoseLandmarkType.rightElbow);
    if (!allConfident([shoulder, hip, elbow])) {
      _driftFrames = 0;
      _swingFrames = 0;
      return null;
    }

    final lean = leanFromVertical(shoulder!, hip!);

    if (angle >= restAngle) {
      final before = _restLean;
      // Averaged, so one jittery frame does not become the posture every
      // later frame is judged against.
      _restLean = before == null ? lean : before + 0.3 * (lean - before);
      _driftFrames = 0;
      _swingFrames = 0;
      return null;
    }

    final rest = _restLean;
    if (rest != null && (lean - rest).abs() > _maxTorsoSwing) {
      _swingFrames += 1;
      if (_swingFrames >= _formDebounceFrames) {
        _swingFrames = 0;
        return FeedbackCue.noSwing;
      }
    } else {
      _swingFrames = 0;
    }

    if (jointAngle(hip, shoulder, elbow!) > _maxElbowDrift) {
      _driftFrames += 1;
      if (_driftFrames >= _formDebounceFrames) {
        _driftFrames = 0;
        return FeedbackCue.pinElbows;
      }
    } else {
      _driftFrames = 0;
    }

    return null;
  }

  @override
  void reset() {
    super.reset();
    _driftFrames = 0;
    _swingFrames = 0;
    _restLean = null;
    _side = null;
    _confidence = null;
  }
}
