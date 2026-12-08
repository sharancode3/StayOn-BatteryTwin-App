import 'package:flutter/material.dart';

import '../theme/stay_on_tokens.dart';

/// Tactile isometric battery capsule & stepped mission route illustration.
///
/// When given live telemetry (`socPct`, `isFreshLive`), smoothly animates the
/// inner charge fill over `220 ms` strictly when a fresh live battery
/// percentage changes, snapping instantaneously when unchanged, stale,
/// simulated, unavailable, or under reduced motion.
///
/// Always wrapped in [ExcludeSemantics] so screen readers announce the card's
/// meaningful text rather than decorative geometry.
class IsometricMissionHero extends StatefulWidget {
  const IsometricMissionHero({
    super.key,
    this.width = 92,
    this.height = 84,
    this.socPct,
    this.isFreshLive = false,
    this.isCharging = false,
    this.isSimulated = false,
  });

  final double width;
  final double height;
  final int? socPct;
  final bool isFreshLive;
  final bool isCharging;
  final bool isSimulated;

  @override
  State<IsometricMissionHero> createState() => _IsometricMissionHeroState();
}

class _IsometricMissionHeroState extends State<IsometricMissionHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late double _fromFraction;
  late double _toFraction;

  static double _fractionForSoc(int? socPct) {
    if (socPct == null) return 0.35;
    return (socPct.clamp(4, 100)) / 100.0;
  }

  @override
  void initState() {
    super.initState();
    _fromFraction = _fractionForSoc(widget.socPct);
    _toFraction = _fromFraction;
    _controller = AnimationController(
      vsync: this,
      duration: StayOnTokens.durationStandard,
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(covariant IsometricMissionHero oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextFraction = _fractionForSoc(widget.socPct);
    final bool socChanged =
        widget.socPct != oldWidget.socPct &&
        widget.socPct != null &&
        oldWidget.socPct != null;
    final bool canAnimate =
        socChanged &&
        widget.isFreshLive &&
        !StayOnTokens.shouldReduceMotion(context);

    if (!canAnimate) {
      _fromFraction = nextFraction;
      _toFraction = nextFraction;
      _controller.value = 1.0;
      return;
    }

    _fromFraction = _currentFraction;
    _toFraction = nextFraction;
    _controller.duration = StayOnTokens.durationStandard;
    _controller.forward(from: 0.0);
  }

  double get _currentFraction {
    final t = StayOnTokens.curveEmphasized.transform(_controller.value);
    return _fromFraction + (_toFraction - _fromFraction) * t;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ExcludeSemantics(
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return CustomPaint(
              painter: _IsometricMissionPainter(
                palette: palette,
                fillFraction: _currentFraction,
                hasAvailableSoc: widget.socPct != null,
                isLowBattery: widget.socPct != null && widget.socPct! <= 20,
                isCharging: widget.isCharging,
                isSimulated: widget.isSimulated,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _IsometricMissionPainter extends CustomPainter {
  const _IsometricMissionPainter({
    required this.palette,
    required this.fillFraction,
    required this.hasAvailableSoc,
    required this.isLowBattery,
    required this.isCharging,
    required this.isSimulated,
  });

  final StayOnPalette palette;
  final double fillFraction;
  final bool hasAvailableSoc;
  final bool isLowBattery;
  final bool isCharging;
  final bool isSimulated;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = palette.borderStrong
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;

    // Subtle platform shadow plate
    final shadowPlate = RRect.fromRectAndRadius(
      Rect.fromLTWH(8, size.height * 0.62, size.width - 14, 18),
      const Radius.circular(8),
    );
    canvas.drawRRect(shadowPlate, Paint()..color = palette.violetTint);
    canvas.drawRRect(shadowPlate, stroke);

    // Isometric-styled battery body (left)
    final bodyRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(12, 18, 28, 44),
      const Radius.circular(7),
    );
    final capRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(20, 12, 12, 6),
      const Radius.circular(3),
    );

    // Hard offset shadow behind battery
    canvas.drawRRect(
      bodyRect.shift(const Offset(3, 3)),
      Paint()..color = palette.shadowStrong,
    );
    canvas.drawRRect(bodyRect, Paint()..color = palette.cardSurface);

    // Inner fill clipped proportionally to live SOC
    final Color fillColor;
    if (!hasAvailableSoc) {
      fillColor = palette.surfaceMuted;
    } else if (isSimulated) {
      fillColor = palette.berryAlert;
    } else if (isCharging) {
      fillColor = palette.violetAccent;
    } else if (isLowBattery) {
      fillColor = palette.amberCaution;
    } else {
      fillColor = palette.emeraldSafe;
    }

    const double innerHeight = 36.0;
    final double clampedFill = (innerHeight * fillFraction).clamp(
      4.0,
      innerHeight,
    );
    final double fillTop = 58.0 - clampedFill;
    final fillBand = RRect.fromRectAndRadius(
      Rect.fromLTWH(16, fillTop, 20, clampedFill),
      const Radius.circular(4),
    );
    canvas.drawRRect(fillBand, Paint()..color = fillColor);

    canvas.drawRRect(bodyRect, stroke);
    canvas.drawRRect(
      capRect,
      Paint()..color = isCharging ? palette.violetAccent : palette.amberCaution,
    );
    canvas.drawRRect(capRect, stroke);

    // Stepped path linking battery to destination node
    final routePath = Path()
      ..moveTo(40, 46)
      ..lineTo(54, 46)
      ..lineTo(54, 30)
      ..lineTo(72, 30);
    canvas.drawPath(
      routePath,
      Paint()
        ..color = palette.violetAccent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // Intermediate waypoint dot
    const waypointCenter = Offset(54, 46);
    canvas.drawCircle(waypointCenter, 5, Paint()..color = palette.amberCaution);
    canvas.drawCircle(waypointCenter, 5, stroke);

    // Destination node circle
    const goalCenter = Offset(72, 30);
    canvas.drawCircle(
      goalCenter + const Offset(2, 2),
      9,
      Paint()..color = palette.shadowStrong,
    );
    canvas.drawCircle(goalCenter, 9, Paint()..color = palette.primaryActionBg);
    canvas.drawCircle(goalCenter, 9, stroke);
    canvas.drawCircle(
      goalCenter,
      3.5,
      Paint()..color = palette.onPrimaryAction,
    );
  }

  @override
  bool shouldRepaint(covariant _IsometricMissionPainter oldDelegate) =>
      oldDelegate.palette != palette ||
      oldDelegate.fillFraction != fillFraction ||
      oldDelegate.hasAvailableSoc != hasAvailableSoc ||
      oldDelegate.isLowBattery != isLowBattery ||
      oldDelegate.isCharging != isCharging ||
      oldDelegate.isSimulated != isSimulated;
}
