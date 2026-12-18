import 'dart:math' as math;

import 'package:vector_math/vector_math.dart' as vm;

import '../models/vr_ks31_controller_standard.dart';
import '../models/vr_verified_controller_profile.dart';

class _SingleHandImuFilter {
  _SingleHandImuFilter(this.hand);

  final VrControllerHand hand;

  double pitchRad = 0.0;
  double yawRad = 0.0;
  double rollRad = 0.0;
  double _yawZeroOffset = 0.0;
  double _pitchZeroOffset = 0.0;
  bool imuActive = false;
  bool hasAccelerometer = false;
  int sampleCount = 0;

  static const double _maxPitchRad = 1.35; // ~77 deg
  static const double _maxYawRad = 2.6; // ~149 deg before clamp
  static const double _complementaryAlpha = 0.96;

  void ingest({
    required double gyroX,
    required double gyroY,
    required double gyroZ,
    required double dtSeconds,
    double accelX = 0.0,
    double accelY = 0.0,
    double accelZ = 0.0,
    bool hasAccel = false,
  }) {
    final dt = dtSeconds.clamp(0.0, 0.05);
    if (dt <= 0.0) return;

    imuActive = true;
    sampleCount++;

    // Integrate 3-axis gyroscope rates (rad/s).
    // Android InputDevice sensor convention on Nintendo Joy-Con / KS31:
    // +X = pitch up, +Y = counter-clockwise yaw (left), +Z = roll.
    pitchRad = (pitchRad + gyroX * dt).clamp(-_maxPitchRad, _maxPitchRad);
    yawRad = (yawRad - gyroY * dt).clamp(-_maxYawRad, _maxYawRad);
    rollRad = _wrapAngle(rollRad + gyroZ * dt);

    // 6-axis complementary gravity stabilization (zero pitch/roll drift)
    // whenever accelerometer magnitude is close to 1g (9.81 m/s²).
    if (hasAccel) {
      hasAccelerometer = true;
      final norm = math.sqrt(
        accelX * accelX + accelY * accelY + accelZ * accelZ,
      );
      if (norm >= 6.5 && norm <= 13.2) {
        final nx = accelX / norm;
        final ny = accelY / norm;
        final nz = accelZ / norm;
        final accelPitch = math
            .atan2(ny, math.sqrt(nx * nx + nz * nz))
            .clamp(-_maxPitchRad, _maxPitchRad);
        final accelRoll = math.atan2(-nx, nz);

        if (sampleCount == 1) {
          pitchRad = accelPitch;
          rollRad = accelRoll;
        } else {
          pitchRad =
              _complementaryAlpha * pitchRad +
              (1.0 - _complementaryAlpha) * accelPitch;
          rollRad = _lerpAngle(rollRad, accelRoll, 1.0 - _complementaryAlpha);
        }
      }
    }
  }

  double get relativePitchRad =>
      (pitchRad - _pitchZeroOffset).clamp(-_maxPitchRad, _maxPitchRad);
  double get relativeYawRad =>
      (yawRad - _yawZeroOffset).clamp(-_maxYawRad, _maxYawRad);

  void recenter() {
    _yawZeroOffset = yawRad;
    _pitchZeroOffset = pitchRad;
  }

  void reset() {
    pitchRad = 0.0;
    yawRad = 0.0;
    rollRad = 0.0;
    _yawZeroOffset = 0.0;
    _pitchZeroOffset = 0.0;
    imuActive = false;
    hasAccelerometer = false;
    sampleCount = 0;
  }

  vm.Quaternion buildQuaternion() {
    final q = vm.Quaternion.identity();
    q.setEuler(relativeYawRad, relativePitchRad, rollRad);
    return q;
  }

  /// Ergonomic shoulder-elbow-forearm head-relative hand estimate (in meters,
  /// `+X` right, `+Y` up, `-Z` forward).
  vm.Vector3 estimateHeadRelativePosition({
    required double halfShoulderSpanMeters,
    double forearmLengthMeters = 0.32,
  }) {
    final sideSign = hand == VrControllerHand.left ? -1.0 : 1.0;
    final shoulderX = sideSign * halfShoulderSpanMeters;
    const shoulderY = -0.22;
    const shoulderZ = -0.04;

    final yaw = relativeYawRad * 0.55;
    final pitch = relativePitchRad * 0.65;
    final cosPitch = math.cos(pitch);
    final handX = shoulderX + math.sin(yaw) * cosPitch * forearmLengthMeters;
    final handY = shoulderY + math.sin(pitch) * forearmLengthMeters - 0.06;
    final handZ = shoulderZ - math.cos(yaw) * cosPitch * forearmLengthMeters;
    return vm.Vector3(handX, handY, handZ);
  }

  static double _wrapAngle(double rad) {
    var a = rad;
    while (a > math.pi) {
      a -= 2 * math.pi;
    }
    while (a < -math.pi) {
      a += 2 * math.pi;
    }
    return a;
  }

  static double _lerpAngle(double from, double to, double t) {
    final delta = _wrapAngle(to - from);
    return _wrapAngle(from + delta * t);
  }
}

/// Real-time Dual-IMU 6-axis complementary fusion + inter-controller distance
/// estimator for the official **LinYuvo KS31 Dual-Hand Standard**.
///
/// Combines:
/// 1. Simultaneous Left + Right 6-axis IMU streams (Gyroscope + Accelerometer
///    gravity pitch/roll lock with zero drift).
/// 2. Biomechanical shoulder-forearm kinematic distance estimate when hands are
///    outside the smartphone camera's field of view.
/// 3. Smooth optical fusion when `VrRgbRingControllerTracker` (from
///    `vrlizate_tracking`) detects both glowing KS31 RGB analog stick LED rings
///    through the visor's rear camera.
class VrDualHandImuFusion {
  VrDualHandImuFusion({
    DateTime Function()? clock,
    double initialSpanMeters = VrKs31StandardSpec.defaultRestingSpanMeters,
  }) : _clock = clock ?? DateTime.now,
       _calibratedSpanMeters = initialSpanMeters.clamp(0.14, 0.85),
       _fusedDistanceMeters = initialSpanMeters.clamp(0.14, 0.85);

  final DateTime Function() _clock;
  final _SingleHandImuFilter _left = _SingleHandImuFilter(
    VrControllerHand.left,
  );
  final _SingleHandImuFilter _right = _SingleHandImuFilter(
    VrControllerHand.right,
  );

  double _calibratedSpanMeters;
  double _fusedDistanceMeters;
  VrControllerDistanceSource _distanceSource =
      VrControllerDistanceSource.calibratedDefault;

  // Latest optical RGB ring measurement (from visor rear camera)
  double? _opticalDistanceMeters;
  vm.Vector3? _opticalLeftPos;
  vm.Vector3? _opticalRightPos;
  double _opticalConfidence = 0.0;
  DateTime? _opticalTimestamp;

  /// Maximum age before an optical RGB ring observation decays back to
  /// pure biomechanical Dual-IMU estimation.
  static const Duration opticalFreshnessWindow = Duration(milliseconds: 450);

  double get calibratedRestingSpanMeters => _calibratedSpanMeters;
  double get interControllerDistanceMeters => _fusedDistanceMeters;
  VrControllerDistanceSource get distanceSource => _distanceSource;
  bool get leftImuActive => _left.imuActive;
  bool get rightImuActive => _right.imuActive;
  bool get hasDualImu => _left.imuActive && _right.imuActive;

  /// Ingests one 6-axis IMU sample from either the Left or Right KS31 half.
  void ingestSample({
    required VrControllerHand hand,
    required double gyroX,
    required double gyroY,
    required double gyroZ,
    required double dtSeconds,
    double accelX = 0.0,
    double accelY = 0.0,
    double accelZ = 0.0,
    bool hasAccel = false,
  }) {
    final target = hand == VrControllerHand.left ? _left : _right;
    target.ingest(
      gyroX: gyroX,
      gyroY: gyroY,
      gyroZ: gyroZ,
      dtSeconds: dtSeconds,
      accelX: accelX,
      accelY: accelY,
      accelZ: accelZ,
      hasAccel: hasAccel,
    );
    _recomputeDistance();
  }

  /// Applies an optical measurement produced by tracking both illuminated KS31
  /// RGB analog stick LED rings (`24.5 mm` diameter) via the visor rear camera.
  void applyOpticalObservation({
    required double distanceMeters,
    required double confidence,
    vm.Vector3? leftPositionMeters,
    vm.Vector3? rightPositionMeters,
    DateTime? timestamp,
  }) {
    if (!distanceMeters.isFinite || !confidence.isFinite) return;
    final clampedDist = distanceMeters.clamp(0.05, 1.60);
    final clampedConf = confidence.clamp(0.0, 1.0);
    if (clampedConf < 0.20) return;

    _opticalDistanceMeters = clampedDist;
    _opticalLeftPos = leftPositionMeters?.clone();
    _opticalRightPos = rightPositionMeters?.clone();
    _opticalConfidence = clampedConf;
    _opticalTimestamp = timestamp ?? _clock();
    _recomputeDistance();
  }

  /// Recenters both hands' yaw and pitch references (`R3` button).
  void recenter() {
    _left.recenter();
    _right.recenter();
    _recomputeDistance();
  }

  /// Calibrates the user's natural shoulder/resting inter-controller separation
  /// (`L3 + R3` chord). Uses live optical RGB ring distance when available;
  /// otherwise resets to the ergonomic default (`34 cm`) and recenters IMUs.
  double calibrateSpanFromCurrentPose() {
    if (_isOpticalFresh() && _opticalDistanceMeters != null) {
      _calibratedSpanMeters = _opticalDistanceMeters!.clamp(0.14, 0.85);
    } else {
      _calibratedSpanMeters = VrKs31StandardSpec.defaultRestingSpanMeters;
    }
    _left.recenter();
    _right.recenter();
    _recomputeDistance();
    return _calibratedSpanMeters;
  }

  /// Computes head-relative 2D laser pointer offsets (`-range..+range`) from
  /// the requested hand's gravity-stabilized 6-axis orientation.
  ({double laserX, double laserY}) computeLaserOffset({
    VrControllerHand hand = VrControllerHand.right,
    required double sensitivity,
    required double rangeX,
    required double rangeY,
    bool invertY = false,
  }) {
    final src = (hand == VrControllerHand.left && _left.imuActive)
        ? _left
        : (_right.imuActive ? _right : _left);
    final dySign = invertY ? -1.0 : 1.0;
    final lx = (src.relativeYawRad * sensitivity).clamp(-rangeX, rangeX);
    final ly = (src.relativePitchRad * sensitivity * dySign).clamp(
      -rangeY,
      rangeY,
    );
    return (laserX: lx, laserY: ly);
  }

  /// Builds an immutable snapshot of both hands' 6-axis poses, head-relative
  /// positions, and live inter-controller distance.
  VrDualHandSpatialState snapshot({
    bool laserActive = false,
    bool laserHeld = false,
    bool laserLatched = false,
    VrControllerHand laserHand = VrControllerHand.right,
    double laserX = 0.0,
    double laserY = 0.0,
    bool leftGripPressed = false,
    bool rightGripPressed = false,
    bool sprintHeld = false,
    bool passthroughToggled = false,
    VrKs31Button? lastButton,
    VrKs31Action? lastAction,
  }) {
    _recomputeDistance();
    final halfSpan = _calibratedSpanMeters * 0.5;
    final freshOptical = _isOpticalFresh();
    final leftPos = (freshOptical && _opticalLeftPos != null)
        ? _opticalLeftPos!.clone()
        : _left.estimateHeadRelativePosition(halfShoulderSpanMeters: halfSpan);
    final rightPos = (freshOptical && _opticalRightPos != null)
        ? _opticalRightPos!.clone()
        : _right.estimateHeadRelativePosition(halfShoulderSpanMeters: halfSpan);

    return VrDualHandSpatialState(
      leftHand: VrHandPose6Dof(
        hand: VrControllerHand.left,
        orientation: _left.buildQuaternion(),
        pitchRad: _left.relativePitchRad,
        yawRad: _left.relativeYawRad,
        rollRad: _left.rollRad,
        headRelativePositionMeters: leftPos,
        imuActive: _left.imuActive,
        hasAccelerometer: _left.hasAccelerometer,
        sampleCount: _left.sampleCount,
      ),
      rightHand: VrHandPose6Dof(
        hand: VrControllerHand.right,
        orientation: _right.buildQuaternion(),
        pitchRad: _right.relativePitchRad,
        yawRad: _right.relativeYawRad,
        rollRad: _right.rollRad,
        headRelativePositionMeters: rightPos,
        imuActive: _right.imuActive,
        hasAccelerometer: _right.hasAccelerometer,
        sampleCount: _right.sampleCount,
      ),
      interControllerDistanceMeters: _fusedDistanceMeters,
      calibratedRestingSpanMeters: _calibratedSpanMeters,
      distanceSource: _distanceSource,
      opticalConfidence: freshOptical ? _opticalConfidence : 0.0,
      laserActive: laserActive,
      laserHeld: laserHeld,
      laserLatched: laserLatched,
      laserHand: laserHand,
      laserX: laserX,
      laserY: laserY,
      leftGripPressed: leftGripPressed,
      rightGripPressed: rightGripPressed,
      sprintHeld: sprintHeld,
      passthroughToggled: passthroughToggled,
      lastButton: lastButton,
      lastAction: lastAction,
    );
  }

  /// Clears all integrated poses and optical cache (keeps calibrated span).
  void reset() {
    _left.reset();
    _right.reset();
    _opticalDistanceMeters = null;
    _opticalLeftPos = null;
    _opticalRightPos = null;
    _opticalConfidence = 0.0;
    _opticalTimestamp = null;
    _fusedDistanceMeters = _calibratedSpanMeters;
    _distanceSource = VrControllerDistanceSource.calibratedDefault;
  }

  bool _isOpticalFresh() {
    final ts = _opticalTimestamp;
    if (ts == null || _opticalDistanceMeters == null) return false;
    final age = _clock().difference(ts);
    return !age.isNegative && age <= opticalFreshnessWindow;
  }

  void _recomputeDistance() {
    final halfSpan = _calibratedSpanMeters * 0.5;
    final leftPos = _left.estimateHeadRelativePosition(
      halfShoulderSpanMeters: halfSpan,
    );
    final rightPos = _right.estimateHeadRelativePosition(
      halfShoulderSpanMeters: halfSpan,
    );
    final bioDistance = leftPos.distanceTo(rightPos).clamp(0.06, 1.40);

    if (_isOpticalFresh() && _opticalDistanceMeters != null) {
      final opticalDist = _opticalDistanceMeters!;
      final conf = _opticalConfidence;
      final blend = (0.25 + 0.55 * conf).clamp(0.25, 0.85);
      _fusedDistanceMeters =
          (_fusedDistanceMeters * (1.0 - blend) + opticalDist * blend).clamp(
            0.05,
            1.60,
          );
      _distanceSource = conf >= 0.65
          ? VrControllerDistanceSource.opticalRgbRing
          : VrControllerDistanceSource.fused;
      return;
    }

    if (_left.imuActive || _right.imuActive) {
      // Smooth exponential filter prevents jumps when transitioning from
      // optical camera lock back to biomechanical Dual-IMU tracking.
      _fusedDistanceMeters = (_fusedDistanceMeters * 0.7 + bioDistance * 0.3)
          .clamp(0.06, 1.40);
      _distanceSource = VrControllerDistanceSource.biomechanical;
    } else {
      _fusedDistanceMeters = _calibratedSpanMeters;
      _distanceSource = VrControllerDistanceSource.calibratedDefault;
    }
  }
}
