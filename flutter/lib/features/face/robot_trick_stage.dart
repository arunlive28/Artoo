import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../themes/app_themes.dart';
import 'robot_head_types.dart';
import 'robot_head_widget.dart';

enum RobotTrick {
  none('Classic', Icons.face_retouching_natural),
  dance('Dance', Icons.music_note_rounded),
  meditate('Meditate', Icons.self_improvement_rounded),
  cute('Cuteness', Icons.favorite_rounded),
  flowers('Flower Shower', Icons.local_florist_rounded),
  exercise('Exercise', Icons.fitness_center_rounded),
  pet('Pet Tricks', Icons.pets_rounded);

  final String label;
  final IconData icon;
  const RobotTrick(this.label, this.icon);
}

class RobotTrickStage extends StatefulWidget {
  final RobotFaceState state;
  final RobotHeadShape shape;
  final double headSize;
  final bool antenna;
  final bool floorShadow;
  final RobotTrick trick;
  final VoidCallback? onPoke;
  final VoidCallback? onDoubleTap;

  const RobotTrickStage({
    super.key,
    required this.state,
    required this.shape,
    required this.headSize,
    required this.antenna,
    required this.floorShadow,
    required this.trick,
    this.onPoke,
    this.onDoubleTap,
  });

  @override
  State<RobotTrickStage> createState() => _RobotTrickStageState();
}

class _RobotTrickStageState extends State<RobotTrickStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final head = widget.headSize;
    final trick = widget.trick;

    final stageW = trick == RobotTrick.none ? head : head * 1.72;
    final stageH = trick == RobotTrick.none ? head : head * 1.42;

    if (trick == RobotTrick.none) {
      return Listener(
        onPointerDown: (_) => widget.onPoke?.call(),
        child: RobotHeadWidget(
          state: widget.state,
          shape: widget.shape,
          size: head,
          antenna: widget.antenna,
          floorShadow: widget.floorShadow,
          onDoubleTap: widget.onDoubleTap,
        ),
      );
    }

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        final t = _ctrl.value * math.pi * 2 * 6;
        final motion = _computeHeadMotion(trick, t, head);

        return SizedBox(
          width: stageW,
          height: stageH,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Back atmospheric layer: aura rings, disco floor, pulse ring.
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _TrickFxPainter(
                      trick: trick,
                      phase: t,
                      headSize: head,
                      palette: p,
                      isBackLayer: true,
                    ),
                  ),
                ),
              ),
              // Live RobotHeadWidget centered with trick choreography.
              Transform.translate(
                offset: Offset(motion.dx, motion.dy),
                child: Transform.rotate(
                  angle: motion.angle,
                  child: Transform.scale(
                    scale: motion.scale,
                    child: Listener(
                      onPointerDown: (_) => widget.onPoke?.call(),
                      child: child,
                    ),
                  ),
                ),
              ),
              // Front FX layer: blush, hearts, notes, blossoms, dumbbells,
              // sweat drops, and pet sparkles.
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _TrickFxPainter(
                      trick: trick,
                      phase: t,
                      headSize: head,
                      palette: p,
                      isBackLayer: false,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
      child: RobotHeadWidget(
        state: trick == RobotTrick.meditate
            ? RobotFaceState.sleeping
            : trick == RobotTrick.cute
                ? RobotFaceState.happy
                : widget.state,
        shape: widget.shape,
        size: head * 0.96,
        antenna: widget.antenna,
        floorShadow: widget.floorShadow && trick != RobotTrick.meditate,
        onDoubleTap: widget.onDoubleTap,
      ),
    );
  }
}

class _HeadMotion {
  final double dx;
  final double dy;
  final double angle;
  final double scale;

  const _HeadMotion(this.dx, this.dy, this.angle, this.scale);
}

_HeadMotion _computeHeadMotion(RobotTrick trick, double t, double head) {
  switch (trick) {
    case RobotTrick.dance:
      final bounce = -math.sin(t * 2).abs() * head * 0.085;
      final sway = math.sin(t) * head * 0.065;
      final tilt = math.sin(t) * 0.16;
      return _HeadMotion(sway, bounce, tilt, 1.0);
    case RobotTrick.meditate:
      final hover = math.sin(t * 0.55) * head * 0.065;
      return _HeadMotion(0, hover, 0, 1.0);
    case RobotTrick.cute:
      final tilt = math.sin(t * 0.9) * 0.12;
      final breathe = 1.0 + math.sin(t * 1.4) * 0.032;
      final bob = math.sin(t * 1.4) * head * 0.018;
      return _HeadMotion(0, bob, tilt, breathe);
    case RobotTrick.flowers:
      final hop = -math.sin(t * 1.25).abs() * head * 0.055;
      final tilt = math.sin(t * 0.8) * 0.08;
      return _HeadMotion(0, hop, tilt, 1.0);
    case RobotTrick.exercise:
      final jack = math.sin(t * 2.2) * 0.5 + 0.5;
      final jump = -jack * head * 0.11;
      final squash = 1.0 + (jack - 0.5) * 0.06;
      return _HeadMotion(0, jump, math.sin(t * 2.2) * 0.05, squash);
    case RobotTrick.pet:
      final cycle = (t * 0.25) % (math.pi * 2);
      final hop = cycle > math.pi && cycle < math.pi * 1.65
          ? -math.sin(t * 3).abs() * head * 0.11
          : -math.sin(t * 1.1).abs() * head * 0.03;
      final tilt = cycle > math.pi * 1.65
          ? math.sin(t * 2.8) * 0.24
          : math.sin(t * 1.3) * 0.11;
      return _HeadMotion(math.sin(t * 0.8) * head * 0.035, hop, tilt, 1.0);
    case RobotTrick.none:
      return const _HeadMotion(0, 0, 0, 1.0);
  }
}

class _TrickFxPainter extends CustomPainter {
  final RobotTrick trick;
  final double phase;
  final double headSize;
  final AppPalette palette;
  final bool isBackLayer;

  const _TrickFxPainter({
    required this.trick,
    required this.phase,
    required this.headSize,
    required this.palette,
    required this.isBackLayer,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final h = headSize;
    final motion = _computeHeadMotion(trick, phase, h);
    final t = phase;
    final accentA = palette.accentA;
    final accentB = palette.accentB;
    final floorY = cy + h * 0.44;

    if (isBackLayer) {
      if (trick == RobotTrick.meditate) {
        _drawAuraRings(canvas, Offset(cx, cy), h, t, accentA, accentB);
        // Calm floating shadow underneath.
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(cx, floorY + h * 0.04),
            width: h * 0.72 - motion.dy * 0.8,
            height: h * 0.10,
          ),
          Paint()
            ..color = Colors.black.withValues(alpha: 0.22)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
        );
      } else if (trick == RobotTrick.dance) {
        _drawDiscoFloor(canvas, Offset(cx, floorY), h, t, accentA, accentB);
      } else if (trick == RobotTrick.exercise) {
        _drawPulseRing(canvas, Offset(cx, floorY), h, t, accentB);
      }
      return;
    }

    // Front FX overlays only (no body/limbs).
    switch (trick) {
      case RobotTrick.dance:
        _drawMusicNotes(canvas, size, h, t, accentA, accentB);
        break;
      case RobotTrick.meditate:
        _drawCalmParticles(canvas, size, h, t, accentA, accentB);
        break;
      case RobotTrick.cute:
        _drawBlushAndHearts(
          canvas,
          Offset(cx + motion.dx, cy + motion.dy),
          size,
          h,
          t,
        );
        break;
      case RobotTrick.flowers:
        _drawFlowerShower(canvas, size, h, t, accentA, accentB);
        break;
      case RobotTrick.exercise:
        _drawFloatingDumbbellsAndSweat(
          canvas,
          Offset(cx + motion.dx, cy + motion.dy),
          h,
          t,
          accentA,
        );
        break;
      case RobotTrick.pet:
        _drawPetSparkles(canvas, size, h, t, accentA);
        break;
      case RobotTrick.none:
        break;
    }
  }

  void _drawAuraRings(
    Canvas canvas,
    Offset center,
    double h,
    double t,
    Color a,
    Color b,
  ) {
    for (int i = 0; i < 3; i++) {
      final p = (t * 0.22 + i / 3.0) % 1.0;
      final radius = h * (0.44 + p * 0.44);
      final alpha = (1.0 - p) * 0.36;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = (i.isEven ? a : b).withValues(alpha: alpha),
      );
    }
  }

  void _drawDiscoFloor(
    Canvas canvas,
    Offset center,
    double h,
    double t,
    Color a,
    Color b,
  ) {
    final c = Color.lerp(a, b, math.sin(t * 2) * 0.5 + 0.5)!;
    canvas.drawOval(
      Rect.fromCenter(center: center, width: h * 1.15, height: h * 0.20),
      Paint()
        ..color = c.withValues(alpha: 0.34)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
  }

  void _drawPulseRing(
    Canvas canvas,
    Offset center,
    double h,
    double t,
    Color b,
  ) {
    final p = (t * 0.65) % 1.0;
    canvas.drawOval(
      Rect.fromCenter(
        center: center,
        width: h * (0.65 + p * 0.65),
        height: h * (0.10 + p * 0.12),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = b.withValues(alpha: (1.0 - p) * 0.5),
    );
  }

  void _drawMusicNotes(
    Canvas canvas,
    Size size,
    double h,
    double t,
    Color a,
    Color b,
  ) {
    const glyphs = ['♪', '♫', '♪', '♬', '♫'];
    for (int i = 0; i < glyphs.length; i++) {
      final p = (t * 0.26 + i * 0.21) % 1.0;
      final x = size.width * (0.10 + i * 0.20) + math.sin(t * 1.8 + i) * 14;
      final y = size.height * (0.82 - p * 0.72);
      final alpha = math.sin(p * math.pi).clamp(0.0, 1.0);
      final tp = TextPainter(
        text: TextSpan(
          text: glyphs[i],
          style: TextStyle(
            fontSize: h * 0.12,
            fontWeight: FontWeight.w700,
            color: (i.isEven ? a : b).withValues(alpha: alpha * 0.92),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x, y));
    }
  }

  void _drawCalmParticles(
    Canvas canvas,
    Size size,
    double h,
    double t,
    Color a,
    Color b,
  ) {
    for (int i = 0; i < 8; i++) {
      final p = (t * 0.16 + i * 0.13) % 1.0;
      final angle = i * math.pi * 0.25 + t * 0.25;
      final rad = h * (0.52 + math.sin(t * 0.5 + i) * 0.08);
      final x = size.width / 2 + math.cos(angle) * rad;
      final y = size.height / 2 + math.sin(angle) * rad * 0.45 - p * 22;
      final alpha = math.sin(p * math.pi).clamp(0.0, 1.0);
      canvas.drawCircle(
        Offset(x, y),
        h * 0.024,
        Paint()..color = (i.isEven ? a : b).withValues(alpha: alpha * 0.76),
      );
    }
  }

  void _drawBlushAndHearts(
    Canvas canvas,
    Offset headCenter,
    Size size,
    double h,
    double t,
  ) {
    final blushPaint = Paint()
      ..color = const Color(0xFFFF7AA2).withValues(alpha: 0.44)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    canvas.drawOval(
      Rect.fromCenter(
        center: headCenter + Offset(-h * 0.24, h * 0.08),
        width: h * 0.14,
        height: h * 0.075,
      ),
      blushPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: headCenter + Offset(h * 0.24, h * 0.08),
        width: h * 0.14,
        height: h * 0.075,
      ),
      blushPaint,
    );

    const icons = ['♥', '✦', '♥', '♡', '✦', '♥'];
    for (int i = 0; i < icons.length; i++) {
      final p = (t * 0.22 + i * 0.17) % 1.0;
      final x = size.width * (0.12 + i * 0.15) + math.sin(t * 1.5 + i) * 10;
      final y = size.height * (0.78 - p * 0.70);
      final alpha = math.sin(p * math.pi).clamp(0.0, 1.0);
      final color = i.isEven
          ? const Color(0xFFFF6B9D)
          : const Color(0xFFFFD166);
      final tp = TextPainter(
        text: TextSpan(
          text: icons[i],
          style: TextStyle(
            fontSize: h * (i.isEven ? 0.11 : 0.095),
            color: color.withValues(alpha: alpha * 0.92),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x, y));
    }
  }

  void _drawFlowerShower(
    Canvas canvas,
    Size size,
    double h,
    double t,
    Color a,
    Color b,
  ) {
    final paletteColors = [
      const Color(0xFFFFB7C5),
      const Color(0xFFFF8FAB),
      const Color(0xFFFFE5EC),
      const Color(0xFFFFD166),
      a,
      b,
    ];
    for (int i = 0; i < 18; i++) {
      final p = (t * 0.14 + i * 0.193) % 1.0;
      final seed = (i * 73 % 100) / 100.0;
      final x = size.width * (0.05 + seed * 0.90) + math.sin(t * 1.1 + i) * 20;
      final y = -16 + p * (size.height + 32);
      final rot = t * (i.isEven ? 0.9 : -0.8) + i;
      final alpha = (1.0 - (p - 0.85).clamp(0.0, 0.15) / 0.15).clamp(0.0, 1.0);
      final c = paletteColors[i % paletteColors.length]
          .withValues(alpha: alpha * 0.92);

      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rot);
      final r = h * (0.036 + (i % 3) * 0.008);
      if (i % 3 == 0) {
        for (int k = 0; k < 5; k++) {
          final pa = k * math.pi * 2 / 5;
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset(math.cos(pa) * r * 0.72, math.sin(pa) * r * 0.72),
              width: r * 0.95,
              height: r * 0.62,
            ),
            Paint()..color = c,
          );
        }
        canvas.drawCircle(
          Offset.zero,
          r * 0.34,
          Paint()..color = const Color(0xFFFFE066).withValues(alpha: alpha),
        );
      } else {
        canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: r * 1.65, height: r * 0.85),
          Paint()..color = c,
        );
      }
      canvas.restore();
    }
  }

  void _drawFloatingDumbbellsAndSweat(
    Canvas canvas,
    Offset headCenter,
    double h,
    double t,
    Color accent,
  ) {
    final lift = math.sin(t * 2.2) * h * 0.14;
    for (final side in [-1.0, 1.0]) {
      final pos = headCenter + Offset(side * h * 0.56, lift);
      _drawDumbbell(canvas, pos, h * 0.15, accent);
    }

    final p = (t * 0.75) % 1.0;
    for (final side in [-1.0, 1.0]) {
      final origin = headCenter + Offset(side * h * 0.36, -h * 0.14);
      final pos = origin + Offset(side * p * h * 0.14, p * h * 0.16);
      final alpha = (1.0 - p).clamp(0.0, 1.0);
      canvas.drawCircle(
        pos,
        h * 0.028,
        Paint()
          ..color = const Color(0xFF4CC9F0).withValues(alpha: alpha * 0.88),
      );
    }
  }

  void _drawDumbbell(Canvas canvas, Offset pos, double w, Color accent) {
    canvas.drawLine(
      pos + Offset(-w * 0.45, 0),
      pos + Offset(w * 0.45, 0),
      Paint()
        ..color = Colors.blueGrey.shade300
        ..strokeWidth = w * 0.14
        ..strokeCap = StrokeCap.round,
    );
    for (final sign in [-1.0, 1.0]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: pos + Offset(sign * w * 0.44, 0),
            width: w * 0.24,
            height: w * 0.56,
          ),
          Radius.circular(w * 0.09),
        ),
        Paint()..color = accent,
      );
    }
  }

  void _drawPetSparkles(
    Canvas canvas,
    Size size,
    double h,
    double t,
    Color a,
  ) {
    const glyphs = ['★', '✦', '🦴', '★', '✦'];
    for (int i = 0; i < glyphs.length; i++) {
      final p = (t * 0.24 + i * 0.22) % 1.0;
      final x = size.width * (0.10 + i * 0.20) + math.cos(t * 1.4 + i) * 12;
      final y = size.height * (0.76 - p * 0.62);
      final alpha = math.sin(p * math.pi).clamp(0.0, 1.0);
      final tp = TextPainter(
        text: TextSpan(
          text: glyphs[i],
          style: TextStyle(
            fontSize: h * 0.105,
            color: (i.isEven ? a : const Color(0xFFFFD166))
                .withValues(alpha: alpha * 0.92),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x, y));
    }
  }

  @override
  bool shouldRepaint(covariant _TrickFxPainter old) =>
      old.phase != phase ||
      old.trick != trick ||
      old.headSize != headSize ||
      old.isBackLayer != isBackLayer ||
      old.palette != palette;
}
