import '../core/app_strings.dart';

/// Something the coach says about the user's form.
///
/// An enum rather than a string so the processor - which knows about angles,
/// not about language - never has to build a sentence. The wording is looked
/// up here, from the same table the rest of the app uses, so the spoken cue
/// follows the app's language setting rather than the phone's.
enum FeedbackCue {
  /// Dipped, but not far enough for the rep to count.
  goDeeper('msg_cue_go_deeper'),

  /// Hips sagging below the shoulder-ankle line - the banana plank.
  raiseHips('msg_cue_raise_hips'),

  /// Hips riding above the line - piking, which shortens the movement.
  lowerHips('msg_cue_lower_hips'),

  /// Went down and up too fast to be a real rep, so it was not counted.
  /// Said out loud because otherwise the user sees the counter ignore them
  /// with no idea why.
  slowDown('msg_cue_slow_down'),

  /// Squat: the torso pitched so far forward the hips are doing the lift.
  chestUp('msg_cue_chest_up'),

  /// Squat: weight rolling onto the toes, heels leaving the floor.
  heelsDown('msg_cue_heels_down'),

  /// Lunge: the front knee well out past the toes - the stride is too short
  /// and the knee is taking what the hip should.
  kneeBehindToes('msg_cue_knee_behind_toes'),

  /// Lunge: dropped into the next rep without standing up from the last.
  standTall('msg_cue_stand_tall'),

  /// Curl: the arm came up, but not far enough for the rep to count.
  curlHigher('msg_cue_curl_higher'),

  /// Curl: started the next rep with the arm still bent.
  extendArms('msg_cue_extend_arms'),

  /// Curl: the upper arm swinging away from the body, which hands the lift
  /// to the shoulder.
  pinElbows('msg_cue_pin_elbows'),

  /// Curl, hanging raises: the torso rocking to throw the weight up.
  noSwing('msg_cue_no_swing'),

  /// Leg raise: the legs came up, but not far enough to count.
  raiseLegsHigher('msg_cue_raise_legs_higher'),

  /// Knee raise: the same, in the words that fit bent knees.
  raiseKneesHigher('msg_cue_raise_knees_higher'),

  /// Leg and knee raises: turned back up before the legs were down again.
  lowerLegsFully('msg_cue_lower_legs_fully'),

  /// Leg raise: knees bending, which shortens the lever and the work.
  legsStraight('msg_cue_legs_straight'),

  /// Sit-up: the torso came up, but not far enough to count.
  sitUpHigher('msg_cue_sit_up_higher'),

  /// Sit-up: started the next rep without lying back down.
  lieBackFully('msg_cue_lie_back_fully'),

  /// Sit-up: feet leaving the floor, the legs helping the trunk up.
  feetDown('msg_cue_feet_down');

  const FeedbackCue(this.stringKey);

  final String stringKey;

  /// What to show on the banner and speak aloud.
  String get text => tr(stringKey);
}
