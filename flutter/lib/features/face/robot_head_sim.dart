// Ported from fayazara/robot-heads/src/tv/sim.ts (MIT License).
// Copyright (c) 2026 Fayaz Ahmed.

import 'dart:math' as math;
import 'dart:ui';

import 'robot_head_faces.dart';
import 'robot_head_types.dart';

class _Spring {
  double x = 0;
  double v = 0;

  void step(double target, double dt, double freq, double damping) {
    final w = freq * math.pi * 2.0;
    v += (w * w * (target - x) - 2.0 * damping * w * v) * dt;
    x += v * dt;
  }
}

class _Jump {
  double age = 0;
  final double height;
  final double spin;
  final double lean;
  final double air;
  bool landed = false;

  _Jump({
    required this.height,
    required this.spin,
    required this.lean,
    required this.air,
  });
}

class RobotPose {
  final double yaw;
  final double pitch;
  final double roll;
  final double x;
  final double lift;
  final double sx;
  final double sy;
  final double antennaX;
  final double antennaZ;

  const RobotPose({
    this.yaw = 0,
    this.pitch = 0,
    this.roll = 0,
    this.x = 0,
    this.lift = 0,
    this.sx = 1,
    this.sy = 1,
    this.antennaX = 0,
    this.antennaZ = 0,
  });
}

double _easeInOut(double p) =>
    p < 0.5 ? 4.0 * p * p * p : 1.0 - math.pow(-2.0 * p + 2.0, 3.0) / 2.0;

class RobotSim {
  RobotFaceState state;
  RobotFaceState shown;
  RobotFaceState previous;
  double switched = 10.0;
  double age = 0.0;
  double time = 0.0;
  double since = 0.0;
  RobotPose pose = const RobotPose();
  final FaceParams face;
  Offset? pointer;

  final _yaw = _Spring();
  final _pitch = _Spring();
  final _roll = _Spring();
  final _sway = _Spring();
  final _squash = _Spring();
  final _antX = _Spring();
  final _antZ = _Spring();
  double _lastRollV = 0;
  double _lastPitchV = 0;
  double _lastSwayV = 0;
  _Jump? _jump;
  final math.Random _rand;
  double _lookYaw = 0;
  double _lookPitch = 0;
  double _lookX = 0;
  double _lookY = 0;
  double _nextLook = 0.6;
  double _nextBlink = 1.5;
  double _blinkAge = -1;
  double _nextHop = 8;
  double _nextSide = 4;
  double _reactUntil = -1;
  double _nextNod = 2.5;

  RobotSim({double seed = 0.37, this.state = RobotFaceState.idle})
      : shown = state,
        previous = state,
        face = FaceParams(seed: seed),
        _rand = math.Random((seed * 1000000).round()) {
    _nextBlink = 1.0 + _rand.nextDouble() * 3.0;
    _nextHop = 6.0 + _rand.nextDouble() * 6.0;
  }

  void setState(RobotFaceState s) {
    if (s == state) return;
    state = s;
    since = 0;
    _nextLook = 0;
    _nextHop = time + (s == RobotFaceState.happy ? 0.2 : 3.0 + _rand.nextDouble() * 4.0);
    if (s == RobotFaceState.happy) hop(0.22, 1.0);
  }

  void poke() {
    hop(0.24, _rand.nextBool() ? 1.0 : -1.0);
    _reactUntil = time + 1.6;
  }

  double speechPulse = 0.0;

  void hop(double height, double spin) {
    if (_jump != null) return;
    _jump = _Jump(
      height: height,
      spin: spin,
      lean: (_rand.nextDouble() - 0.5) * 0.3,
      air: 0.42 + height * 0.45,
    );
  }

  void update(double dt) {
    if (dt <= 0) return;
    speechPulse = (speechPulse - dt * 2.4).clamp(0.0, 1.0);
    final clamped = dt.clamp(0.0, 0.05);
    final steps = math.max(1, (clamped / (1.0 / 120.0)).ceil());
    final stepDt = clamped / steps;
    for (var i = 0; i < steps; i++) {
      _step(stepDt);
    }
    face.speechEnergy = speechPulse;
  }

  void _step(double dt) {
    time += dt;
    since += dt;
    age += dt;
    switched += dt;
    final t = time;

    final nextShown = t < _reactUntil ? RobotFaceState.happy : state;
    if (nextShown != shown) {
      previous = shown;
      shown = nextShown;
      switched = 0;
    }

    var yaw = 0.0;
    var pitch = 0.0;
    var roll = 0.0;
    const sway = 0.0;
    var bob = math.sin(t * 1.9) * 0.008;
    var lookX = 0.0;
    var lookY = 0.0;
    var freq = 1.3;
    var damping = 0.62;
    var shake = 0.0;

    final p = pointer;
    final follows = p != null &&
        (state == RobotFaceState.idle ||
            state == RobotFaceState.listening ||
            state == RobotFaceState.happy ||
            state == RobotFaceState.speaking);

    if (t > _nextLook) {
      _lookYaw = (_rand.nextDouble() - 0.5) * 0.75;
      _lookPitch = (_rand.nextDouble() - 0.5) * 0.24;
      _lookX = (_lookYaw * 5.0).roundToDouble().clamp(-2.0, 2.0);
      _lookY = _rand.nextDouble() < 0.3
          ? -1.0
          : _rand.nextDouble() < 0.2
              ? 1.0
              : 0.0;
      _nextLook = t + 1.4 + _rand.nextDouble() * 2.6;
    }

    switch (state) {
      case RobotFaceState.idle:
        yaw = _lookYaw;
        pitch = _lookPitch;
        roll = -_lookYaw * 0.16;
        lookX = _lookX;
        lookY = _lookY;
        if (t > _nextHop) {
          hop(
            0.15 + _rand.nextDouble() * 0.07,
            _rand.nextDouble() < 0.35 ? (_rand.nextBool() ? 1.0 : -1.0) : 0.0,
          );
          _nextHop = t + 7.0 + _rand.nextDouble() * 7.0;
        }
      case RobotFaceState.thinking:
        if (t > _nextSide) {
          face.side = -face.side;
          _nextSide = t + 3.0 + _rand.nextDouble() * 2.0;
        }
        final s = face.side.toDouble();
        yaw = 0.24 * s + math.sin(t * 0.9) * 0.05;
        pitch = 0.17 + math.sin(t * 1.3) * 0.03;
        roll = -0.13 * s;
        freq = 0.9;
      case RobotFaceState.searching:
        final ph = t * 1.6;
        yaw = math.sin(ph) * 0.55;
        pitch = -0.04 + math.sin(ph * 2.0) * 0.04;
        roll = math.sin(ph) * -0.06;
        lookX = (math.sin(ph + 0.4) * 3.0).clamp(-3.0, 3.0);
        freq = 2.2;
        damping = 0.8;
      case RobotFaceState.listening:
        yaw = -0.14;
        pitch = 0.02;
        roll = 0.17;
        if (t > _nextNod) {
          _pitch.v -= 0.9;
          _nextNod = t + 2.0 + _rand.nextDouble() * 2.5;
        }
      case RobotFaceState.speaking:
        yaw = math.sin(t * 0.7) * 0.12;
        pitch = 0.03 +
            math.sin(t * 6.3) * 0.025 * (0.5 + 0.5 * math.sin(t * 2.1));
        roll = math.sin(t * 0.9) * 0.05;
        bob += math.sin(t * 6.3).abs() * 0.01;
        freq = 1.8;
      case RobotFaceState.working:
        yaw = math.sin(t * 0.8) * 0.08;
        pitch = -0.16;
        roll = math.sin(t * 0.5) * 0.04;
        bob += math.sin(t * 7.0).abs() * 0.012;
        if (t > _nextHop) {
          hop(0.2, _rand.nextBool() ? 1.0 : -1.0);
          _nextHop = t + 5.0 + _rand.nextDouble() * 3.0;
        }
      case RobotFaceState.happy:
        yaw = math.sin(t * 2.2) * 0.18;
        roll = math.sin(t * 4.4) * 0.12;
        pitch = 0.08;
        if (t > _nextHop) {
          hop(
            0.17,
            _rand.nextDouble() < 0.34 ? (_rand.nextBool() ? 1.0 : -1.0) : 0.0,
          );
          _nextHop = t + 1.05 + _rand.nextDouble() * 0.4;
        }
      case RobotFaceState.error:
        final c = (t % 2.4) / 0.7;
        shake = c < 1.0 ? math.sin(c * math.pi * 7.0) * 0.22 * (1.0 - c) : 0.0;
        pitch = -0.06;
        roll = -0.05;
        freq = 1.6;
      case RobotFaceState.sleeping:
        pitch = -0.34;
        roll = 0.13;
        yaw = 0.06;
        bob = math.sin(t * 1.15) * 0.016;
        freq = 0.55;
        damping = 0.9;
        if (t > _nextNod) {
          _pitch.v -= 0.5;
          _nextNod = t + 5.0 + _rand.nextDouble() * 4.0;
        }
    }

    if (follows) {
      yaw = (p.dx / 260.0).clamp(-1.0, 1.0) * 0.55;
      pitch = -(p.dy / 260.0).clamp(-1.0, 1.0) * 0.32;
      roll = -yaw * 0.12 + (state == RobotFaceState.listening ? 0.12 : 0.0);
      lookX = (p.dx / 120.0).clamp(-2.4, 2.4);
      lookY = (p.dy / 160.0).clamp(-1.4, 1.4);
    }

    _yaw.step(yaw, dt, freq, damping);
    _pitch.step(pitch, dt, freq, damping);
    _roll.step(roll, dt, freq, damping);
    _sway.step(sway, dt, 1.2, 0.7);

    var lift = 0.0;
    var spin = 0.0;
    var lean = 0.0;
    var squashTarget = 0.0;
    final j = _jump;
    const crouch = 0.11;
    if (j != null) {
      j.age += dt;
      if (j.age < crouch) {
        squashTarget = 0.14;
      } else {
        final ap = (j.age - crouch) / j.air;
        if (ap < 1.0) {
          if (ap < 0.06 && _squash.x > 0.05) {
            _squash.v = -2.6;
            _antZ.v -= 3.0;
          }
          lift = 4.0 * j.height * ap * (1.0 - ap);
          spin = j.spin * math.pi * 2.0 * _easeInOut((ap * 1.08).clamp(0.0, 1.0));
          lean = j.lean * math.sin(ap * math.pi);
          squashTarget = ap < 0.5 ? -0.05 : 0.0;
        } else if (!j.landed) {
          j.landed = true;
          _squash.v += 3.2;
          _antX.v += (_rand.nextBool() ? -1.0 : 1.0) * (2.5 + _rand.nextDouble() * 2.0);
          _antZ.v += 3.5;
        } else if (j.age - crouch - j.air > 0.35) {
          _jump = null;
        }
      }
    }
    _squash.step(squashTarget, dt, 3.2, 0.32);

    if (t > _nextBlink) {
      _blinkAge = 0;
      _nextBlink = t + 2.2 + _rand.nextDouble() * 3.5;
      if (_rand.nextDouble() < 0.2) _nextBlink = t + 0.35;
    }
    var blink = 0.0;
    if (_blinkAge >= 0) {
      _blinkAge += dt;
      blink = math.sin((_blinkAge / 0.17).clamp(0.0, 1.0) * math.pi);
      if (_blinkAge > 0.17) _blinkAge = -1;
    }

    final rollAcc = (_roll.v - _lastRollV) / dt;
    final pitchAcc = (_pitch.v - _lastPitchV) / dt;
    final swayAcc = (_sway.v - _lastSwayV) / dt;
    _lastRollV = _roll.v;
    _lastPitchV = _pitch.v;
    _lastSwayV = _sway.v;

    _antX.v -= (rollAcc * 0.05 + swayAcc * 0.3) * dt * 6.0;
    _antZ.v -= pitchAcc * 0.05 * dt * 6.0;
    _antX.step(0, dt, 2.3, 0.09);
    _antZ.step(0, dt, 2.3, 0.09);
    _antX.x = _antX.x.clamp(-0.7, 0.7);
    _antZ.x = _antZ.x.clamp(-0.7, 0.7);

    final sq = _squash.x;
    pose = RobotPose(
      yaw: _yaw.x + spin + shake,
      pitch: _pitch.x,
      roll: _roll.x + lean,
      x: _sway.x,
      lift: lift + bob,
      sx: 1.0 + sq * 0.55,
      sy: 1.0 - sq,
      antennaX: _antX.x,
      antennaZ: _antZ.x,
    );
    face.lookX = lookX;
    face.lookY = lookY;
    face.blink = state == RobotFaceState.sleeping ? 0.0 : blink;
    face.time = since;
  }
}
