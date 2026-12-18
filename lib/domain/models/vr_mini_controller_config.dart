import 'package:flutter/foundation.dart';

import '../../utils/enums/vr_hardware_controller_kind.dart';
import '../../utils/enums/vr_mini_controller_mode.dart';
import 'vr_ks31_controller_standard.dart';

/// Persisted user configuration for external Bluetooth/USB VR controllers
/// (mini 1-stick remotes, PS4/PS5/Xbox/8BitDo dual-stick gamepads, and 3DoF
/// gyroscope air mice).
@immutable
class VrMiniControllerConfig {
  const VrMiniControllerConfig({
    this.mode = VrMiniControllerMode.retroGamepad,
    this.autoDetectProfile = true,
    this.useGyroPointer = true,
    this.gyroSensitivity = 0.85,
    this.airMouseSensitivity = 0.0045,
    this.rotateStick90Ccw = false,
    this.invertX = false,
    this.invertY = false,
    this.swapTriggers = false,
    this.vrParkVolumeButtons = false,
    this.vrParkShortcuts = true,
    this.stickDeadzone = 0.16,
    this.pointerRangeX = 0.78,
    this.pointerRangeY = 0.62,
    this.splitHoldRForLaser = true,
    this.unswapNintendoFaceButtons = true,
  });

  /// Mini-controller mode used for 1-stick VR remotes (or when
  /// [autoDetectProfile] is disabled).
  final VrMiniControllerMode mode;

  /// When true (default), VRlizate automatically adapts mappings to the
  /// detected controller hardware (Dual-Stick + 6-axis Gyro, Dual-Stick
  /// Standard, Air Mouse 3DoF, or Mini 1-Stick).
  final bool autoDetectProfile;

  /// Enables 3DoF head-relative laser aiming whenever a connected controller
  /// exposes a real hardware gyroscope (PS4/PS5/Switch/4827 Pro) or Air Mouse.
  final bool useGyroPointer;

  /// Angular integration gain for external controller gyroscopes (rad -> laser).
  final double gyroSensitivity;

  /// Delta-pixel gain for Bluetooth 3DoF Air Mouse / ring pointers.
  final double airMouseSensitivity;

  /// Rotates stick axes and 4-button diamond 90° counter-clockwise in
  /// [VrMiniControllerMode.retroGamepad]. Enable when the physical VR Box
  /// remote stays in vertical `@+C` firmware mode while held horizontally with
  /// the stick in the left hand and the 4 buttons in the right hand.
  final bool rotateStick90Ccw;

  /// Inverts the horizontal stick / laser axis (Left ↔ Right).
  final bool invertX;

  /// Inverts the vertical stick axis (+Y / -Y).
  final bool invertY;

  /// Swaps primary/secondary rear triggers (`R1`/`R2` vs `L1`/`L2`).
  final bool swapTriggers;

  /// Some VR-PARK modes send volume keys from two buttons, others from the
  /// rocker. Only use them for confirm/back when explicitly chosen.
  final bool vrParkVolumeButtons;

  /// Shortcuts for remotes sharing the stick with a mouse HID profile.
  final bool vrParkShortcuts;

  /// Radial deadzone applied before mapping analog axes.
  final double stickDeadzone;

  /// Maximum horizontal head-relative laser span in pointer/gyro modes.
  final double pointerRangeX;

  /// Maximum vertical head-relative laser span in pointer/gyro modes.
  final double pointerRangeY;

  /// Official VRlizate KS31 Dual-Hand laser rule: when `true` (default),
  /// holding `R` activates the 3DoF gyro laser immediately (0 ms) and releasing
  /// `R` hides it (double-tapping `R` latches laser ON/OFF). Set `false` for
  /// always-on gyro aiming.
  final bool splitHoldRForLaser;

  /// When `true` (default), inverts Android's `Vendor_057e_Product_2007.kl`
  /// Xbox remap on split Joy-Con / LinYuvo KS31 controllers so `A/B/X/Y` match
  /// the physical letters printed on the controller.
  final bool unswapNintendoFaceButtons;

  VrMiniControllerConfig copyWith({
    VrMiniControllerMode? mode,
    bool? autoDetectProfile,
    bool? useGyroPointer,
    double? gyroSensitivity,
    double? airMouseSensitivity,
    bool? rotateStick90Ccw,
    bool? invertX,
    bool? invertY,
    bool? swapTriggers,
    bool? vrParkVolumeButtons,
    bool? vrParkShortcuts,
    double? stickDeadzone,
    double? pointerRangeX,
    double? pointerRangeY,
    bool? splitHoldRForLaser,
    bool? unswapNintendoFaceButtons,
  }) => VrMiniControllerConfig(
    mode: mode ?? this.mode,
    autoDetectProfile: autoDetectProfile ?? this.autoDetectProfile,
    useGyroPointer: useGyroPointer ?? this.useGyroPointer,
    gyroSensitivity: (gyroSensitivity ?? this.gyroSensitivity).clamp(0.2, 2.5),
    airMouseSensitivity: (airMouseSensitivity ?? this.airMouseSensitivity)
        .clamp(0.001, 0.02),
    rotateStick90Ccw: rotateStick90Ccw ?? this.rotateStick90Ccw,
    invertX: invertX ?? this.invertX,
    invertY: invertY ?? this.invertY,
    swapTriggers: swapTriggers ?? this.swapTriggers,
    vrParkVolumeButtons: vrParkVolumeButtons ?? this.vrParkVolumeButtons,
    vrParkShortcuts: vrParkShortcuts ?? this.vrParkShortcuts,
    stickDeadzone: (stickDeadzone ?? this.stickDeadzone).clamp(0.02, 0.45),
    pointerRangeX: (pointerRangeX ?? this.pointerRangeX).clamp(0.25, 1.0),
    pointerRangeY: (pointerRangeY ?? this.pointerRangeY).clamp(0.25, 1.0),
    splitHoldRForLaser: splitHoldRForLaser ?? this.splitHoldRForLaser,
    unswapNintendoFaceButtons:
        unswapNintendoFaceButtons ?? this.unswapNintendoFaceButtons,
  );

  Map<String, dynamic> toJson() => {
    'schemaVersion': 3,
    'mode': mode.id,
    'autoDetectProfile': autoDetectProfile,
    'useGyroPointer': useGyroPointer,
    'gyroSensitivity': gyroSensitivity,
    'airMouseSensitivity': airMouseSensitivity,
    'rotateStick90Ccw': rotateStick90Ccw,
    'invertX': invertX,
    'invertY': invertY,
    'swapTriggers': swapTriggers,
    'vrParkVolumeButtons': vrParkVolumeButtons,
    'vrParkShortcuts': vrParkShortcuts,
    'stickDeadzone': stickDeadzone,
    'pointerRangeX': pointerRangeX,
    'pointerRangeY': pointerRangeY,
    'splitHoldRForLaser': splitHoldRForLaser,
    'unswapNintendoFaceButtons': unswapNintendoFaceButtons,
  };

  factory VrMiniControllerConfig.fromJson(Map<String, dynamic> json) {
    double readNum(String key, double fallback, double min, double max) {
      final raw = json[key];
      if (raw is num && raw.isFinite) {
        return raw.toDouble().clamp(min, max);
      }
      return fallback;
    }

    return VrMiniControllerConfig(
      mode: VrMiniControllerMode.fromId(json['mode'] as String?),
      autoDetectProfile: json['autoDetectProfile'] != false,
      useGyroPointer: json['useGyroPointer'] != false,
      gyroSensitivity: readNum('gyroSensitivity', 0.85, 0.2, 2.5),
      airMouseSensitivity: readNum('airMouseSensitivity', 0.0045, 0.001, 0.02),
      rotateStick90Ccw: json['rotateStick90Ccw'] == true,
      invertX: json['invertX'] == true,
      invertY: json['invertY'] == true,
      swapTriggers: json['swapTriggers'] == true,
      vrParkVolumeButtons: json['vrParkVolumeButtons'] == true,
      vrParkShortcuts: json['vrParkShortcuts'] != false,
      stickDeadzone: readNum('stickDeadzone', 0.16, 0.02, 0.45),
      pointerRangeX: readNum('pointerRangeX', 0.78, 0.25, 1.0),
      pointerRangeY: readNum('pointerRangeY', 0.62, 0.25, 1.0),
      splitHoldRForLaser: json['splitHoldRForLaser'] != false,
      unswapNintendoFaceButtons: json['unswapNintendoFaceButtons'] != false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is VrMiniControllerConfig &&
      other.mode == mode &&
      other.autoDetectProfile == autoDetectProfile &&
      other.useGyroPointer == useGyroPointer &&
      other.gyroSensitivity == gyroSensitivity &&
      other.airMouseSensitivity == airMouseSensitivity &&
      other.rotateStick90Ccw == rotateStick90Ccw &&
      other.invertX == invertX &&
      other.invertY == invertY &&
      other.swapTriggers == swapTriggers &&
      other.vrParkVolumeButtons == vrParkVolumeButtons &&
      other.vrParkShortcuts == vrParkShortcuts &&
      other.stickDeadzone == stickDeadzone &&
      other.pointerRangeX == pointerRangeX &&
      other.pointerRangeY == pointerRangeY &&
      other.splitHoldRForLaser == splitHoldRForLaser &&
      other.unswapNintendoFaceButtons == unswapNintendoFaceButtons;

  @override
  int get hashCode => Object.hash(
    mode,
    autoDetectProfile,
    useGyroPointer,
    gyroSensitivity,
    airMouseSensitivity,
    rotateStick90Ccw,
    invertX,
    invertY,
    swapTriggers,
    vrParkVolumeButtons,
    vrParkShortcuts,
    stickDeadzone,
    pointerRangeX,
    pointerRangeY,
    splitHoldRForLaser,
    unswapNintendoFaceButtons,
  );
}

/// Live diagnostic snapshot emitted whenever an external controller produces an
/// axis sample, gyroscope frame, air-mouse delta, or button edge.
@immutable
class VrMiniControllerTelemetrySnapshot {
  const VrMiniControllerTelemetrySnapshot({
    this.rawX = 0.0,
    this.rawY = 0.0,
    this.mappedX = 0.0,
    this.mappedY = 0.0,
    this.rightX = 0.0,
    this.rightY = 0.0,
    this.laserX = 0.0,
    this.laserY = 0.0,
    this.pointerActive = false,
    this.gyroPointerActive = false,
    this.walkShiftHeld = false,
    this.detectedKind = VrHardwareControllerKind.unknown,
    this.lastRawInputLabel,
    this.lastAndroidKeyCode,
    this.lastMappedAction,
    this.deviceName,
    this.nativeAxisSeen = false,
    this.updatedAt,
    this.leftImuActive = false,
    this.rightImuActive = false,
    this.laserHeld = false,
    this.laserLatched = false,
    this.interControllerDistanceMeters =
        VrKs31StandardSpec.defaultRestingSpanMeters,
    this.distanceSource = VrControllerDistanceSource.calibratedDefault,
    this.lastKs31Button,
    this.lastKs31Action,
  });

  final double rawX;
  final double rawY;
  final double mappedX;
  final double mappedY;
  final double rightX;
  final double rightY;
  final double laserX;
  final double laserY;
  final bool pointerActive;
  final bool gyroPointerActive;
  final bool walkShiftHeld;
  final VrHardwareControllerKind detectedKind;
  final String? lastRawInputLabel;
  final int? lastAndroidKeyCode;
  final String? lastMappedAction;
  final String? deviceName;
  final bool nativeAxisSeen;
  final DateTime? updatedAt;
  final bool leftImuActive;
  final bool rightImuActive;
  final bool laserHeld;
  final bool laserLatched;
  final double interControllerDistanceMeters;
  final VrControllerDistanceSource distanceSource;
  final VrKs31Button? lastKs31Button;
  final VrKs31Action? lastKs31Action;
}
