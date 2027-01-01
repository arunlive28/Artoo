// Ported from fayazara/robot-heads/src/tv/faces.ts (MIT License).
// Copyright (c) 2026 Fayaz Ahmed.

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'robot_head_types.dart';

const int faceCols = 22;
const int faceRows = 14;

class FaceParams {
  double lookX;
  double lookY;
  double blink;
  double time;
  int side;
  double seed;
  double speechEnergy;

  FaceParams({
    this.lookX = 0,
    this.lookY = 0,
    this.blink = 0,
    this.time = 0,
    this.side = 1,
    this.seed = 0,
    this.speechEnergy = 0,
  });
}

class LedGrid {
  final Float32List v;
  final int cols;
  final int rows;
  final int ox;
  final int oy;

  LedGrid._(this.v, this.cols, this.rows, this.ox, this.oy);

  factory LedGrid(int cols, int rows) {
    final c = faceCols + 2 * math.max<int>(0, ((cols - faceCols) / 2.0).ceil());
    final r = faceRows + 2 * math.max<int>(0, ((rows - faceRows) / 2.0).ceil());
    return LedGrid._(
      Float32List(c * r),
      c,
      r,
      (c - faceCols) ~/ 2,
      (r - faceRows) ~/ 2,
    );
  }

  void clear() => v.fillRange(0, v.length, 0.0);

  void put(int c, int r, double val) {
    final x = c + ox;
    final y = r + oy;
    if (x < 0 || y < 0 || x >= cols || y >= rows) return;
    final i = y * cols + x;
    if (val > v[i]) v[i] = val;
  }

  void fillRect(int c, int r, int w, int h, double val) {
    for (var y = r; y < r + h; y++) {
      for (var x = c; x < c + w; x++) {
        put(x, y, val);
      }
    }
  }

  void sprite(int c, int r, List<String> rowsData, double val) {
    for (var y = 0; y < rowsData.length; y++) {
      final row = rowsData[y];
      for (var x = 0; x < row.length; x++) {
        final ch = row[x];
        if (ch == '#') {
          put(c + x, r + y, val);
        } else if (ch == '+') {
          put(c + x, r + y, val * 0.5);
        }
      }
    }
  }
}

const int _eyeL = 6;
const int _eyeR = 13;
const int _eyeTop = 5;

const _caret = ['..#..', '.#.#.', '#...#'];
const _cross = ['#...#', '.#.#.', '..#..', '.#.#.', '#...#'];
const _zBig = ['####', '..#.', '.#..', '####'];
const _zSmall = ['###', '.#.', '###'];

double smoothNoise(double x) {
  return 0.5 +
      0.25 * math.sin(x * 1.7) +
      0.15 * math.sin(x * 3.1 + 1.3) +
      0.1 * math.sin(x * 5.3 + 4.1);
}

void _drawEyes(
  LedGrid g,
  FaceParams f, {
  int h = 4,
  double v = 1.0,
  int dy = 0,
}) {
  final dx = f.lookX.round();
  final ly = f.lookY.round() + dy;
  final open = math.max(1, (h - (h - 1) * f.blink).round());
  final top = _eyeTop + ((4 - h) ~/ 2) + ly + ((h - open) ~/ 2);
  for (final c in const [_eyeL, _eyeR]) {
    g.fillRect(c + dx, top, 3, open, v);
  }
}

void composeFace(LedGrid g, RobotFaceState state, FaceParams f) {
  switch (state) {
    case RobotFaceState.idle:
      _drawEyes(g, f);
    case RobotFaceState.thinking:
      final side = f.side > 0 ? 1 : -1;
      int m(int c, int w) => side > 0 ? c : faceCols - c - w;
      final lift = math.sin(f.time * 2.2) > 0.6 ? -1 : 0;
      final dx = (math.sin(f.time * 0.7) * 0.6).round();
      g.sprite(m(13 + dx, 5), 1 + lift, const ['.###.', '#...#'], 0.8);
      g.fillRect(m(14 + dx, 3), 4, 3, 4, 1.0);
      g.sprite(
        m(6 + dx, 4),
        2,
        side > 0 ? const ['#...', '.###'] : const ['...#', '###.'],
        0.8,
      );
      g.fillRect(m(7 + dx, 3), 5, 3, 2, 1.0);
      g.sprite(
        m(8, 5),
        10,
        side > 0 ? const ['...##', '###..'] : const ['##...', '..###'],
        0.85,
      );
    case RobotFaceState.searching:
      _drawEyes(g, f);
      final first = -g.ox;
      final last = faceCols - 1 + g.ox;
      final sweep =
          first + (math.sin(f.time * 1.6 + 0.4) * 0.5 + 0.5) * (last - first);
      final dir = math.cos(f.time * 1.6 + 0.4) > 0 ? -1 : 1;
      for (var k = 0; k < 5; k++) {
        final c = (sweep + dir * k).round();
        final val = 0.32 * (1.0 - k / 5.0);
        for (var r = -g.oy; r < faceRows + g.oy; r++) {
          g.put(c, r, val);
        }
      }
    case RobotFaceState.listening:
      _drawEyes(g, f, dy: -1);
      for (var i = 0; i < 12; i++) {
        final centre = 1.0 - (i - 5.5).abs() / 7.0;
        final level =
            smoothNoise(f.time * 7.0 + i * 1.9 + f.seed * 10.0) * centre;
        final h = math.max(1, (level * 4.0).round());
        for (var k = 0; k < h; k++) {
          g.put(5 + i, 12 - k, 0.75 - k * 0.12);
        }
      }
    case RobotFaceState.speaking:
      _drawEyes(g, f, dy: -1);
      final env = math.max(
        0.0,
        math.sin(f.time * 2.1) * 0.5 + math.sin(f.time * 3.7 + 1.0) * 0.5,
      );
      final boost = f.speechEnergy > 0.05 ? 0.55 + f.speechEnergy * 0.9 : 1.0;
      for (var i = 0; i < 8; i++) {
        final centre = 1.0 - (i - 3.5).abs() / 5.0;
        final a = smoothNoise(f.time * 11.0 + i * 0.9) *
            centre *
            (0.35 + env) *
            boost;
        final h = a > 0.55 ? 3 : a > 0.28 ? 2 : 1;
        final top = h == 3 ? 10 : 11;
        g.fillRect(7 + i, top, 1, h, 1.0);
      }
    case RobotFaceState.working:
      final shifted = FaceParams(
        lookX: f.lookX,
        lookY: f.lookY + 1.0,
        blink: f.blink,
        time: f.time,
        side: f.side,
        seed: f.seed,
      );
      _drawEyes(g, shifted, h: 2);
      final p = (f.time / 2.6) % 1.0;
      final fill = (p * 12.0).round();
      for (var i = 0; i < 12; i++) {
        g.put(5 + i, 11, i < fill ? 0.95 : 0.16);
      }
      g.put(4, 11, 0.4);
      g.put(17, 11, 0.4);
    case RobotFaceState.happy:
      final hop = -(math.max(0.0, math.sin(f.time * 5.6)).round());
      g.sprite(_eyeL - 1, _eyeTop + hop, _caret, 1.0);
      g.sprite(_eyeR - 1, _eyeTop + hop, _caret, 1.0);
      g.sprite(7, 10 + hop, const ['#......#', '.######.'], 0.9);
    case RobotFaceState.error:
      final on = math.sin(f.time * 7.0) > -0.6 ? 1.0 : 0.55;
      g.sprite(_eyeL - 1, 4, _cross, on);
      g.sprite(_eyeR - 1, 4, _cross, on);
      for (var i = 0; i < 8; i++) {
        g.put(7 + i, i.isOdd ? 11 : 12, 0.8);
      }
    case RobotFaceState.sleeping:
      for (final c in const [_eyeL, _eyeR]) {
        g.put(c - 1, 7, 0.32);
        g.fillRect(c, 8, 3, 1, 0.42);
        g.put(c + 3, 7, 0.32);
      }
      for (final (delay, big) in const [(0.0, true), (1.1, false)]) {
        final p = ((f.time + delay) / 2.2) % 1.0;
        final val = math.sin(p * math.pi) * 0.6;
        final y = (5.0 - p * 5.0).round();
        final x = 16 + (p * 2.0).round();
        g.sprite(x, y, big ? _zBig : _zSmall, val);
      }
  }
}

class StateLightSpec {
  final Color? screenOverride;
  final Color ballColor;
  final double Function(double t) pulse;

  const StateLightSpec({
    this.screenOverride,
    required this.ballColor,
    required this.pulse,
  });
}

StateLightSpec stateLightFor(RobotFaceState state) {
  return switch (state) {
    RobotFaceState.idle => StateLightSpec(
        ballColor: const Color(0xFFFFFAF0),
        pulse: (t) => 0.75 + 0.1 * math.sin(t * 1.4),
      ),
    RobotFaceState.thinking => StateLightSpec(
        ballColor: const Color(0xFFFFB840),
        pulse: (t) => 0.45 + 0.55 * (0.5 + 0.5 * math.sin(t * 4.2)),
      ),
    RobotFaceState.searching => StateLightSpec(
        ballColor: const Color(0xFF5ADCFF),
        pulse: (t) => ((t * 2.4) % 1.0) < 0.18 ? 1.0 : 0.25,
      ),
    RobotFaceState.listening => StateLightSpec(
        ballColor: const Color(0xFF60FF96),
        pulse: (_) => 0.95,
      ),
    RobotFaceState.speaking => StateLightSpec(
        ballColor: const Color(0xFFFFFAF0),
        pulse: (t) => 0.55 + 0.45 * smoothNoise(t * 11.0),
      ),
    RobotFaceState.working => StateLightSpec(
        ballColor: const Color(0xFF6EA0FF),
        pulse: (t) => ((t * 1.7) % 1.0) < 0.5 ? 1.0 : 0.35,
      ),
    RobotFaceState.happy => StateLightSpec(
        ballColor: const Color(0xFFFF82C8),
        pulse: (t) => 0.8 + 0.2 * math.sin(t * 8.0),
      ),
    RobotFaceState.error => StateLightSpec(
        screenOverride: const Color(0xFFFF4640),
        ballColor: const Color(0xFFFF3C32),
        pulse: (t) => ((t * 3.0) % 1.0) < 0.5 ? 1.0 : 0.15,
      ),
    RobotFaceState.sleeping => StateLightSpec(
        ballColor: const Color(0xFFFFFAF0),
        pulse: (_) => 0.0,
      ),
  };
}
