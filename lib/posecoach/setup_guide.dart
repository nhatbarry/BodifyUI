import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

/// One position of the little figure the camera screen shows before a set.
///
/// Everything is in a unit square - x to the right, y downwards, like the
/// image the camera sees - so the painter can draw it at any size. The figure
/// is what the camera should be looking at: for a squat, somebody side-on.
///
/// The three points [first], [vertex] and [last] are the joint the algorithm
/// measures, the same triple a processor's `primaryAngle` reads. They are kept
/// apart from [bones] because they are drawn differently: the whole point of
/// the guide is to show which angle has to be visible.
class GuideFigure {
  const GuideFigure({
    required this.head,
    required this.headRadius,
    required this.bones,
    required this.joints,
    required this.first,
    required this.vertex,
    required this.last,
    this.props = const [],
  });

  /// Things that are not the person - a bench to sit on - as lines, drawn
  /// faintly behind the figure the way the floor is.
  final List<(Offset, Offset)> props;

  /// Centre of the head.
  final Offset head;
  final double headRadius;

  /// The rest of the body, as pairs of points to join.
  final List<(Offset, Offset)> bones;

  /// Where a dot is drawn on the rest of the body.
  final List<Offset> joints;

  final Offset first;
  final Offset vertex;
  final Offset last;

  /// The measured angle at [vertex], in degrees - 180 is a straight limb.
  double get angle {
    final a = first - vertex;
    final b = last - vertex;
    final magnitude = a.distance * b.distance;
    if (magnitude <= 0) return 180;
    final cosine = ((a.dx * b.dx + a.dy * b.dy) / magnitude).clamp(-1.0, 1.0);
    return math.acos(cosine) * 180 / math.pi;
  }
}

/// What the camera screen shows to say "film me from here" for one exercise.
///
/// A function rather than a recording: the figure is worked out from joint
/// angles, so it bends the way a body does and can be drawn at any point of
/// the movement - which is also what lets a test check that the rep it shows
/// is one the algorithm would count.
class SetupGuide {
  const SetupGuide(
    this.figureAt, {
    this.viewport = standingViewport,
    this.floorY = 0.957,
    this.barY,
    this.labelDirection,
  });

  /// The figure [progress] of the way through a rep: 0 at the top of the
  /// movement, 1 at the bottom.
  final GuideFigure Function(double progress) figureAt;

  /// The part of the figure's coordinates the frame shows, which also sets
  /// the frame's shape. Somebody standing needs a tall frame and somebody
  /// lying down a wide one: a push-up in the squat's frame would be a thin
  /// line across the bottom of it.
  final Rect viewport;

  /// Where the floor line is drawn, or null for no floor - somebody hanging
  /// from a bar has nothing under them worth drawing.
  final double? floorY;

  /// Where a pull-up bar is drawn, or null for none.
  final double? barY;

  /// Which way from the joint the angle's number is set, or null for inside
  /// the angle, along the line that halves it.
  ///
  /// Inside is right for a knee or a hip. A curl closes to 40 degrees with
  /// the upper arm pointing at the shoulder, and the line halving that angle
  /// runs straight into the shoulder and head: the number ended up on top of
  /// them. A curl sets its number in front of the elbow instead.
  final Offset? labelDirection;

  /// Width over height of the frame.
  double get aspectRatio => viewport.width / viewport.height;
}

/// The frame of somebody standing: the middle of the unit square, as tall
/// as it is.
const Rect standingViewport = Rect.fromLTRB(0.07, 0, 0.93, 1);

/// A squat, seen from the side.
const SetupGuide squatSetupGuide = SetupGuide(_squatFigure);

/// A lunge on the spot (a split squat), seen from the side.
const SetupGuide lungeSetupGuide = SetupGuide(_lungeFigure);

/// A Bulgarian split squat: the lunge with the rear foot up on a bench.
const SetupGuide bulgarianSplitSquatSetupGuide =
    SetupGuide(_bulgarianSplitSquatFigure);

/// A dumbbell curl, seen from the side with the working arm nearest.
const SetupGuide curlSetupGuide = SetupGuide(
  _curlFigure,
  labelDirection: Offset(1, 0.1),
);

/// A dumbbell curl sitting on a bench - the seated curls in the catalog.
const SetupGuide seatedCurlSetupGuide = SetupGuide(
  _seatedCurlFigure,
  labelDirection: Offset(1, 0.1),
);

/// A push-up, seen from the side.
const SetupGuide pushUpSetupGuide = SetupGuide(
  _pushUpFigure,
  viewport: Rect.fromLTRB(0, 0.48, 0.98, 1),
);

/// A leg raise lying on the floor, seen from the side. Four of the five
/// exercises on `leg_raise_v1` are done lying down.
const SetupGuide legRaiseSetupGuide = SetupGuide(
  _legRaiseFigure,
  viewport: Rect.fromLTRB(0, 0.38, 1.02, 1),
);

/// A hanging knee raise, seen from the side. Two of the three exercises on
/// `knee_raise_v1` hang from a bar.
const SetupGuide kneeRaiseSetupGuide = SetupGuide(
  _kneeRaiseFigure,
  viewport: Rect.fromLTRB(0.14, 0, 1.03, 1.19),
  floorY: null,
  barY: 0.055,
);

/// A straight-leg raise hanging from a bar - Hanging Leg Raise, the one
/// `leg_raise_v1` exercise not done lying down.
const SetupGuide hangingLegRaiseSetupGuide = SetupGuide(
  _hangingLegRaiseFigure,
  viewport: Rect.fromLTRB(0.14, 0, 1.12, 1.19),
  floorY: null,
  barY: 0.055,
);

/// A knee tuck lying on the floor - Lying Floor Knee Tuck, the one
/// `knee_raise_v1` exercise not done hanging.
const SetupGuide lyingKneeTuckSetupGuide = SetupGuide(
  _lyingKneeTuckFigure,
  viewport: Rect.fromLTRB(0, 0.38, 1.02, 1),
);

/// A sit-up, knees bent and feet on the floor, seen from the side.
const SetupGuide sitUpSetupGuide = SetupGuide(
  _sitUpFigure,
  viewport: Rect.fromLTRB(-0.02, 0.42, 0.95, 1),
);

/// A point [length] away from [from], in the direction [degrees] clockwise
/// from straight up. The figure faces right, so a positive angle leans it
/// forwards and a negative one backwards.
Offset _reach(Offset from, double length, double degrees) {
  final r = degrees * math.pi / 180;
  return from + Offset(math.sin(r), -math.cos(r)) * length;
}

/// The direction of [v] in the same degrees [_reach] takes.
double _heading(Offset v) => math.atan2(v.dx, -v.dy) * 180 / math.pi;

/// The joint of a two-piece limb that runs [upper] from [from] and then
/// [lower] to [to] - a knee between a hip and an ankle that both stay put.
///
/// Two points fit; the one on the side of [towards] is taken. Used wherever
/// both ends of a limb are pinned (a foot on the floor, a hand on the bar)
/// and stacking angles up from one end would not land on the other.
Offset _bend(
  Offset from,
  Offset to,
  double upper,
  double lower,
  Offset towards,
) {
  final span = to - from;
  final d = span.distance;
  final u = span / d;
  final along = (upper * upper - lower * lower + d * d) / (2 * d);
  final across = math.sqrt(math.max(0.0, upper * upper - along * along));
  final normal = Offset(-u.dy, u.dx);
  final side = normal.dx * towards.dx + normal.dy * towards.dy >= 0 ? 1 : -1;
  return from + u * along + normal * (across * side);
}

/// How far apart the two ends of a limb of [a] and [b] are when the joint
/// between them is bent to [degrees].
double _span(double a, double b, double degrees) =>
    math.sqrt(a * a + b * b - 2 * a * b * math.cos(degrees * math.pi / 180));

// The squat's proportions, shared by every figure so they all read as the
// same person.
const _shin = 0.235;
const _thigh = 0.235;
const _torso = 0.275;
const _upperArm = 0.15;
const _forearm = 0.14;
const _headRadius = 0.058;
const _neck = 0.03 + _headRadius;

GuideFigure _squatFigure(double progress) {
  final p = progress.clamp(0.0, 1.0);
  double between(double top, double bottom) => top + (bottom - top) * p;

  const shin = 0.235;
  const thigh = 0.235;
  const torso = 0.275;
  const upperArm = 0.15;
  const forearm = 0.14;
  const headRadius = 0.058;

  // The feet never move. Everything above is stacked on the ankle, one
  // segment at a time, each leaning by an angle that grows with the squat.
  const ankle = Offset(0.395, 0.915);
  const heel = Offset(0.360, 0.945);
  const toes = Offset(0.495, 0.945);

  // The shin tips forward over the toes and the thigh drops back until it is
  // level: 173 degrees at the knee standing, 68 at the bottom. That is what a
  // real squat to parallel reads side-on (see SquatProcessor).
  final knee = _reach(ankle, shin, between(3, 28));
  final hip = _reach(knee, thigh, -between(4, 84));
  final lean = between(4, 38);
  final shoulder = _reach(hip, torso, lean);
  // The head stays more upright than the back: eyes forward, not at the floor.
  final head = _reach(shoulder, 0.03 + headRadius, lean * 0.6);
  // Arms hang at the top and come up in front as a counterweight.
  final elbow = _reach(shoulder, upperArm, 180 - between(8, 80));
  final wrist = _reach(elbow, forearm, 180 - between(14, 88));

  return GuideFigure(
    head: head,
    headRadius: headRadius,
    bones: [
      (shoulder, hip),
      (shoulder, elbow),
      (elbow, wrist),
      (ankle, heel),
      (ankle, toes),
    ],
    joints: [shoulder, elbow, wrist],
    first: hip,
    vertex: knee,
    last: ankle,
  );
}

GuideFigure _lungeFigure(double progress) =>
    _splitStanceFigure(progress, rearFootOnBench: false);

GuideFigure _bulgarianSplitSquatFigure(double progress) =>
    _splitStanceFigure(progress, rearFootOnBench: true);

GuideFigure _splitStanceFigure(
  double progress, {
  required bool rearFootOnBench,
}) {
  final p = progress.clamp(0.0, 1.0);
  double between(double top, double bottom) => top + (bottom - top) * p;

  // Both feet stay where they are, a stride apart: the front one flat, the
  // back one on its toes - or, for a Bulgarian split squat, laces down on a
  // bench behind. The hip drops between them.
  const frontAnkle = Offset(0.60, 0.915);
  const frontHeel = Offset(0.565, 0.945);
  const frontToes = Offset(0.70, 0.945);
  const benchTop = 0.685;
  final rearAnkle = rearFootOnBench
      ? const Offset(0.17, benchTop - 0.025)
      : const Offset(0.15, 0.89);
  final rearToes = rearFootOnBench
      ? const Offset(0.105, benchTop - 0.005)
      : const Offset(0.205, 0.945);

  // The front knee goes from nearly straight to a right angle with the shin
  // upright over the ankle - past the 100 the algorithm gives full marks at.
  final kneeAngle = between(165, 90);
  final reach = _span(_thigh, _shin, kneeAngle);
  final hipX = between(0.40, 0.365);
  final rise = math.sqrt(
      reach * reach - (frontAnkle.dx - hipX) * (frontAnkle.dx - hipX));
  final hip = Offset(hipX, frontAnkle.dy - rise);
  final knee = _bend(hip, frontAnkle, _thigh, _shin, const Offset(1, 0));
  final rearKnee = _bend(hip, rearAnkle, _thigh, _shin, const Offset(0, 1));

  final lean = between(2, 6);
  final shoulder = _reach(hip, _torso, lean);
  final head = _reach(shoulder, _neck, lean * 0.6);
  // Arms hang, as they do holding dumbbells.
  final elbow = _reach(shoulder, _upperArm, 174);
  final wrist = _reach(elbow, _forearm, 176);

  return GuideFigure(
    head: head,
    headRadius: _headRadius,
    bones: [
      (shoulder, hip),
      (shoulder, elbow),
      (elbow, wrist),
      (hip, rearKnee),
      (rearKnee, rearAnkle),
      (rearAnkle, rearToes),
      (frontAnkle, frontHeel),
      (frontAnkle, frontToes),
    ],
    joints: [shoulder, elbow, wrist, rearKnee, rearAnkle],
    first: hip,
    vertex: knee,
    last: frontAnkle,
    props: rearFootOnBench
        ? const [
            (Offset(0.10, benchTop), Offset(0.27, benchTop)),
            (Offset(0.12, benchTop), Offset(0.12, 0.957)),
            (Offset(0.25, benchTop), Offset(0.25, 0.957)),
          ]
        : const [],
  );
}

GuideFigure _curlFigure(double progress) {
  final p = progress.clamp(0.0, 1.0);
  double between(double top, double bottom) => top + (bottom - top) * p;

  // Standing still: only the forearm moves. The elbow stays by the side,
  // which is the form the algorithm asks for.
  const ankle = Offset(0.45, 0.915);
  const heel = Offset(0.415, 0.945);
  const toes = Offset(0.55, 0.945);
  final knee = _reach(ankle, _shin, 2);
  final hip = _reach(knee, _thigh, -2);
  final shoulder = _reach(hip, _torso, 2);
  final head = _reach(shoulder, _neck, 2);

  // A hanging arm (170; the algorithm counts from 145) curled up to 40
  // (full marks under 65).
  const upperArmHeading = 174.0;
  final elbowAngle = between(170, 40);
  final elbow = _reach(shoulder, _upperArm, upperArmHeading);
  final wrist = _reach(elbow, _forearm, upperArmHeading - (180 - elbowAngle));

  return GuideFigure(
    head: head,
    headRadius: _headRadius,
    bones: [
      (shoulder, hip),
      (hip, knee),
      (knee, ankle),
      (ankle, heel),
      (ankle, toes),
    ],
    joints: [hip, knee, ankle],
    first: shoulder,
    vertex: elbow,
    last: wrist,
  );
}

GuideFigure _seatedCurlFigure(double progress) {
  final p = progress.clamp(0.0, 1.0);
  double between(double top, double bottom) => top + (bottom - top) * p;

  // Sitting on the end of a bench, thighs level, shins upright, feet flat.
  // Only the forearm moves, the same rep the standing curl draws.
  const hip = Offset(0.40, 0.68);
  final knee = _reach(hip, _thigh, 90);
  final ankle = _reach(knee, _shin, 180);
  final heel = ankle + const Offset(-0.035, 0.03);
  final toes = ankle + const Offset(0.10, 0.03);
  final shoulder = _reach(hip, _torso, 2);
  final head = _reach(shoulder, _neck, 2);

  const upperArmHeading = 174.0;
  final elbowAngle = between(170, 40);
  final elbow = _reach(shoulder, _upperArm, upperArmHeading);
  final wrist = _reach(elbow, _forearm, upperArmHeading - (180 - elbowAngle));

  const seat = 0.71;
  const floor = 0.957;
  return GuideFigure(
    head: head,
    headRadius: _headRadius,
    bones: [
      (shoulder, hip),
      (hip, knee),
      (knee, ankle),
      (ankle, heel),
      (ankle, toes),
    ],
    joints: [hip, knee, ankle],
    first: shoulder,
    vertex: elbow,
    last: wrist,
    props: const [
      (Offset(0.24, seat), Offset(0.54, seat)),
      (Offset(0.27, seat), Offset(0.27, floor)),
      (Offset(0.51, seat), Offset(0.51, floor)),
    ],
  );
}

GuideFigure _pushUpFigure(double progress) {
  final p = progress.clamp(0.0, 1.0);
  double between(double top, double bottom) => top + (bottom - top) * p;

  // Hands and feet stay on the floor; the straight body pivots on the
  // ankles as the elbows bend. Head to the right.
  const ankle = Offset(0.07, 0.905);
  const toes = Offset(0.10, 0.945);
  const wrist = Offset(0.766, 0.93);
  const fingers = Offset(0.816, 0.945);
  const body = _shin + _thigh + _torso;

  // Arms near lockout down to past a right angle: the algorithm counts from
  // 155 and gives full marks under 95.
  final elbowAngle = between(172, 80);
  final shoulder = _bend(
    ankle,
    wrist,
    body,
    _span(_upperArm, _forearm, elbowAngle),
    const Offset(0, -1),
  );
  // Elbows travel back towards the feet, not out to the side.
  final elbow =
      _bend(shoulder, wrist, _upperArm, _forearm, const Offset(-1, 0));

  final along = (shoulder - ankle) / body;
  final knee = ankle + along * _shin;
  final hip = ankle + along * (_shin + _thigh);
  final head = _reach(shoulder, _neck, _heading(along) - 15);

  return GuideFigure(
    head: head,
    headRadius: _headRadius,
    bones: [
      (ankle, toes),
      (ankle, knee),
      (knee, hip),
      (hip, shoulder),
      (wrist, fingers),
    ],
    joints: [ankle, knee, hip],
    first: shoulder,
    vertex: elbow,
    last: wrist,
  );
}

GuideFigure _legRaiseFigure(double progress) =>
    _lyingLegsFigure(progress, tuckKnees: false);

GuideFigure _lyingKneeTuckFigure(double progress) =>
    _lyingLegsFigure(progress, tuckKnees: true);

GuideFigure _lyingLegsFigure(double progress, {required bool tuckKnees}) {
  final p = progress.clamp(0.0, 1.0);
  double between(double top, double bottom) => top + (bottom - top) * p;

  // Lying on the back, head to the left, arms flat beside the body. Only the
  // legs move: straight up to upright, or the knees pulled in to the chest
  // with the shins level.
  const shoulder = Offset(0.20, 0.90);
  const hip = Offset(0.475, 0.90);
  final head = _reach(shoulder, _neck, 276);
  final elbow = _reach(shoulder, _upperArm, 96);
  final wrist = _reach(elbow, _forearm, 94);

  // The heels start hovering just off the floor: 178 at the hip (a rep
  // starts from 155, or 150 for the knee raise), and the angle opens
  // upwards, the side the number is drawn on. Upright thighs are 90 to 95,
  // well under the 105 that scores 100.
  final thighHeading = tuckKnees ? between(88, 5) : between(88, 0);
  final shinHeading = tuckKnees ? between(88, 95) : thighHeading;
  final knee = _reach(hip, _thigh, thighHeading);
  final ankle = _reach(knee, _shin, shinHeading);
  final toes = _reach(ankle, 0.07, shinHeading - 75);

  return GuideFigure(
    head: head,
    headRadius: _headRadius,
    bones: [
      (shoulder, elbow),
      (elbow, wrist),
      (knee, ankle),
      (ankle, toes),
    ],
    joints: [elbow, wrist, ankle],
    first: shoulder,
    vertex: hip,
    last: knee,
  );
}

GuideFigure _kneeRaiseFigure(double progress) =>
    _hangingFigure(progress, straightLegs: false);

GuideFigure _hangingLegRaiseFigure(double progress) =>
    _hangingFigure(progress, straightLegs: true);

GuideFigure _hangingFigure(double progress, {required bool straightLegs}) {
  final p = progress.clamp(0.0, 1.0);
  double between(double top, double bottom) => top + (bottom - top) * p;

  // Hanging from the bar, facing right. Hands and shoulders stay put; the
  // pelvis tucks forward as the legs come up.
  const shoulder = Offset(0.47, 0.35);
  final elbow = _reach(shoulder, _upperArm, 10);
  final wrist = _reach(elbow, _forearm, 6);

  final tuck = between(2, 12);
  final hip = _reach(shoulder, _torso, 180 - tuck);
  final head = _reach(shoulder, _neck, -tuck * 0.5);
  // 177 at the hip hanging (the algorithm counts from 150 or 155) to 92
  // with the knees above the hips, or 97 with straight legs just past level
  // (full marks under 105 for both).
  final thighHeading = straightLegs ? between(175, 85) : between(175, 80);
  final knee = _reach(hip, _thigh, thighHeading);
  final shinHeading = straightLegs ? thighHeading : between(178, 185);
  final ankle = _reach(knee, _shin, shinHeading);
  final toes = _reach(ankle, 0.07, shinHeading - 30);

  return GuideFigure(
    head: head,
    headRadius: _headRadius,
    bones: [
      (shoulder, elbow),
      (elbow, wrist),
      (knee, ankle),
      (ankle, toes),
    ],
    joints: [elbow, wrist, ankle],
    first: shoulder,
    vertex: hip,
    last: knee,
  );
}

GuideFigure _sitUpFigure(double progress) {
  final p = progress.clamp(0.0, 1.0);
  double between(double top, double bottom) => top + (bottom - top) * p;

  // Knees up, feet flat: the legs never move and the torso swings up about
  // the hip. Head to the left.
  const hip = Offset(0.45, 0.90);
  final knee = _reach(hip, _thigh, 45);
  final ankle = _reach(knee, _shin, 140);
  final heel = ankle + const Offset(-0.035, 0.03);
  final toes = ankle + const Offset(0.10, 0.03);

  // Flat on the back is 135 at the hip (the algorithm counts from 110);
  // sitting up to nearly upright is 55 (full marks under 65).
  final torsoHeading = between(270, 350);
  final shoulder = _reach(hip, _torso, torsoHeading);
  final head = _reach(shoulder, _neck, torsoHeading + 6);
  // Arms reach along the thighs.
  final armHeading = between(84, 100);
  final elbow = _reach(shoulder, _upperArm, armHeading);
  final wrist = _reach(elbow, _forearm, armHeading);

  return GuideFigure(
    head: head,
    headRadius: _headRadius,
    bones: [
      (shoulder, elbow),
      (elbow, wrist),
      (knee, ankle),
      (ankle, heel),
      (ankle, toes),
    ],
    joints: [elbow, wrist, ankle],
    first: shoulder,
    vertex: hip,
    last: knee,
  );
}
