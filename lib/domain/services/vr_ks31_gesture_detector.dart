import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../models/vr_ks31_controller_standard.dart';
import '../models/vr_verified_controller_profile.dart';

/// Target motor(s) for hardware controller haptics on Android 12+ (`vibratorManager`).
enum VrHapticHand {
  left('left'),
  right('right'),
  both('both');

  const VrHapticHand(this.wireName);
  final String wireName;
}

/// Official VRlizate SDK v1 tactile haptic patterns (modeled after OpenXR /
/// Meta Quest Touch Plus tactile grammar, mapped cleanly to LinYuvo KS31-04
/// dual independent motors and Two Devices fallback).
enum VrHapticPattern {
  /// Crisp subtle tick when the 3D laser ray hovers over an interactive UI card or portal.
  hoverTick(
    durationMs: 18,
    amplitude: 85,
    defaultHand: VrHapticHand.right,
  ),

  /// Crisp tactile click when confirming/firing (`R` or `A`).
  uiConfirm(
    durationMs: 30,
    amplitude: 165,
    defaultHand: VrHapticHand.right,
  ),

  /// Clean mechanical click when toggling or latching the 3D laser (`ZR`).
  laserToggle(
    durationMs: 26,
    amplitude: 130,
    defaultHand: VrHapticHand.right,
  ),

  /// Soft rising double-pulse on the left controller confirming Itzli IA is listening.
  voiceReady(
    durationMs: 48,
    amplitude: 145,
    timings: <int>[0, 24, 42, 32],
    amplitudes: <int>[0, 115, 0, 175],
    defaultHand: VrHapticHand.left,
  ),

  /// Balanced dual-hand pulse when opening/closing Menú VRlizate (`+`) or Ajustes (`−`).
  menuToggle(
    durationMs: 24,
    amplitude: 120,
    defaultHand: VrHapticHand.both,
  ),

  /// Solid tactile grab impulse (`SL Der` / `L` / `ZL` grip).
  grab(
    durationMs: 44,
    amplitude: 190,
    defaultHand: VrHapticHand.right,
  ),

  /// Crisp melee swing / light shot / sword parry pulse.
  impactLight(
    durationMs: 58,
    amplitude: 215,
    defaultHand: VrHapticHand.right,
  ),

  /// Heavy hit / collision / boss impact rumble across both hands.
  impactHeavy(
    durationMs: 140,
    amplitude: 255,
    timings: <int>[0, 75, 26, 62],
    amplitudes: <int>[0, 255, 0, 210],
    defaultHand: VrHapticHand.both,
  );

  const VrHapticPattern({
    required this.durationMs,
    required this.amplitude,
    required this.defaultHand,
    this.timings,
    this.amplitudes,
  });

  final int durationMs;
  final int amplitude;
  final VrHapticHand defaultHand;
  final List<int>? timings;
  final List<int>? amplitudes;
}

/// High-level 3D motion gestures inferred from the LinYuvo KS31-04 Dual-IMU
/// (6-axis Gyroscope + Accelerometer on Left & Right controllers).
enum VrKs31GestureType {
  /// Left controller twisted inward (`105°..175°` roll) to peek at a virtual
  /// wrist-watch HUD (time, Left/Right battery %, Itzli IA & Passthrough).
  wristWatchPeek,

  /// Rapid oscillating flick (`shake`) of Left or Right controller (reload, undo, clear Air Paint).
  shake,

  /// High-velocity directional slash (`swing`) for melee combat, throws, or sports.
  swing,

  /// Left controller raised vertically in front of the chest (shield guard).
  raiseGuard,

  /// Two-hand spread/pinch scale ratio derived from dual-hand distance change.
  twoHandScale,
}

/// Immutable event emitted by [VrKs31GestureDetector].
@immutable
class VrKs31GestureEvent {
  const VrKs31GestureEvent({
    required this.type,
    required this.hand,
    required this.timestamp,
    this.active = true,
    this.intensity = 1.0,
    this.scaleRatio = 1.0,
    this.direction,
  });

  final VrKs31GestureType type;
  final VrControllerHand hand;
  final DateTime timestamp;

  /// For sustained state gestures (`wristWatchPeek`, `raiseGuard`), `true` on
  /// enter and `false` on exit. For one-shot gestures (`shake`, `swing`), `true`.
  final bool active;

  /// Normalized intensity in `(0..1]` (e.g. swing speed or shake vigor).
  final double intensity;

  /// Relative two-hand scale multiplier for [VrKs31GestureType.twoHandScale].
  final double scaleRatio;

  /// Unit swing direction vector in canonical VR space (when `type == swing`).
  final vm.Vector3? direction;
}

/// Pure-Dart Dual-IMU 6-axis motion gesture detector for the official
/// **VRlizate LinYuvo KS31-04 Standard**.
class VrKs31GestureDetector {
  VrKs31GestureDetector({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final StreamController<VrKs31GestureEvent> _events =
      StreamController<VrKs31GestureEvent>.broadcast();

  Stream<VrKs31GestureEvent> get stream => _events.stream;

  // Wrist-watch peek state (Left hand)
  bool _wristWatchActive = false;
  DateTime? _wristWatchEnterCandidateAt;
  DateTime? _wristWatchExitCandidateAt;

  // Raise-guard shield state (Left hand)
  bool _guardActive = false;
  DateTime? _guardEnterCandidateAt;

  // Shake state per hand (two opposite high-rate spikes within 360 ms)
  int _leftShakeSign = 0;
  DateTime? _leftShakeFirstSpikeAt;
  DateTime? _leftLastShakeAt;
  int _rightShakeSign = 0;
  DateTime? _rightShakeFirstSpikeAt;
  DateTime? _rightLastShakeAt;

  // Swing cooldown per hand
  DateTime? _leftLastSwingAt;
  DateTime? _rightLastSwingAt;

  // Two-hand pinch-scale baseline
  double? _scaleBaselineMeters;
  double _lastScaleRatio = 1.0;

  bool get isWristWatchPeekActive => _wristWatchActive;
  bool get isGuardRaised => _guardActive;
  double get currentTwoHandScaleRatio => _lastScaleRatio;

  static const double _radToDeg = 180.0 / math.pi;

  /// Ingests one Dual-IMU sample alongside the latest fused [spatial] snapshot
  /// and returns any newly triggered [VrKs31GestureEvent]s.
  List<VrKs31GestureEvent> ingestSample({
    required VrControllerHand hand,
    required double gyroX,
    required double gyroY,
    required double gyroZ,
    required VrDualHandSpatialState spatial,
    bool twoHandScaleArmed = false,
  }) {
    final now = _clock();
    final emitted = <VrKs31GestureEvent>[];

    void emit(VrKs31GestureEvent e) {
      emitted.add(e);
      if (!_events.isClosed) {
        _events.add(e);
      }
    }

    final gyroMag = math.sqrt(gyroX * gyroX + gyroY * gyroY + gyroZ * gyroZ);

    // 1) Shake detection (rapid opposing twist/flick > 6.5 rad/s within 360 ms)
    const shakeThreshold = 6.5;
    final dominantAxis = gyroY.abs() >= gyroZ.abs() ? gyroY : gyroZ;
    if (dominantAxis.abs() >= shakeThreshold) {
      final sign = dominantAxis >= 0 ? 1 : -1;
      if (hand == VrControllerHand.left) {
        final cooldownOk =
            _leftLastShakeAt == null ||
            now.difference(_leftLastShakeAt!) >=
                const Duration(milliseconds: 650);
        if (cooldownOk) {
          if (_leftShakeSign != 0 &&
              _leftShakeSign != sign &&
              _leftShakeFirstSpikeAt != null &&
              now.difference(_leftShakeFirstSpikeAt!) <=
                  const Duration(milliseconds: 360)) {
            _leftShakeSign = 0;
            _leftShakeFirstSpikeAt = null;
            _leftLastShakeAt = now;
            emit(
              VrKs31GestureEvent(
                type: VrKs31GestureType.shake,
                hand: VrControllerHand.left,
                timestamp: now,
                intensity: (dominantAxis.abs() / 12.0).clamp(0.35, 1.0),
              ),
            );
          } else {
            _leftShakeSign = sign;
            _leftShakeFirstSpikeAt = now;
          }
        }
      } else if (hand == VrControllerHand.right) {
        final cooldownOk =
            _rightLastShakeAt == null ||
            now.difference(_rightLastShakeAt!) >=
                const Duration(milliseconds: 650);
        if (cooldownOk) {
          if (_rightShakeSign != 0 &&
              _rightShakeSign != sign &&
              _rightShakeFirstSpikeAt != null &&
              now.difference(_rightShakeFirstSpikeAt!) <=
                  const Duration(milliseconds: 360)) {
            _rightShakeSign = 0;
            _rightShakeFirstSpikeAt = null;
            _rightLastShakeAt = now;
            emit(
              VrKs31GestureEvent(
                type: VrKs31GestureType.shake,
                hand: VrControllerHand.right,
                timestamp: now,
                intensity: (dominantAxis.abs() / 12.0).clamp(0.35, 1.0),
              ),
            );
          } else {
            _rightShakeSign = sign;
            _rightShakeFirstSpikeAt = now;
          }
        }
      }
    }

    // 2) Directional Sword/Melee Swing (calibrated per hand so natural walking
    //    sway on the left shield hand never spams false bash/throw triggers).
    final swingThreshold = hand == VrControllerHand.left ? 8.4 : 6.8;
    final swingCooldown = hand == VrControllerHand.left
        ? const Duration(milliseconds: 750)
        : const Duration(milliseconds: 380);
    if (gyroMag >= swingThreshold &&
        (hand == VrControllerHand.left || hand == VrControllerHand.right)) {
      final lastSwing = hand == VrControllerHand.left
          ? _leftLastSwingAt
          : _rightLastSwingAt;
      final inShake = emitted.any((e) => e.type == VrKs31GestureType.shake);
      if (!inShake &&
          (lastSwing == null || now.difference(lastSwing) >= swingCooldown)) {
        if (hand == VrControllerHand.left) {
          _leftLastSwingAt = now;
        } else {
          _rightLastSwingAt = now;
        }
        final dir = vm.Vector3(-gyroY, gyroX, gyroZ);
        if (dir.length2 > 1e-6) dir.normalize();
        emit(
          VrKs31GestureEvent(
            type: VrKs31GestureType.swing,
            hand: hand,
            timestamp: now,
            intensity: ((gyroMag - swingThreshold) / 8.0 + 0.35).clamp(0.35, 1.0),
            direction: dir,
          ),
        );
      }
    }

    // 3) Left-hand Wrist-Watch Peek (roll twisted 100°..175° toward eyes, steady)
    if (hand == VrControllerHand.left && spatial.leftHand.imuActive) {
      final rollDeg = spatial.leftHand.rollRad.abs() * _radToDeg;
      final pitchDeg = spatial.leftHand.pitchRad * _radToDeg;
      final inPeekZone =
          rollDeg >= 100.0 &&
          rollDeg <= 175.0 &&
          pitchDeg >= -25.0 &&
          pitchDeg <= 55.0 &&
          gyroMag < 3.0;
      if (!_wristWatchActive) {
        if (inPeekZone) {
          _wristWatchEnterCandidateAt ??= now;
          if (now.difference(_wristWatchEnterCandidateAt!) >=
              const Duration(milliseconds: 180)) {
            _wristWatchActive = true;
            _wristWatchEnterCandidateAt = null;
            _wristWatchExitCandidateAt = null;
            emit(
              VrKs31GestureEvent(
                type: VrKs31GestureType.wristWatchPeek,
                hand: VrControllerHand.left,
                timestamp: now,
                active: true,
              ),
            );
          }
        } else {
          _wristWatchEnterCandidateAt = null;
        }
      } else {
        final outOfPeekZone = rollDeg < 82.0 || pitchDeg < -40.0;
        if (outOfPeekZone) {
          _wristWatchExitCandidateAt ??= now;
          if (now.difference(_wristWatchExitCandidateAt!) >=
              const Duration(milliseconds: 160)) {
            _wristWatchActive = false;
            _wristWatchExitCandidateAt = null;
            emit(
              VrKs31GestureEvent(
                type: VrKs31GestureType.wristWatchPeek,
                hand: VrControllerHand.left,
                timestamp: now,
                active: false,
              ),
            );
          }
        } else {
          _wristWatchExitCandidateAt = null;
        }
      }

      // 4) Raise-Guard Shield Pose (Left controller raised vertical pitch > 50°, steady)
      final inGuardZone = pitchDeg >= 50.0 && rollDeg < 70.0 && gyroMag < 2.6;
      if (!_guardActive) {
        if (inGuardZone) {
          _guardEnterCandidateAt ??= now;
          if (now.difference(_guardEnterCandidateAt!) >=
              const Duration(milliseconds: 160)) {
            _guardActive = true;
            _guardEnterCandidateAt = null;
            emit(
              VrKs31GestureEvent(
                type: VrKs31GestureType.raiseGuard,
                hand: VrControllerHand.left,
                timestamp: now,
                active: true,
              ),
            );
          }
        } else {
          _guardEnterCandidateAt = null;
        }
      } else if (pitchDeg < 34.0) {
        _guardActive = false;
        emit(
          VrKs31GestureEvent(
            type: VrKs31GestureType.raiseGuard,
            hand: VrControllerHand.left,
            timestamp: now,
            active: false,
          ),
        );
      }
    }

    // 5) Two-Hand Pinch / Spread Scale (when armed via dual grips)
    if (twoHandScaleArmed && spatial.hasDualImuStreaming) {
      final span = spatial.interControllerDistanceMeters.clamp(0.10, 1.30);
      _scaleBaselineMeters ??= span;
      final ratio = (span / _scaleBaselineMeters!).clamp(0.45, 2.60);
      if ((ratio - _lastScaleRatio).abs() >= 0.03) {
        _lastScaleRatio = ratio;
        emit(
          VrKs31GestureEvent(
            type: VrKs31GestureType.twoHandScale,
            hand: VrControllerHand.none,
            timestamp: now,
            active: true,
            scaleRatio: ratio,
          ),
        );
      }
    } else if (_scaleBaselineMeters != null) {
      _scaleBaselineMeters = null;
      _lastScaleRatio = 1.0;
    }

    return emitted;
  }

  void reset() {
    _wristWatchActive = false;
    _wristWatchEnterCandidateAt = null;
    _wristWatchExitCandidateAt = null;
    _guardActive = false;
    _guardEnterCandidateAt = null;
    _leftShakeSign = _rightShakeSign = 0;
    _leftShakeFirstSpikeAt = _rightShakeFirstSpikeAt = null;
    _leftLastShakeAt = _rightLastShakeAt = null;
    _leftLastSwingAt = _rightLastSwingAt = null;
    _scaleBaselineMeters = null;
    _lastScaleRatio = 1.0;
  }

  void dispose() {
    unawaited(_events.close());
  }
}
