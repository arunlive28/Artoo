// Ported from fayazara/robot-heads/src/tv/light.ts (MIT License).
// Copyright (c) 2026 Fayaz Ahmed.

import 'dart:math' as math;
import 'dart:ui';

class V3 {
  final double x;
  final double y;
  final double z;
  const V3(this.x, this.y, this.z);

  V3 normalized() {
    final l = math.sqrt(x * x + y * y + z * z);
    if (l == 0) return const V3(0, 0, 1);
    return V3(x / l, y / l, z / l);
  }
}

class HeadMaterial {
  final double r;
  final double g;
  final double b;
  final double f0;
  final double metal;
  final double spec;
  final double shininess;
  final double rim;

  const HeadMaterial({
    required this.r,
    required this.g,
    required this.b,
    this.f0 = 0.055,
    this.metal = 0.08,
    this.spec = 1.0,
    this.shininess = 72.0,
    this.rim = 0.72,
  });

  factory HeadMaterial.fromColor(
    Color color, {
    double f0 = 0.055,
    double metal = 0.08,
    double spec = 1.0,
    double shininess = 72.0,
    double rim = 0.72,
  }) {
    return HeadMaterial(
      r: math.pow(color.r.clamp(0.0, 1.0), 2.2).toDouble(),
      g: math.pow(color.g.clamp(0.0, 1.0), 2.2).toDouble(),
      b: math.pow(color.b.clamp(0.0, 1.0), 2.2).toDouble(),
      f0: f0,
      metal: metal,
      spec: spec,
      shininess: shininess,
      rim: rim,
    );
  }
}

final V3 keyLight = const V3(-0.5, -0.78, 0.62).normalized();
final V3 fillLight = const V3(0.85, 0.15, 0.5).normalized();
final V3 backLight = const V3(0.55, -0.55, -0.62).normalized();
final V3 halfLight = V3(keyLight.x, keyLight.y, keyLight.z + 1.0).normalized();

double _smooth(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3.0 - 2.0 * t);
}

double _environment(double rx, double ry, double rz) {
  final up = -ry;
  final horizon = 0.05 + 0.12 * _smooth(-0.25, 0.3, up);
  final softbox =
      1.1 * _smooth(0.42, 0.78, up) * _smooth(-0.9, -0.2, rz - 0.6 * rx.abs());
  final window = 2.6 *
      _smooth(0.86, 0.97, rx * keyLight.x + ry * keyLight.y + rz * keyLight.z);
  final strip = 0.5 *
      _smooth(0.6, 0.85, -rx) *
      _smooth(-0.35, 0.05, up) *
      (1.0 - _smooth(0.2, 0.5, up));
  return horizon + softbox + window + strip;
}

int _displayChannel(double x) {
  final t = (x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14);
  return (255.0 * math.pow(t.clamp(0.0, 1.0), 1.0 / 2.2)).round().clamp(0, 255);
}

Color shadeColor(HeadMaterial m, double nx, double ny, double nz) {
  final ndl = nx * keyLight.x + ny * keyLight.y + nz * keyLight.z;
  final key = math.max(0.0, (ndl + 0.12) / 1.12);
  final fill =
      math.max(0.0, nx * fillLight.x + ny * fillLight.y + nz * fillLight.z);
  final sky = 0.5 - 0.5 * ny;
  final ndv = math.max(0.0, nz);
  final fres = m.f0 + (1.0 - m.f0) * math.pow(1.0 - ndv, 5.0).toDouble();
  final rx = 2.0 * ndv * nx;
  final ry = 2.0 * ndv * ny;
  final rz = 2.0 * ndv * nz - 1.0;
  final env = _environment(rx, ry, rz) * fres;
  final ndh =
      math.max(0.0, nx * halfLight.x + ny * halfLight.y + nz * halfLight.z);
  final spec = m.spec * math.pow(ndh, m.shininess).toDouble();
  final back =
      math.max(0.0, nx * backLight.x + ny * backLight.y + nz * backLight.z);
  final rim = m.rim * back * back * math.pow(1.0 - ndv, 1.6).toDouble();
  final diffuse = 0.05 + 0.1 * sky + 1.25 * key + 0.16 * fill;

  double eval(double a, double rimTint) {
    final tint = 1.0 - m.metal + m.metal * a * 2.2;
    return a * diffuse * (1.0 - fres * 0.6) +
        (env + spec) * tint +
        rim * rimTint * (0.35 + a);
  }

  return Color.fromARGB(
    255,
    _displayChannel(eval(m.r, 0.62)),
    _displayChannel(eval(m.g, 0.78)),
    _displayChannel(eval(m.b, 1.0)),
  );
}
