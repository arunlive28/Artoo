// Ported from fayazara/robot-heads/src/tv/render.ts & RobotHead.tsx (MIT License).
// Copyright (c) 2026 Fayaz Ahmed.

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../themes/app_themes.dart';
import 'robot_head_faces.dart';
import 'robot_head_geometry.dart';
import 'robot_head_light.dart';
import 'robot_head_sim.dart';
import 'robot_head_types.dart';

/// Animated TV-headed robot avatar ported directly from `fayazara/robot-heads`
/// to Flutter's `CustomPainter` (no WebGL / Three.js / WebView).
///
/// Supports three render tiers:
/// - [FaceTier.simple]: flat 2D bezel + crisp LED matrix face
/// - [FaceTier.fx]: adds LED bloom, glitch cross-fade, beacon & springy antenna
/// - [FaceTier.volumetric3d]: full quad-mesh glossy 3D shell, knob ears,
///   ACES studio lighting, recessed glass parallax, back vents, and hop/spin
class RobotHeadWidget extends StatefulWidget {
  final RobotFaceState state;
  final RobotHeadShape shape;
  final FaceTier tier;
  final double size;
  final bool interactive;
  final bool antenna;
  final bool floorShadow;
  final double seed;
  /// Monotonically incremented on streamed token bursts to drive mouth cadence.
  final int speechPulseSeq;
  final VoidCallback? onDoubleTap;

  const RobotHeadWidget({
    super.key,
    this.state = RobotFaceState.idle,
    this.shape = RobotHeadShape.rectangle,
    this.tier = FaceTier.volumetric3d,
    this.size = 132,
    this.interactive = true,
    this.antenna = true,
    this.floorShadow = true,
    this.seed = 0.37,
    this.speechPulseSeq = 0,
    this.onDoubleTap,
  });

  @override
  State<RobotHeadWidget> createState() => _RobotHeadWidgetState();
}

class _RobotHeadWidgetState extends State<RobotHeadWidget>
    with SingleTickerProviderStateMixin {
  late final RobotSim _sim;
  late final Ticker _ticker;
  final ValueNotifier<int> _repaint = ValueNotifier<int>(0);
  Duration _lastElapsed = Duration.zero;
  double _idleAccum = 0.0;

  @override
  void initState() {
    super.initState();
    _sim = RobotSim(seed: widget.seed, state: widget.state);
    _ticker = createTicker((elapsed) {
      final rawDt = _lastElapsed == Duration.zero
          ? 1.0 / 60.0
          : (elapsed - _lastElapsed).inMicroseconds / 1e6;
      _lastElapsed = elapsed;
      final isIdleCalm = widget.state == RobotFaceState.idle &&
          _sim.pointer == null &&
          _sim.switched >= 0.3 &&
          _sim.age >= 0.55 &&
          _sim.pose.lift < 0.002;
      if (isIdleCalm) {
        _idleAccum += rawDt;
        // ~24 fps when idle to reduce GPU/EGL contention on Linux/NVIDIA.
        if (_idleAccum < (1.0 / 24.0)) return;
        final dt = _idleAccum.clamp(0.0, 0.1);
        _idleAccum = 0.0;
        _sim.update(dt);
      } else {
        _idleAccum = 0.0;
        _sim.update(rawDt);
      }
      _repaint.value++;
    })
      ..start();
  }

  @override
  void didUpdateWidget(covariant RobotHeadWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      _sim.setState(widget.state);
      _repaint.value++;
    }
    if (oldWidget.speechPulseSeq != widget.speechPulseSeq) {
      _sim.speechPulse = 1.0;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _updatePointer(Offset localPos) {
    if (!widget.interactive) return;
    final c = widget.size / 2.0;
    _sim.pointer = Offset(localPos.dx - c, localPos.dy - c);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final shellColor = p.isDark
        ? (p.kind == SurfaceKind.folk
            ? Color.lerp(p.surface, const Color(0xFF242220), 0.45)!
            : const Color(0xFF26292E))
        : Color.lerp(p.accentA, const Color(0xFF1E2A4A), 0.35)!;
    final trimColor = p.isDark
        ? (p.kind == SurfaceKind.folk
            ? Color.lerp(const Color(0xFFB8A99A), p.accentB, 0.18)!
            : const Color(0xFF7E8590))
        : Color.lerp(const Color(0xFFCBD5E1), p.accentB, 0.18)!;
    final ledColor = p.isDark
        ? (p.kind == SurfaceKind.folk
            ? Color.lerp(Colors.white, p.accentB, 0.42)!
            : const Color(0xFFD8DEE8))
        : Color.lerp(p.accentB, Colors.white, 0.45)!;

    return MouseRegion(
      cursor: widget.interactive
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onHover: (e) => _updatePointer(e.localPosition),
      onExit: (_) => _sim.pointer = null,
      child: GestureDetector(
        onTap: widget.interactive ? _sim.poke : null,
        onDoubleTap: widget.onDoubleTap,
        child: RepaintBoundary(
          child: SizedBox(
            width: widget.size,
            height: widget.size,
            child: CustomPaint(
              painter: _RobotHeadPainter(
                sim: _sim,
                shape: getHeadShape(widget.shape),
                tier: widget.tier,
                shellColor: shellColor,
                trimColor: trimColor,
                ledColor: ledColor,
                antenna: widget.antenna,
                floorShadow: widget.floorShadow,
                repaint: _repaint,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RobotHeadPainter extends CustomPainter {
  final RobotSim sim;
  final HeadShapeData shape;
  final FaceTier tier;
  final Color shellColor;
  final Color trimColor;
  final Color ledColor;
  final bool antenna;
  final bool floorShadow;
  final Paint _fillPaint = Paint()..style = PaintingStyle.fill;
  final Paint _strokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round;
  final Path _quadPath = Path();
  Float32List _px = Float32List(0);
  Float32List _py = Float32List(0);
  Float32List _pz = Float32List(0);
  final List<(double, int)> _order = <(double, int)>[];

  _RobotHeadPainter({
    required this.sim,
    required this.shape,
    required this.tier,
    required this.shellColor,
    required this.trimColor,
    required this.ledColor,
    required this.antenna,
    required this.floorShadow,
    required Listenable repaint,
  }) : super(repaint: repaint);

  double _smooth(double a, double b, double x) {
    final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
  }

  LedGrid _composeMatrix(RobotHeadShape s) {
    final gh = 2.0 * (shape.hy - HeadConsts.glassInset);
    final gw = 2.0 * (shape.hx - HeadConsts.glassInset);
    final grid = LedGrid(
      (gw / shape.pitch).ceil(),
      (gh / shape.pitch).ceil(),
    );
    composeFace(grid, sim.shown, sim.face);

    // Glitch + cross-fade transition (fx & 3d tiers).
    if (tier != FaceTier.simple && sim.switched < 0.3) {
      final prev = LedGrid(grid.cols, grid.rows);
      composeFace(
        prev,
        sim.previous,
        FaceParams(
          lookX: sim.face.lookX,
          lookY: sim.face.lookY,
          blink: sim.face.blink,
          time: sim.face.time + 10.0,
          side: sim.face.side,
          seed: sim.face.seed,
        ),
      );
      final k = sim.switched / 0.3;
      for (var i = 0; i < grid.v.length; i++) {
        grid.v[i] = grid.v[i] * k + prev.v[i] * (1.0 - k);
      }
      if (sim.switched < 0.13) {
        final seed = (sim.time * 30.0).floor();
        for (var r = 0; r < grid.rows; r++) {
          final shift =
              ((math.sin(seed * 12.9 + r * 78.2) * 0.5 + 0.5) * 3.0).floor() -
                  1;
          if (shift == 0) continue;
          final rowCopy = List<double>.generate(
            grid.cols,
            (c) => grid.v[r * grid.cols + c],
          );
          for (var c = 0; c < grid.cols; c++) {
            final src = (c - shift + grid.cols) % grid.cols;
            grid.v[r * grid.cols + c] = rowCopy[src];
          }
        }
      }
    }

    // Power-on CRT horizontal line reveal.
    if (sim.age < 0.55) {
      final open = _smooth(0.08, 0.5, sim.age) * (grid.rows / 2.0 + 0.5);
      for (var r = 0; r < grid.rows; r++) {
        final d = (r - (grid.rows - 1) / 2.0).abs();
        for (var c = 0; c < grid.cols; c++) {
          final i = r * grid.cols + c;
          if (d > open) {
            grid.v[i] = 0.0;
          } else if (d > open - 1.2) {
            grid.v[i] = math.max(grid.v[i], 0.85 * (1.0 - sim.age / 0.55));
          }
        }
      }
    }
    return grid;
  }

  Color _effectiveLedColor() {
    final nowLight = stateLightFor(sim.shown);
    final nowCol = nowLight.screenOverride ?? ledColor;
    if (sim.switched < 0.3) {
      final prevCol = stateLightFor(sim.previous).screenOverride ?? ledColor;
      return Color.lerp(prevCol, nowCol, (sim.switched / 0.3).clamp(0.0, 1.0))!;
    }
    return nowCol;
  }

  void _drawScreenContents(Canvas canvas, double unit, Color led) {
    final glassPath = shape.buildPath(HeadConsts.glassInset, scale: unit);
    canvas.save();
    canvas.clipPath(glassPath);

    final gh = (shape.hy - HeadConsts.glassInset) * unit;
    final gw = (shape.hx - HeadConsts.glassInset) * unit;
    final rect = Rect.fromLTRB(-gw - 2, -gh - 2, gw + 2, gh + 2);

    // Deep CRT radial background.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, -0.1),
          radius: 0.9,
          colors: [Color(0xFF12161B), Color(0xFF050608)],
        ).createShader(rect),
    );

    final grid = _composeMatrix(shape.name);
    final pitch = shape.pitch * unit;
    final x0 = -(grid.cols * pitch) / 2.0;
    final y0 = -(grid.rows * pitch) / 2.0;
    final cell = pitch * 0.78;
    final off = (pitch - cell) / 2.0;

    // Subtle dark LED grid background (neutral blackish-grey).
    final lensPaint = Paint()
      ..color = Color.lerp(const Color(0xFF22252A), led, 0.08)!
          .withValues(alpha: 0.26);
    for (var r = 0; r < grid.rows; r++) {
      for (var c = 0; c < grid.cols; c++) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x0 + c * pitch + off, y0 + r * pitch + off, cell, cell),
            Radius.circular(cell * 0.18),
          ),
          lensPaint,
        );
      }
    }

    final coreColor = Color.lerp(led, Colors.white, 0.58)!;
    final bleedPaint = Paint();
    final corePaint = Paint();
    for (var r = 0; r < grid.rows; r++) {
      for (var c = 0; c < grid.cols; c++) {
        final v = grid.v[r * grid.cols + c];
        if (v < 0.01) continue;
        final cx = x0 + c * pitch;
        final cy = y0 + r * pitch;
        if (tier != FaceTier.simple) {
          bleedPaint.color = led.withValues(alpha: (v * 0.42).clamp(0.0, 1.0));
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(
                cx - cell * 0.15,
                cy - cell * 0.15,
                pitch + cell * 0.3,
                pitch + cell * 0.3,
              ),
              Radius.circular(pitch * 0.45),
            ),
            bleedPaint,
          );
        }
        corePaint.color = coreColor.withValues(alpha: v.clamp(0.0, 1.0));
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx + off, cy + off, cell, cell),
            Radius.circular(cell * 0.18),
          ),
          corePaint,
        );
      }
    }

    // Glass vignette & subtle top reflection.
    if (tier != FaceTier.simple) {
      final vignette = Paint()
        ..shader = const RadialGradient(
          radius: 0.9,
          colors: [Colors.transparent, Color(0x80000000)],
        ).createShader(rect);
      canvas.drawRect(rect, vignette);

      final sheen = Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.center,
          colors: [Color(0x1CDBEAFE), Color(0x00DBEAFE)],
        ).createShader(rect);
      canvas.drawRect(rect, sheen);
    }

    canvas.restore();
  }

  void _paintSimpleOrFx(Canvas canvas, Size size, Color led) {
    final topReach = antenna && tier == FaceTier.fx ? 0.28 : 0.04;
    final tall = 2.0 * shape.hy + topReach;
    final wide = 2.0 * (shape.earX + 0.09);
    final unit = math.min(size.width * 0.86 / wide, size.height * 0.86 / tall);
    final cx = size.width / 2.0;
    final cy = size.height / 2.0 + topReach * unit * 0.35;

    canvas.save();
    canvas.translate(cx, cy);

    if (tier == FaceTier.fx && antenna) {
      _drawSimpleAntenna(canvas, unit, sim.pose);
    }

    final shellPath = shape.buildPath(0.0, scale: unit);
    canvas.drawPath(
      shellPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(shellColor, Colors.white, 0.22)!,
            shellColor,
            Color.lerp(shellColor, Colors.black, 0.25)!,
          ],
        ).createShader(Rect.fromCenter(
          center: Offset.zero,
          width: shape.hx * 2 * unit,
          height: shape.hy * 2 * unit,
        )),
    );
    canvas.drawPath(
      shellPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, unit * 0.02)
        ..color = Colors.white.withValues(alpha: 0.2),
    );
    canvas.drawPath(
      shape.buildPath(HeadConsts.holeInset, scale: unit),
      Paint()..color = const Color(0xFF060709),
    );

    _drawScreenContents(canvas, unit, led);
    canvas.restore();
  }

  void _drawSimpleAntenna(Canvas canvas, double unit, RobotPose pose) {
    final topY = -shape.hy * unit;
    final len = HeadConsts.stem * unit;
    final tipX = math.sin(pose.antennaX) * len;
    final tipY = topY - math.cos(pose.antennaX) * len;

    canvas.drawLine(
      Offset(0, topY),
      Offset(tipX, tipY),
      Paint()
        ..color = trimColor
        ..strokeWidth = math.max(1.8, unit * 0.025)
        ..strokeCap = StrokeCap.round,
    );

    final spec = stateLightFor(sim.shown);
    final level = spec.pulse(sim.face.time).clamp(0.0, 1.0);
    final r = HeadConsts.ball * unit;
    final ballCenter = Offset(tipX, tipY - r * 0.5);
    if (level > 0.01) {
      canvas.drawCircle(
        ballCenter,
        r * 2.8,
        Paint()
          ..shader = RadialGradient(
            colors: [
              spec.ballColor.withValues(alpha: 0.45 * level),
              spec.ballColor.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromCircle(center: ballCenter, radius: r * 2.8)),
      );
    }
    canvas.drawCircle(
      ballCenter,
      r,
      Paint()
        ..color = Color.lerp(const Color(0xFF9AA3B1), spec.ballColor, level)!,
    );
  }

  void _drawMesh(
    Canvas canvas,
    HeadMesh mesh,
    Float64List rot,
    Offset Function(double, double, double) project,
    double Function(double, double, double) depthOf,
    HeadMaterial mat,
    double unit,
  ) {
    final vCount = mesh.pos.length ~/ 3;
    if (_px.length < vCount) {
      _px = Float32List(vCount);
      _py = Float32List(vCount);
      _pz = Float32List(vCount);
    }
    final px = _px;
    final py = _py;
    final pz = _pz;
    for (var i = 0; i < vCount; i++) {
      final x = mesh.pos[i * 3];
      final y = mesh.pos[i * 3 + 1];
      final z = mesh.pos[i * 3 + 2];
      final pt = project(x, y, z);
      px[i] = pt.dx;
      py[i] = pt.dy;
      pz[i] = depthOf(x, y, z);
    }

    final q = mesh.quads;
    final nn = mesh.normals;
    final qCount = q.length ~/ 4;
    _order.clear();
    for (var k = 0; k < qCount; k++) {
      final nz = rot[6] * nn[k * 3] +
          rot[7] * nn[k * 3 + 1] +
          rot[8] * nn[k * 3 + 2];
      if (nz < -0.03) continue;
      final zSum = pz[q[k * 4]] +
          pz[q[k * 4 + 1]] +
          pz[q[k * 4 + 2]] +
          pz[q[k * 4 + 3]];
      _order.add((zSum, k));
    }
    _order.sort((a, b) => a.$1.compareTo(b.$1));

    _strokePaint.strokeWidth = math.max(0.6, unit / 240.0);
    for (final (_, k) in _order) {
      final w = rotateVec(rot, nn[k * 3], nn[k * 3 + 1], nn[k * 3 + 2]);
      final col = shadeColor(mat, w.x, w.y, w.z);
      _fillPaint.color = col;
      _strokePaint.color = col;
      final i0 = q[k * 4];
      final i1 = q[k * 4 + 1];
      final i2 = q[k * 4 + 2];
      final i3 = q[k * 4 + 3];
      _quadPath
        ..reset()
        ..moveTo(px[i0], py[i0])
        ..lineTo(px[i1], py[i1])
        ..lineTo(px[i2], py[i2])
        ..lineTo(px[i3], py[i3])
        ..close();
      canvas.drawPath(_quadPath, _fillPaint);
      canvas.drawPath(_quadPath, _strokePaint);
    }
  }

  void _paint3D(Canvas canvas, Size size, Color led) {
    final topReach =
        antenna ? 0.028 + HeadConsts.stem + HeadConsts.ball * 1.8 : 0.035;
    final tall = 2.0 * shape.hy + topReach + 0.16;
    final wide = 2.0 * (shape.earX + 0.12);
    final unit = math.min(size.width * 0.9 / wide, size.height * 0.9 / tall);

    final pose = sim.pose;
    final rot = rotationMatrix(pose.yaw, pose.pitch, pose.roll);
    final cx = size.width / 2.0 + pose.x * unit;
    final restY = size.height / 2.0 + (topReach * 0.42) * unit;
    final cy = restY - pose.lift * unit;
    final baseY = cy + shape.hy * unit;

    Offset project(double x, double y, double z) {
      final r = rotateVec(rot, x, y, z);
      return Offset(
        cx + r.x * unit * pose.sx,
        baseY + (cy + r.y * unit - baseY) * pose.sy,
      );
    }

    double depthOf(double x, double y, double z) =>
        rot[6] * x + rot[7] * y + rot[8] * z;

    void applyPlane(double zPlane, bool flipX) {
      final o = project(0, 0, zPlane);
      final ex = project(flipX ? -1.0 : 1.0, 0, zPlane);
      final ey = project(0, 1.0, zPlane);
      final ux = (ex.dx - o.dx) / unit;
      final uy = (ex.dy - o.dy) / unit;
      final vx = (ey.dx - o.dx) / unit;
      final vy = (ey.dy - o.dy) / unit;
      final m = Float64List.fromList([
        ux, uy, 0, 0,
        vx, vy, 0, 0,
        0, 0, 1, 0,
        o.dx, o.dy, 0, 1,
      ]);
      canvas.transform(m);
    }

    // Soft floor shadow shrinking with hop lift.
    if (floorShadow) {
      final up = math.max(0.0, pose.lift);
      final fy = restY + (shape.hy + 0.11) * unit;
      final rx = math.max(4.0, unit * shape.hx * (1.0 - up * 0.9) * pose.sx);
      final alpha = (0.48 * math.max(0.0, 1.0 - up * 1.6)).clamp(0.0, 1.0);
      canvas.save();
      canvas.translate(cx, fy);
      canvas.scale(1.0, 0.17);
      canvas.drawCircle(
        Offset.zero,
        rx,
        Paint()
          ..shader = RadialGradient(
            colors: [
              Colors.black.withValues(alpha: alpha),
              Colors.black.withValues(alpha: alpha * 0.42),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: Offset.zero, radius: rx)),
      );
      canvas.restore();
    }

    final meshes = getHeadMeshes(shape);
    final shellMat = HeadMaterial.fromColor(shellColor);
    final trimMat = HeadMaterial.fromColor(
      trimColor,
      f0: 0.08,
      metal: 0.42,
      shininess: 48,
      rim: 0.55,
    );

    final earLz = depthOf(-shape.earX - 0.05, HeadConsts.earY, 0);
    final earRz = depthOf(shape.earX + 0.05, HeadConsts.earY, 0);
    final topZ = depthOf(0, -shape.hy, 0);
    final antennaBehind = topZ < -0.012;

    void drawAntenna() {
      _drawMesh(canvas, meshes.collar, rot, project, depthOf, trimMat, unit);
      if (!antenna) return;
      final top = -shape.hy - 0.028;
      const len = HeadConsts.stem;
      final dx = math.sin(pose.antennaX);
      final dy = -math.cos(pose.antennaX) * math.cos(pose.antennaZ);
      final dz = math.sin(pose.antennaZ);
      final base = project(0, top, 0);
      final ctrl = project(0, top - len * 0.55, 0);
      final tip = project(dx * len, top + dy * len, dz * len);
      final ballC = project(
        dx * (len + HeadConsts.ball * 0.8),
        top + dy * (len + HeadConsts.ball * 0.8),
        dz * (len + HeadConsts.ball * 0.8),
      );

      final stemPath = Path()
        ..moveTo(base.dx, base.dy)
        ..quadraticBezierTo(ctrl.dx, ctrl.dy, tip.dx, tip.dy);
      canvas.drawPath(
        stemPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = unit * 0.022
          ..color = const Color(0xFF4A5260),
      );
      canvas.drawPath(
        stemPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = unit * 0.01
          ..color = const Color(0xFFAAB4C4),
      );

      final nowSpec = stateLightFor(sim.shown);
      var ballCol = nowSpec.ballColor;
      var level = nowSpec.pulse(sim.face.time).clamp(0.0, 1.0);
      if (sim.switched < 0.3) {
        final prevSpec = stateLightFor(sim.previous);
        final k = (sim.switched / 0.3).clamp(0.0, 1.0);
        ballCol = Color.lerp(prevSpec.ballColor, ballCol, k)!;
        level = prevSpec.pulse(sim.face.time + 10.0) * (1.0 - k) + level * k;
      }
      if (sim.age < 0.55) {
        level *= _smooth(0.1, 0.5, sim.age);
      }

      final r = HeadConsts.ball * unit * pose.sx;
      if (level > 0.01) {
        canvas.drawCircle(
          ballC,
          r * 3.8,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = RadialGradient(
              colors: [
                ballCol.withValues(alpha: 0.45 * level),
                ballCol.withValues(alpha: 0.14 * level),
                Colors.transparent,
              ],
            ).createShader(Rect.fromCircle(center: ballC, radius: r * 3.8)),
        );
      }

      final lit = Color.lerp(
        const Color(0xFFA8AEBA),
        Color.lerp(ballCol, Colors.white, 0.35)!,
        level,
      )!;
      canvas.drawCircle(
        ballC,
        r,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.22, -0.26),
            radius: 1.0,
            colors: [
              Color.lerp(lit, Colors.white, 0.65)!,
              lit,
              Color.lerp(lit, const Color(0xFF4A5260), 0.45)!,
            ],
          ).createShader(Rect.fromCircle(center: ballC, radius: r)),
      );
      canvas.drawCircle(
        ballC,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.7, r * 0.06)
          ..color = const Color(0x471C202A),
      );
    }

    if (antennaBehind) drawAntenna();
    if (earLz < 0) _drawMesh(canvas, meshes.earL, rot, project, depthOf, trimMat, unit);
    if (earRz < 0) _drawMesh(canvas, meshes.earR, rot, project, depthOf, trimMat, unit);

    _drawMesh(canvas, meshes.body, rot, project, depthOf, shellMat, unit);

    final frontZ = rot[8];
    final zf = shape.depth / 2.0;
    final facing = frontZ.abs() > 0.005 ? (frontZ > 0 ? 1 : -1) : 0;

    if (facing != 0) {
      canvas.save();
      applyPlane(facing * zf, facing < 0);
      final platePath = shape.buildPath(HeadConsts.plateInset - 0.002, scale: unit);
      final ph = (shape.hy - HeadConsts.plateInset) * unit;
      const dome = 0.17;
      Color at(double dx, double dy) {
        final w = rotateVec(rot, dx * (facing < 0 ? -1.0 : 1.0), dy, facing.toDouble()).normalized();
        return shadeColor(shellMat, w.x, w.y, w.z);
      }

      canvas.drawPath(
        platePath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [at(0, -dome), at(0, 0), at(0, dome)],
          ).createShader(Rect.fromLTRB(0, -ph, 0, ph)),
      );
      canvas.restore();
    }

    if (facing > 0) {
      canvas.save();
      applyPlane(zf, false);
      canvas.drawPath(
        shape.buildPath(HeadConsts.holeInset, scale: unit),
        Paint()..color = const Color(0xFF060709),
      );
      // Corner screws on the front plate.
      for (final sc in shape.screws) {
        canvas.drawCircle(
          sc * unit,
          0.013 * unit,
          Paint()..color = Colors.white.withValues(alpha: 0.25),
        );
        canvas.drawCircle(
          sc * unit,
          0.009 * unit,
          Paint()..color = Colors.black.withValues(alpha: 0.45),
        );
      }
      canvas.restore();

      // Recessed glass slides against the bezel as the head rotates.
      canvas.save();
      applyPlane(zf - HeadConsts.recess, false);
      _drawScreenContents(canvas, unit, led);
      canvas.restore();
    } else if (facing < 0) {
      // Back panel line, cooling vents, and corner screws.
      canvas.save();
      applyPlane(-zf, true);
      canvas.drawPath(
        shape.buildPath(HeadConsts.plateInset + 0.04, scale: unit),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.012 * unit
          ..color = Colors.black.withValues(alpha: 0.35),
      );
      for (final vy in const [-0.12, -0.065, -0.01, 0.045, 0.1]) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(0, vy * unit),
              width: 0.39 * unit,
              height: 0.026 * unit,
            ),
            Radius.circular(0.013 * unit),
          ),
          Paint()..color = Colors.black.withValues(alpha: 0.65),
        );
      }
      for (final sc in shape.backScrews) {
        canvas.drawCircle(
          sc * unit,
          0.012 * unit,
          Paint()..color = Colors.black.withValues(alpha: 0.45),
        );
      }
      canvas.restore();
    }

    if (earLz >= 0) _drawMesh(canvas, meshes.earL, rot, project, depthOf, trimMat, unit);
    if (earRz >= 0) _drawMesh(canvas, meshes.earR, rot, project, depthOf, trimMat, unit);
    if (!antennaBehind) drawAntenna();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final led = _effectiveLedColor();
    if (tier == FaceTier.volumetric3d) {
      _paint3D(canvas, size, led);
    } else {
      _paintSimpleOrFx(canvas, size, led);
    }
  }

  @override
  bool shouldRepaint(covariant _RobotHeadPainter oldDelegate) =>
      oldDelegate.sim != sim ||
      oldDelegate.shape.name != shape.name ||
      oldDelegate.tier != tier ||
      oldDelegate.shellColor != shellColor ||
      oldDelegate.trimColor != trimColor ||
      oldDelegate.ledColor != ledColor ||
      oldDelegate.antenna != antenna ||
      oldDelegate.floorShadow != floorShadow;
}
