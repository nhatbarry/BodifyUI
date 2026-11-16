import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_strings.dart';
import 'setup_guide.dart';

/// The measured joint, in the green the rep counter uses: this is the part
/// that scores.
const _kMeasuredColor = Color(0xFF27AE60);

/// The rest of the figure, in the purple the live skeleton is drawn in, so
/// the guide looks like what will be traced over the user a moment later.
const _kBodyColor = Color(0xFF9B8CFF);

/// How long one squat-and-stand of the figure takes.
const _kLoop = Duration(milliseconds: 3200);

/// Where in a loop of the animation the figure is: 0 at the top of the
/// movement, 1 at the bottom, for [loop] running 0 to 1.
///
/// A pause at each end, and eased in between. Without the pauses the figure
/// never rests on the two positions worth looking at - the angle fully open
/// and fully closed - and the eye has nothing to read the number against.
/// It starts and ends at the top, so the loop has no seam.
double guideProgress(double loop) {
  const startDown = 0.12;
  const bottom = 0.47;
  const startUp = 0.60;
  const top = 0.95;

  double eased(double t) => Curves.easeInOut.transform(t.clamp(0.0, 1.0));

  if (loop < startDown || loop >= top) return 0;
  if (loop < bottom) return eased((loop - startDown) / (bottom - startDown));
  if (loop < startUp) return 1;
  return 1 - eased((loop - startUp) / (top - startUp));
}

/// The point in the loop where the figure is held at the bottom.
const double _kBottomOfLoop = 0.5;

/// The tallest a frame is drawn, which is what a standing figure gets.
const double _kFrameHeight = 250;

/// The widest a frame is drawn: what fits beside the overlay's padding on a
/// 360-wide phone without scaling the whole group down.
const double _kFrameWidth = 290;

/// The size the figure's frame is drawn at, from the shape of what [guide]
/// shows: full height for somebody standing (215 x 250 for the squat), full
/// width for somebody lying down.
@visibleForTesting
Size guideFrameSize(SetupGuide guide) {
  final aspect = guide.aspectRatio;
  if (aspect * _kFrameHeight <= _kFrameWidth) {
    return Size(aspect * _kFrameHeight, _kFrameHeight);
  }
  return Size(_kFrameWidth, _kFrameWidth / aspect);
}

/// "Put the camera where it sees this" - shown over the live preview when the
/// camera screen opens, until the user taps anywhere.
///
/// A scrim rather than a card: the preview stays visible underneath, so the
/// user can already see what the camera sees while reading where to put it.
/// The figure is drawn, not a bundled clip, which is what keeps it
/// transparent and sharp at any size - and lets the same painter serve every
/// exercise from a handful of joint angles.
class CameraSetupGuideOverlay extends StatefulWidget {
  const CameraSetupGuideOverlay({
    super.key,
    required this.guide,
    required this.hintKey,
    required this.onDismiss,
  });

  final SetupGuide guide;

  /// The exercise's own sentence about where the phone goes, shown under the
  /// figure - the same one the camera screen shows when nobody is in frame.
  final String hintKey;

  final VoidCallback onDismiss;

  @override
  State<CameraSetupGuideOverlay> createState() =>
      _CameraSetupGuideOverlayState();
}

class _CameraSetupGuideOverlayState extends State<CameraSetupGuideOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop =
      AnimationController(vsync: this, duration: _kLoop);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A device that asks for reduced motion gets the one frame that says the
    // most: the bottom of the movement, with the angle closed.
    if (MediaQuery.of(context).disableAnimations) {
      _loop.stop();
      _loop.value = _kBottomOfLoop;
    } else if (!_loop.isAnimating) {
      _loop.repeat();
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = DefaultTextStyle.of(context).style;

    return SizedBox.expand(
      child: Semantics(
        button: true,
        label: tr('msg_ai_guide_skip'),
        child: GestureDetector(
          // Opaque: every point of the overlay takes the tap, whatever is or
          // is not drawn under the finger.
          behavior: HitTestBehavior.opaque,
          onTap: widget.onDismiss,
          child: ColoredBox(
            // Dark enough that the counters and the room behind stop
            // competing with the sentence, light enough to still see
            // yourself moving into frame.
            color: Colors.black.withValues(alpha: 0.70),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
              // One group in the middle of the screen, below the counters
              // and above the finish button, rather than text pinned to the
              // edges where it would sit on top of both.
              //
              // When it does not fit - large text on a small phone, or a
              // phone on its side - the whole group is scaled down together.
              // Letting the figure alone give way was tried first, and at
              // 200% text it shrank to nothing: the sentences survived and
              // the one thing the guide exists to show did not.
              child: LayoutBuilder(
                builder: (context, constraints) => Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: constraints.maxWidth,
                      child: _buildGroup(base),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGroup(TextStyle base) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          tr('msg_ai_guide_title'),
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 17,
            height: 1.3,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 18),
        SizedBox.fromSize(
          key: const ValueKey('setup-guide-frame'),
          size: guideFrameSize(widget.guide),
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _GuidePainter(
                guide: widget.guide,
                loop: _loop,
                labelStyle: base,
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          tr(widget.hintKey),
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 13,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 24),
        // A pill, so it reads as the thing to do rather than as
        // one more line of instructions - and has a background of
        // its own over whatever the camera is pointed at.
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.10),
            border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            tr('msg_ai_guide_skip'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

/// Draws the figure inside a viewfinder frame.
///
/// Repaints from the animation, not from a rebuild: nothing around the
/// figure changes while it moves.
class _GuidePainter extends CustomPainter {
  _GuidePainter({
    required this.guide,
    required this.loop,
    required this.labelStyle,
  }) : super(repaint: loop);

  final SetupGuide guide;
  final Animation<double> loop;
  final TextStyle labelStyle;

  /// The angle label last laid out. The number only changes every few
  /// frames, and laying text out sixty times a second for the same string
  /// is work for nothing.
  String? _labelText;
  TextPainter? _label;

  @override
  void paint(Canvas canvas, Size size) {
    // Nothing to draw into, and every length below would be a division by
    // zero on its way to a NaN offset.
    if (size.width < 1 || size.height < 1) return;

    final figure = guide.figureAt(guideProgress(loop.value));

    // The guide's viewport fills the box, which was sized to its shape (see
    // guideFrameSize). Every length below is in figure units times [unit],
    // so a figure is drawn with the same weight of line whatever its frame.
    final viewport = guide.viewport;
    final unit = size.width / viewport.width;
    Offset at(Offset p) => (p - viewport.topLeft) * unit;

    _paintViewfinder(canvas, size);

    final floorY = guide.floorY;
    if (floorY != null) {
      // A lying figure takes the whole width; the floor runs under all of it.
      final inset = guide.aspectRatio > 1 ? 0.03 : 0.10;
      final y = (floorY - viewport.top) * unit;
      canvas.drawLine(
        Offset(size.width * inset, y),
        Offset(size.width * (1 - inset), y),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.28)
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
    }
    final barY = guide.barY;
    if (barY != null) {
      // Brighter and heavier than a floor: it is something to hold.
      final y = (barY - viewport.top) * unit;
      canvas.drawLine(
        Offset(size.width * 0.15, y),
        Offset(size.width * 0.85, y),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.6)
          ..strokeWidth = unit * 0.022
          ..strokeCap = StrokeCap.round,
      );
    }

    // Furniture, faint like the floor: it says "sit here", nothing more.
    if (figure.props.isNotEmpty) {
      final prop = Paint()
        ..color = Colors.white.withValues(alpha: 0.4)
        ..strokeWidth = unit * 0.014
        ..strokeCap = StrokeCap.round;
      for (final (from, to) in figure.props) {
        canvas.drawLine(at(from), at(to), prop);
      }
    }

    final body = Paint()
      ..color = _kBodyColor
      ..strokeWidth = unit * 0.024
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (final (from, to) in figure.bones) {
      canvas.drawLine(at(from), at(to), body);
    }
    canvas.drawCircle(at(figure.head), figure.headRadius * unit, body);

    final first = at(figure.first);
    final vertex = at(figure.vertex);
    final last = at(figure.last);

    // The angle itself, as a wedge between the two limbs. Drawn before the
    // limbs so they sit on top of its edges.
    final startAngle = (first - vertex).direction;
    var sweep = (last - vertex).direction - startAngle;
    if (sweep > math.pi) sweep -= 2 * math.pi;
    if (sweep < -math.pi) sweep += 2 * math.pi;
    final wedge = Rect.fromCircle(center: vertex, radius: unit * 0.085);
    canvas.drawArc(
      wedge,
      startAngle,
      sweep,
      true,
      Paint()..color = _kMeasuredColor.withValues(alpha: 0.32),
    );
    canvas.drawArc(
      wedge,
      startAngle,
      sweep,
      false,
      Paint()
        ..color = _kMeasuredColor
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke,
    );

    final measured = Paint()
      ..color = _kMeasuredColor
      ..strokeWidth = unit * 0.030
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(first, vertex, measured);
    canvas.drawLine(vertex, last, measured);

    final dot = Paint()..color = Colors.white.withValues(alpha: 0.92);
    for (final joint in figure.joints) {
      canvas.drawCircle(at(joint), unit * 0.016, dot);
    }
    final ring = Paint()
      ..color = _kMeasuredColor
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    for (final joint in [first, vertex, last]) {
      canvas.drawCircle(joint, unit * 0.022, dot);
      canvas.drawCircle(joint, unit * 0.022, ring);
    }

    _paintAngle(canvas, figure, first, vertex, last, unit);
  }

  /// Four corner brackets - "this is what should be in the picture" without
  /// boxing the figure in.
  void _paintViewfinder(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.75)
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final arm = size.width * 0.13;
    const radius = 12.0;
    const inset = 1.5;

    for (final (flipX, flipY) in [
      (false, false),
      (true, false),
      (false, true),
      (true, true),
    ]) {
      final x = flipX ? size.width - inset : inset;
      final y = flipY ? size.height - inset : inset;
      final sx = flipX ? -1.0 : 1.0;
      final sy = flipY ? -1.0 : 1.0;
      canvas.drawPath(
        Path()
          ..moveTo(x, y + sy * arm)
          ..lineTo(x, y + sy * radius)
          ..quadraticBezierTo(x, y, x + sx * radius, y)
          ..lineTo(x + sx * arm, y),
        paint,
      );
    }
  }

  /// The number, set inside the angle it describes.
  void _paintAngle(
    Canvas canvas,
    GuideFigure figure,
    Offset first,
    Offset vertex,
    Offset last,
    double unit,
  ) {
    // To the nearest five: a figure changing every frame is a blur, and the
    // point is "the camera reads this angle", not the angle to a degree.
    final text = '${(figure.angle / 5).round() * 5}°';
    if (text != _labelText) {
      _labelText = text;
      _label = TextPainter(
        text: TextSpan(
          text: text,
          style: labelStyle.copyWith(
            color: Colors.white,
            fontSize: unit * 0.062,
            fontWeight: FontWeight.w700,
            decoration: TextDecoration.none,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
    }
    final label = _label!;

    // Along the line that halves the angle, far enough out to clear the
    // wedge. With the limb nearly straight the two directions all but cancel
    // and the bisector is whatever is left of them - still the open side.
    // A guide can name the direction instead (see SetupGuide.labelDirection).
    final a = first - vertex;
    final b = last - vertex;
    var bisector = guide.labelDirection ?? a / a.distance + b / b.distance;
    if (bisector.distance < 0.02) {
      bisector = Offset(-(b.dy - a.dy), b.dx - a.dx);
    }
    final centre = vertex + bisector / bisector.distance * (unit * 0.165);
    label.paint(
      canvas,
      centre - Offset(label.width / 2, label.height / 2),
    );
  }

  @override
  bool shouldRepaint(_GuidePainter old) =>
      old.guide != guide || old.loop != loop || old.labelStyle != labelStyle;
}
