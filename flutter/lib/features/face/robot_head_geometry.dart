// Ported from fayazara/robot-heads/src/tv/geometry.ts (MIT License).
// Copyright (c) 2026 Fayaz Ahmed.

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'robot_head_light.dart';
import 'robot_head_types.dart';

class HeadConsts {
  static const double bevel = 0.075;
  static const double margin = 0.045;
  static const double gasket = 0.022;
  static const double recess = 0.03;
  static const double earY = 0.03;
  static const double stem = 0.2;
  static const double ball = 0.052;
  static const double plateInset = bevel;
  static const double holeInset = bevel + margin;
  static const double glassInset = bevel + margin + gasket;
  static const double faceShare = 0.6;
}

class HeadMesh {
  final Float32List pos;
  final Uint16List quads;
  final Float32List normals;
  const HeadMesh({
    required this.pos,
    required this.quads,
    required this.normals,
  });
}

Float64List rotationMatrix(double yaw, double pitch, double roll) {
  final cy = math.cos(yaw), sy = math.sin(yaw);
  final cp = math.cos(pitch), sp = math.sin(pitch);
  final cr = math.cos(roll), sr = math.sin(roll);
  final a0 = cy, a1 = sy * sp, a2 = sy * cp;
  const a3 = 0.0;
  final a4 = cp, a5 = -sp;
  final a6 = -sy, a7 = cy * sp, a8 = cy * cp;
  return Float64List.fromList([
    cr * a0 - sr * a3,
    cr * a1 - sr * a4,
    cr * a2 - sr * a5,
    sr * a0 + cr * a3,
    sr * a1 + cr * a4,
    sr * a2 + cr * a5,
    a6,
    a7,
    a8,
  ]);
}

V3 rotateVec(Float64List m, double x, double y, double z) => V3(
      m[0] * x + m[1] * y + m[2] * z,
      m[3] * x + m[4] * y + m[5] * z,
      m[6] * x + m[7] * y + m[8] * z,
    );

class HeadCorner {
  final double x;
  final double y;
  final double a0;
  final double a1;
  const HeadCorner(this.x, this.y, this.a0, this.a1);
}

class HeadShapeData {
  final RobotHeadShape name;
  final double r;
  final double depth;
  final List<HeadCorner> corners;
  final double hx;
  final double hy;
  final double pitch;
  final double earX;
  final List<Offset> screws;
  final List<Offset> backScrews;

  const HeadShapeData({
    required this.name,
    required this.r,
    required this.depth,
    required this.corners,
    required this.hx,
    required this.hy,
    required this.pitch,
    required this.earX,
    required this.screws,
    required this.backScrews,
  });

  double sd(double x, double y, double inset) {
    final n = corners.length;
    double d;
    if (n == 1) {
      final dx = x - corners[0].x;
      final dy = y - corners[0].y;
      d = math.sqrt(dx * dx + dy * dy);
    } else {
      d = double.infinity;
      var inside = true;
      for (var i = 0; i < n; i++) {
        final a = corners[i];
        final b = corners[(i + 1) % n];
        final ex = b.x - a.x;
        final ey = b.y - a.y;
        final px = x - a.x;
        final py = y - a.y;
        final t = ((px * ex + py * ey) / (ex * ex + ey * ey)).clamp(0.0, 1.0);
        final dist = math.sqrt(
          (px - ex * t) * (px - ex * t) + (py - ey * t) * (py - ey * t),
        );
        if (dist < d) d = dist;
        if (ex * py - ey * px < 0) inside = false;
      }
      if (inside) d = -d;
    }
    return d - (r - inset);
  }

  Path buildPath(double inset, {double scale = 1.0}) {
    final path = Path();
    final rr = math.max(0.0005, r - inset) * scale;
    for (var i = 0; i < corners.length; i++) {
      final c = corners[i];
      final cx = c.x * scale;
      final cy = c.y * scale;
      final rect = Rect.fromCircle(center: Offset(cx, cy), radius: rr);
      final sweep = c.a1 - c.a0;
      if (sweep >= math.pi * 2 - 1e-5) {
        path.addOval(rect);
      } else {
        path.arcTo(rect, c.a0, sweep, i == 0);
      }
    }
    path.close();
    return path;
  }
}

const double _tau = math.pi * 2.0;

HeadShapeData _makeShape(
  RobotHeadShape name,
  List<Offset> centres,
  double r,
  double depth,
  List<double> screwAt,
  List<double> backScrewAt,
) {
  final pts = centres
      .map((p) => (p: p, t: math.atan2(p.dy, p.dx)))
      .toList()
    ..sort((a, b) => a.t.compareTo(b.t));
  final n = pts.length;
  final edge = <double>[];
  for (var i = 0; i < n; i++) {
    final a = pts[i].p;
    final b = pts[(i + 1) % n].p;
    edge.add(math.atan2(-(b.dx - a.dx), b.dy - a.dy));
  }
  final corners = <HeadCorner>[];
  for (var i = 0; i < n; i++) {
    final p = pts[i].p;
    if (n == 1) {
      corners.add(HeadCorner(p.dx, p.dy, -math.pi, math.pi));
    } else {
      final a0 = edge[(i - 1 + n) % n];
      var a1 = edge[i];
      while (a1 < a0) {
        a1 += _tau;
      }
      corners.add(HeadCorner(p.dx, p.dy, a0, a1));
    }
  }

  var hx = 0.0;
  var hy = 0.0;
  for (final p in pts) {
    hx = math.max(hx, p.p.dx.abs() + r);
    hy = math.max(hy, p.p.dy.abs() + r);
  }

  final gw = 2.0 * (hx - HeadConsts.glassInset);
  final gh = 2.0 * (hy - HeadConsts.glassInset);
  final pitch = math.min((HeadConsts.faceShare * gw) / 14.0, (0.65 * gh) / 10.0);

  // Temporary object for ear binary search.
  final tmp = HeadShapeData(
    name: name,
    r: r,
    depth: depth,
    corners: corners,
    hx: hx,
    hy: hy,
    pitch: pitch,
    earX: hx,
    screws: const [],
    backScrews: const [],
  );

  var lo = 0.0;
  var hi = hx + 0.1;
  for (var i = 0; i < 36; i++) {
    final mid = (lo + hi) / 2.0;
    if (tmp.sd(mid, HeadConsts.earY, 0.0) < 0) {
      lo = mid;
    } else {
      hi = mid;
    }
  }

  List<Offset> place(List<double> dirs, double inward) => dirs.map((d) {
        final a = d * math.pi / 180.0;
        final c = corners.firstWhere(
          (k) => [a, a + _tau, a - _tau]
              .any((x) => x >= k.a0 - 1e-6 && x <= k.a1 + 1e-6),
          orElse: () => corners.first,
        );
        return Offset(
          c.x + math.cos(a) * (r - inward),
          c.y + math.sin(a) * (r - inward),
        );
      }).toList();

  return HeadShapeData(
    name: name,
    r: r,
    depth: depth,
    corners: corners,
    hx: hx,
    hy: hy,
    pitch: pitch,
    earX: lo - 0.008,
    screws: place(
      screwAt,
      (HeadConsts.holeInset - 0.018 + HeadConsts.plateInset) / 2.0,
    ),
    backScrews: place(backScrewAt, HeadConsts.plateInset + 0.07),
  );
}

final Map<RobotHeadShape, HeadShapeData> _shapeCache = {};

HeadShapeData getHeadShape(RobotHeadShape shape) {
  return _shapeCache.putIfAbsent(shape, () {
    const corners = [45.0, 135.0];
    const backCorners = [-135.0, -45.0, 45.0, 135.0];
    return switch (shape) {
      RobotHeadShape.rectangle => _makeShape(
          shape,
          const [
            Offset(-0.29, -0.17),
            Offset(0.29, -0.17),
            Offset(0.29, 0.17),
            Offset(-0.29, 0.17),
          ],
          0.21,
          0.6,
          corners,
          backCorners,
        ),
      RobotHeadShape.square => _makeShape(
          shape,
          const [
            Offset(-0.22, -0.22),
            Offset(0.22, -0.22),
            Offset(0.22, 0.22),
            Offset(-0.22, 0.22),
          ],
          0.2,
          0.6,
          corners,
          backCorners,
        ),
      RobotHeadShape.circle => _makeShape(
          shape,
          const [Offset(0, 0)],
          0.46,
          0.56,
          corners,
          backCorners,
        ),
      RobotHeadShape.hexagon => _makeShape(
          shape,
          [0, 60, 120, 180, 240, 300]
              .map(
                (d) => Offset(
                  0.35 * math.cos(d * math.pi / 180.0),
                  0.35 * math.sin(d * math.pi / 180.0),
                ),
              )
              .toList(),
          0.16,
          0.58,
          const [60.0, 120.0],
          const [-120.0, -60.0, 60.0, 120.0],
        ),
    };
  });
}

HeadMesh _finish(List<double> pos, List<int> quads, List<double> vn) {
  final normals = Float32List((quads.length ~/ 4) * 3);
  for (var q = 0; q < quads.length ~/ 4; q++) {
    var x = 0.0, y = 0.0, z = 0.0;
    for (var k = 0; k < 4; k++) {
      final i = quads[q * 4 + k] * 3;
      x += vn[i];
      y += vn[i + 1];
      z += vn[i + 2];
    }
    final l = math.sqrt(x * x + y * y + z * z);
    final inv = l == 0 ? 1.0 : 1.0 / l;
    normals[q * 3] = x * inv;
    normals[q * 3 + 1] = y * inv;
    normals[q * 3 + 2] = z * inv;
  }
  return HeadMesh(
    pos: Float32List.fromList(pos),
    quads: Uint16List.fromList(quads),
    normals: normals,
  );
}

List<int> _stitch(int rings, int samples) {
  final quads = <int>[];
  for (var k = 0; k < rings - 1; k++) {
    for (var j = 0; j < samples; j++) {
      final j2 = (j + 1) % samples;
      quads.addAll([
        k * samples + j,
        k * samples + j2,
        (k + 1) * samples + j2,
        (k + 1) * samples + j,
      ]);
    }
  }
  return quads;
}

HeadMesh buildBodyMesh(HeadShapeData shape, {int bevelSteps = 7}) {
  final radius = shape.r;
  const b = HeadConsts.bevel;
  final zf = shape.depth / 2.0;
  final outline = <(double, double, double, double)>[];
  for (final c in shape.corners) {
    final sweep = c.a1 - c.a0;
    final steps = math.max(2, ((sweep / (math.pi / 2.0)) * 10).ceil());
    final last = sweep >= _tau - 1e-6 ? steps - 1 : steps;
    for (var i = 0; i <= last; i++) {
      final a = c.a0 + (i / steps) * sweep;
      outline.add((c.x, c.y, math.cos(a), math.sin(a)));
    }
  }

  final profile = <(double, double, double)>[];
  for (var i = bevelSteps; i >= 0; i--) {
    final t = (i / bevelSteps) * (math.pi / 2.0);
    profile.add((-zf + b - b * math.sin(t), b * (1.0 - math.cos(t)), -t));
  }
  for (var i = 0; i <= bevelSteps; i++) {
    final t = (i / bevelSteps) * (math.pi / 2.0);
    profile.add((zf - b + b * math.sin(t), b * (1.0 - math.cos(t)), t));
  }

  final pos = <double>[];
  final vn = <double>[];
  for (final (z, inset, t) in profile) {
    final ct = math.cos(t);
    final st = math.sin(t);
    for (final (cx, cy, nx, ny) in outline) {
      pos.addAll([cx + (radius - inset) * nx, cy + (radius - inset) * ny, z]);
      vn.addAll([nx * ct, ny * ct, st]);
    }
  }
  return _finish(pos, _stitch(profile.length, outline.length), vn);
}

HeadMesh buildLatheMesh(
  List<(double, double)> profile,
  V3 origin,
  V3 axis, {
  int segments = 22,
}) {
  final e1 = axis.y.abs() > 0.9 ? const V3(1, 0, 0) : const V3(0, 1, 0);
  final e2 = V3(
    axis.y * e1.z - axis.z * e1.y,
    axis.z * e1.x - axis.x * e1.z,
    axis.x * e1.y - axis.y * e1.x,
  ).normalized();

  final pos = <double>[];
  final vn = <double>[];
  for (var k = 0; k < profile.length; k++) {
    final (rad, t) = profile[k];
    final prev = profile[math.max(0, k - 1)];
    final next = profile[math.min(profile.length - 1, k + 1)];
    final dr = next.$1 - prev.$1;
    final dt = next.$2 - prev.$2;
    final l = math.sqrt(dr * dr + dt * dt);
    final inv = l == 0 ? 1.0 : 1.0 / l;
    final nr = dt * inv;
    final na = -dr * inv;
    for (var j = 0; j < segments; j++) {
      final a = (j / segments) * _tau;
      final ca = math.cos(a);
      final sa = math.sin(a);
      final rx = ca * e1.x + sa * e2.x;
      final ry = ca * e1.y + sa * e2.y;
      final rz = ca * e1.z + sa * e2.z;
      pos.addAll([
        origin.x + axis.x * t + rad * rx,
        origin.y + axis.y * t + rad * ry,
        origin.z + axis.z * t + rad * rz,
      ]);
      vn.addAll([
        rx * nr + axis.x * na,
        ry * nr + axis.y * na,
        rz * nr + axis.z * na,
      ]);
    }
  }
  return _finish(pos, _stitch(profile.length, segments), vn);
}

const _earProfile = <(double, double)>[
  (0.06, -0.012),
  (0.068, 0),
  (0.074, 0.006),
  (0.08, 0.018),
  (0.084, 0.032),
  (0.084, 0.048),
  (0.079, 0.06),
  (0.068, 0.07),
  (0.052, 0.077),
  (0.032, 0.081),
  (0.014, 0.083),
  (0, 0.0835),
];

const _collarProfile = <(double, double)>[
  (0.05, -0.012),
  (0.052, 0.006),
  (0.05, 0.016),
  (0.042, 0.024),
  (0.026, 0.029),
  (0.014, 0.031),
  (0, 0.032),
];

class HeadMeshes {
  final HeadMesh body;
  final HeadMesh earL;
  final HeadMesh earR;
  final HeadMesh collar;
  const HeadMeshes({
    required this.body,
    required this.earL,
    required this.earR,
    required this.collar,
  });
}

final Map<RobotHeadShape, HeadMeshes> _meshCache = {};

HeadMeshes getHeadMeshes(HeadShapeData shape) {
  return _meshCache.putIfAbsent(
    shape.name,
    () => HeadMeshes(
      body: buildBodyMesh(shape),
      earL: buildLatheMesh(
        _earProfile,
        V3(-shape.earX, HeadConsts.earY, 0),
        const V3(-1, 0, 0),
      ),
      earR: buildLatheMesh(
        _earProfile,
        V3(shape.earX, HeadConsts.earY, 0),
        const V3(1, 0, 0),
      ),
      collar: buildLatheMesh(
        _collarProfile,
        V3(0, -shape.hy, 0),
        const V3(0, -1, 0),
        segments: 14,
      ),
    ),
  );
}
