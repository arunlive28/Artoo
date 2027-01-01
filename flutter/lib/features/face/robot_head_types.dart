// Ported from fayazara/robot-heads (MIT License).
// Copyright (c) 2026 Fayaz Ahmed.

import '../../src/rust/api.dart';

enum RobotHeadShape { rectangle, square, circle, hexagon }

enum FaceTier { simple, fx, volumetric3d }

enum RobotFaceState {
  idle,
  thinking,
  searching,
  listening,
  speaking,
  working,
  happy,
  error,
  sleeping,
}

RobotFaceState mapApiFaceState(ApiRobotHeadState state) {
  return switch (state) {
    ApiRobotHeadState.idle => RobotFaceState.idle,
    ApiRobotHeadState.thinking => RobotFaceState.thinking,
    ApiRobotHeadState.searching => RobotFaceState.searching,
    ApiRobotHeadState.listening => RobotFaceState.listening,
    ApiRobotHeadState.speaking => RobotFaceState.speaking,
    ApiRobotHeadState.working => RobotFaceState.working,
    ApiRobotHeadState.happy => RobotFaceState.happy,
    ApiRobotHeadState.error => RobotFaceState.error,
    ApiRobotHeadState.sleeping => RobotFaceState.sleeping,
  };
}
