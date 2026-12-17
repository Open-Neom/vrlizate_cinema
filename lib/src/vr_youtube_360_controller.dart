import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'vr_youtube_360_catalog.dart';

/// Immutable camera pose sent to YouTube's official IFrame spherical API
/// (`player.setSphericalProperties({...})`).
@immutable
class VrYoutube360SphericalPose {
  const VrYoutube360SphericalPose({
    required this.yawDeg,
    required this.pitchDeg,
    required this.rollDeg,
    required this.fovDeg,
  });

  /// Horizontal heading in degrees (`[0, 360)` for 360° or clamped `[-90, 90]`
  /// wrapped to `[0, 360)` for VR180).
  final double yawDeg;

  /// Vertical elevation in degrees (`[-85, 85]` for 360°, `[-75, 75]` for 180°).
  final double pitchDeg;

  /// Bank/roll in degrees (`0.0` when horizon-lock comfort is enabled).
  final double rollDeg;

  /// Vertical field of view in degrees (`[65, 115]`).
  final double fovDeg;

  /// Generates a safe, idempotent JavaScript snippet invoking YouTube's
  /// official `setSphericalProperties` method without throwing if the player
  /// is not yet mounted or the video is non-spherical.
  String toSetSphericalPropertiesJs() {
    final y = _finite(yawDeg, 0).toStringAsFixed(2);
    final p = _finite(pitchDeg, 0).toStringAsFixed(2);
    final r = _finite(rollDeg, 0).toStringAsFixed(2);
    final f = _finite(fovDeg, 95).toStringAsFixed(1);
    return 'if(typeof player!=="undefined"&&player&&'
        'typeof player.setSphericalProperties==="function"){'
        'try{player.setSphericalProperties({'
        'yaw:$y,pitch:$p,roll:$r,fov:$f,enableOrientationSensor:false'
        '});}catch(_){}}';
  }

  double maxDeltaFrom(VrYoutube360SphericalPose other) {
    final dyRaw = (yawDeg - other.yawDeg).abs() % 360.0;
    final dy = dyRaw > 180.0 ? 360.0 - dyRaw : dyRaw;
    final dp = (pitchDeg - other.pitchDeg).abs();
    final dr = (rollDeg - other.rollDeg).abs();
    final df = (fovDeg - other.fovDeg).abs();
    return math.max(math.max(dy, dp), math.max(dr, df));
  }

  static double _finite(double v, double fallback) =>
      v.isFinite ? v : fallback;
}

/// Pure, unit-testable head-tracking + joystick spherical view controller for
/// YouTube 360° and VR180° rooms.
///
/// Combines:
/// - Real IMU head rotation deltas (`applyHeadDeltaRadians`, from `HeadTracker`)
/// - Manual touch-drag or joystick stick look (`applyManualLookDegrees`)
/// - Recenter zeroing (`recenter`)
/// - Format-aware yaw/pitch bounds (`360°` continuous wrap vs `180°` front dome)
/// - Horizon-lock comfort (`roll = 0°` by default to prevent motion sickness)
class VrYoutube360PoseEngine {
  VrYoutube360PoseEngine({
    VrYoutube360Format format = VrYoutube360Format.sphere360,
    double initialFovDeg = 95.0,
    bool horizonLock = true,
  }) {
    _format = format;
    _fovDeg = initialFovDeg.clamp(minFovDeg, maxFovDeg);
    _horizonLock = horizonLock;
  }

  static const double minFovDeg = 65.0;
  static const double maxFovDeg = 115.0;
  static const double defaultFovDeg = 95.0;
  static const List<double> fovPresets = [75.0, 95.0, 110.0];

  late VrYoutube360Format _format;
  double _yawDeg = 0.0; // signed degrees relative to forward center
  double _pitchDeg = 0.0;
  double _rollDeg = 0.0;
  late double _fovDeg;
  late bool _horizonLock;

  VrYoutube360Format get format => _format;
  double get signedYawDeg => _yawDeg;
  double get pitchDeg => _pitchDeg;
  double get rollDeg => _horizonLock ? 0.0 : _rollDeg;
  double get fovDeg => _fovDeg;
  bool get horizonLock => _horizonLock;

  void setFormat(VrYoutube360Format next) {
    _format = next;
    _clampBounds();
  }

  void setHorizonLock(bool enabled) {
    _horizonLock = enabled;
    if (enabled) _rollDeg = 0.0;
  }

  void setFov(double fovDeg) {
    if (!fovDeg.isFinite) return;
    _fovDeg = fovDeg.clamp(minFovDeg, maxFovDeg);
  }

  void cycleFovPreset() {
    for (final preset in fovPresets) {
      if (preset > _fovDeg + 2.0) {
        _fovDeg = preset;
        return;
      }
    }
    _fovDeg = fovPresets.first;
  }

  /// Applies incremental head rotation from VRlizate's `HeadTracker` (radians).
  void applyHeadDeltaRadians(
    double dYawRad,
    double dPitchRad, {
    double dRollRad = 0.0,
  }) {
    if (!dYawRad.isFinite || !dPitchRad.isFinite || !dRollRad.isFinite) return;
    const radToDeg = 180.0 / math.pi;
    // In YouTube's spherical player, increasing yaw rotates view LEFT (+CCW),
    // matching HeadTracker's +dTheta convention; pitch up is positive.
    _yawDeg += dYawRad * radToDeg;
    _pitchDeg += dPitchRad * radToDeg;
    if (!_horizonLock) {
      _rollDeg = (_rollDeg + dRollRad * radToDeg).clamp(-35.0, 35.0);
    }
    _clampBounds();
  }

  /// Applies absolute orientation from `HeadTracker.setOrientation` (radians).
  void setAbsoluteOrientationRadians(double yawRad, double pitchRad) {
    if (!yawRad.isFinite || !pitchRad.isFinite) return;
    const radToDeg = 180.0 / math.pi;
    _yawDeg = yawRad * radToDeg;
    _pitchDeg = pitchRad * radToDeg;
    _clampBounds();
  }

  /// Applies manual touch drag or joystick look deltas in degrees.
  void applyManualLookDegrees(double dYawDeg, double dPitchDeg) {
    if (!dYawDeg.isFinite || !dPitchDeg.isFinite) return;
    _yawDeg += dYawDeg;
    _pitchDeg += dPitchDeg;
    _clampBounds();
  }

  /// Applies continuous joystick stick look over frame time [dtSeconds].
  void applyStickLook({
    required double stickX,
    required double stickY,
    required double dtSeconds,
    double degreesPerSecond = 88.0,
    double deadzone = 0.14,
  }) {
    if (!dtSeconds.isFinite || dtSeconds <= 0) return;
    final clampedDt = dtSeconds.clamp(0.0, 0.1);
    final sx = stickX.abs() < deadzone ? 0.0 : stickX.clamp(-1.0, 1.0);
    final sy = stickY.abs() < deadzone ? 0.0 : stickY.clamp(-1.0, 1.0);
    if (sx == 0.0 && sy == 0.0) return;
    // Pushing stick right looks right (decreases YouTube CCW yaw).
    _yawDeg -= sx * degreesPerSecond * clampedDt;
    _pitchDeg += sy * (degreesPerSecond * 0.72) * clampedDt;
    _clampBounds();
  }

  void recenter() {
    _yawDeg = 0.0;
    _pitchDeg = 0.0;
    _rollDeg = 0.0;
  }

  VrYoutube360SphericalPose currentPose() {
    final normalizedYaw = ((_yawDeg % 360.0) + 360.0) % 360.0;
    return VrYoutube360SphericalPose(
      yawDeg: normalizedYaw,
      pitchDeg: _pitchDeg,
      rollDeg: _horizonLock ? 0.0 : _rollDeg,
      fovDeg: _fovDeg,
    );
  }

  void _clampBounds() {
    if (_format.wrapsYaw) {
      // Normalize into (-180, 180]
      _yawDeg = ((_yawDeg + 180.0) % 360.0 + 360.0) % 360.0 - 180.0;
    } else {
      _yawDeg = _yawDeg.clamp(-_format.maxYawDegrees, _format.maxYawDegrees);
    }
    _pitchDeg = _pitchDeg.clamp(
      -_format.maxPitchDegrees,
      _format.maxPitchDegrees,
    );
  }
}

/// Bounds WebView JS bridge traffic so spherical head-tracking stays butter
/// smooth without flooding Android/iOS platform channels.
class VrYoutube360BridgeThrottler {
  VrYoutube360BridgeThrottler({
    this.minInterval = const Duration(milliseconds: 28),
    this.minDeltaDegrees = 0.35,
  });

  final Duration minInterval;
  final double minDeltaDegrees;

  Duration? _lastSentAt;
  VrYoutube360SphericalPose? _lastSentPose;

  bool shouldDispatch(
    Duration elapsed,
    VrYoutube360SphericalPose candidate, {
    bool force = false,
  }) {
    if (force || _lastSentAt == null || _lastSentPose == null) {
      _lastSentAt = elapsed;
      _lastSentPose = candidate;
      return true;
    }
    if (elapsed - _lastSentAt! < minInterval) {
      return false;
    }
    if (candidate.maxDeltaFrom(_lastSentPose!) < minDeltaDegrees) {
      return false;
    }
    _lastSentAt = elapsed;
    _lastSentPose = candidate;
    return true;
  }

  void reset() {
    _lastSentAt = null;
    _lastSentPose = null;
  }
}
