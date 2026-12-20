import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:vector_math/vector_math.dart' as vm;
import 'package:vrlizate/vrlizate.dart';

import '../../utils/enums/remote_controller_mode.dart';
import '../../utils/enums/vr_hardware_controller_kind.dart';
import '../../utils/enums/vr_mini_controller_mode.dart';
import '../models/remote_controller_state.dart';
import '../models/vr_ks31_controller_standard.dart';
import '../models/vr_mini_controller_config.dart';
import '../models/vr_verified_controller_profile.dart';
import 'vr_dual_hand_imu_fusion.dart';
import 'vr_hardware_controller_channel.dart';
import 'vr_ks31_gesture_detector.dart';
import 'vr_mini_controller_settings.dart';

enum _PhysicalToken {
  faceA,
  faceB,
  faceC,
  faceD,
  upperTrigger,
  lowerTrigger,
  analogL2,
  analogR2,
  directBack,
  start,
  select,
  recenter,
  modeToggle,
  dirUp,
  dirDown,
  dirLeft,
  dirRight,
}

/// Stateful, auto-adapting input mapper for all Bluetooth/USB VR controllers:
///
/// 1. **Dual-Stick + 6-Axis Gyroscope** (PS4 DualShock 4, PS5 DualSense, Switch
///    Pro, verified PS5-style clones): left stick walks, right stick looks 360°,
///    embedded IMU steers the 3DoF laser pointer, L2/R2 give analog triggers.
/// 2. **Dual-Stick Standard** (Xbox, 8BitDo, GameSir, clones without gyro):
///    left stick walks + D-Pad, right stick looks 360°, full A/B/X/Y + L/R.
/// 3. **3DoF Air Mouse / VR Ring**: relative HID wrist motion steers the 3D
///    laser pointer, primary click selects, secondary clicks Back/Home.
/// 4. **Mini 1-Stick VR Remotes** (VR Box, VRPARK Y1, Shinecon SC-B03, MOCUTE):
///    runs in the user's selected [VrMiniControllerMode.pointer] (1 hand
///    vertical) or [VrMiniControllerMode.retroGamepad] (2 hands horizontal).
class VrMiniControllerMapper {
  VrMiniControllerMapper({
    VrMiniControllerConfig? configOverride,
    VrMiniControllerSettings? settings,
    DateTime Function()? clock,
  }) : _configOverride = configOverride,
       _settings = settings ?? VrMiniControllerSettings.instance,
       _clock = clock ?? DateTime.now,
       dualHandFusion = VrDualHandImuFusion(clock: clock),
       gestureDetector = VrKs31GestureDetector(clock: clock);

  final VrMiniControllerConfig? _configOverride;
  final VrMiniControllerSettings _settings;
  final DateTime Function() _clock;

  /// Dual 6-axis IMU complementary fusion + inter-controller distance tracker
  /// for split Dual-Hand pairs (official LinYuvo KS31 Standard).
  final VrDualHandImuFusion dualHandFusion;

  /// Dual-IMU 6-axis gesture detector (`wristWatchPeek`, `shake`, `swing`,
  /// `raiseGuard`, `twoHandScale`).
  final VrKs31GestureDetector gestureDetector;

  Stream<VrKs31GestureEvent> get gestures => gestureDetector.stream;
  bool get isWristWatchPeekActive => gestureDetector.isWristWatchPeekActive;
  bool get isGuardRaised => gestureDetector.isGuardRaised;

  VrMiniControllerConfig get config => _configOverride ?? _settings.value;

  VrDetectedHardwareController _detected = const VrDetectedHardwareController();
  VrDetectedHardwareController get detectedController => _detected;

  /// Effective controller family used for mapping (auto-detected when enabled,
  /// otherwise forced to mini-single-stick manual mode).
  VrHardwareControllerKind get effectiveKind {
    if (!config.autoDetectProfile) {
      return VrHardwareControllerKind.miniSingleStick;
    }
    return _detected.kind;
  }

  // Raw analog axes from native Android MotionEvent (+X right, +Y up).
  double _analogX = 0.0;
  double _analogY = 0.0;
  // Mouse-style mini remotes report deltas, including a zero packet on idle.
  double _relativeX = 0.0;
  double _relativeY = 0.0;
  bool _hasRelativeAim = false;
  bool _relativeMotion = false;
  double _rightStickX = 0.0;
  double _rightStickY = 0.0;
  double _hatX = 0.0;
  double _hatY = 0.0;
  double _analogLTrigger = 0.0;
  double _analogRTrigger = 0.0;
  bool _nativeAxisSeen = false;
  String? _deviceName;

  // Digital directional keys held (for WASD / Arrows / DPAD clones).
  bool _dirUp = false;
  bool _dirDown = false;
  bool _dirLeft = false;
  bool _dirRight = false;

  // Logical button held state for RemoteControllerState & mode transitions.
  bool _btnA = false;
  bool _btnB = false;
  bool _btnX = false;
  bool _btnY = false;
  bool _btnL = false;
  bool _btnR = false;
  bool _btnZL = false;
  bool _btnZR = false;
  bool _isTriggerPressed = false;
  bool _isActionPressed = false;
  bool _recenterPulse = false;
  bool _airMousePrimaryDown = false;
  bool _airMouseSecondaryDown = false;

  // Pointer-mode walk shift state (holding C/X + moving stick walks).
  bool _walkShiftHeld = false;
  bool _walkShiftMoved = false;

  // Official LinYuvo KS31 Dual-Hand spatial & ergonomic state.
  bool _laserHeld = false;
  bool _laserLatched = false;
  bool _pendingLaserCenterOnFirstImu = false;
  DateTime? _lastRightBumperPressAt;
  final VrControllerHand _laserHand = VrControllerHand.right;
  bool _leftGripHeld = false;
  bool _rightGripHeld = false;
  bool _sprintHeld = false;
  bool _l3Held = false;
  bool _r3Held = false;
  bool _passthroughToggled = false;
  int _passthroughCommandRevision = 0;
  bool _dpadKeyUp = false;
  bool _dpadKeyDown = false;
  bool _dpadKeyLeft = false;
  bool _dpadKeyRight = false;
  VrKs31Button? _lastKs31Button;
  VrKs31Action? _lastKs31Action;

  // Computed outputs after deadzone & orientation transforms.
  double _rawX = 0.0;
  double _rawY = 0.0;
  double _mappedX = 0.0;
  double _mappedY = 0.0;
  double _stickX = 0.0;
  double _stickY = 0.0;
  double _lookX = 0.0;
  double _lookY = 0.0;
  double _laserX = 0.0;
  double _laserY = 0.0;
  double _throttle = 0.0;
  double _brake = 0.0;
  bool _pointerActive = false;
  bool _gyroPointerActive = false;
  bool _usingAnalogSource = false;

  bool get isPointerActive => _pointerActive;
  bool get isGyroPointerActive => _gyroPointerActive;
  bool get isWalkShiftHeld => _walkShiftHeld;
  bool get isLaserHeld => _laserHeld;
  bool get isLaserLatched => _laserLatched;
  bool get isSprintHeld => _sprintHeld;
  bool get isLeftGripHeld => _leftGripHeld;
  bool get isRightGripHeld => _rightGripHeld;
  bool get isPassthroughToggled => _passthroughToggled;
  VrKs31Button? get lastKs31Button => _lastKs31Button;
  VrKs31Action? get lastKs31Action => _lastKs31Action;
  double get stickX => _stickX;
  double get stickY => _stickY;
  double get lookX => _lookX;
  double get lookY => _lookY;
  double get laserX => _laserX;
  double get laserY => _laserY;

  /// Current fused Dual-Hand 6-axis pose, laser state, and inter-controller
  /// separation distance (for official LinYuvo KS31 / split pairs).
  VrDualHandSpatialState get dualHandState => dualHandFusion.snapshot(
    laserActive: _pointerActive,
    laserHeld: _laserHeld,
    laserLatched: _laserLatched,
    laserHand: _laserHand,
    laserX: _laserX,
    laserY: _laserY,
    leftGripPressed: _leftGripHeld,
    rightGripPressed: _rightGripHeld,
    sprintHeld: _sprintHeld,
    passthroughToggled: _passthroughToggled,
    lastButton: _lastKs31Button,
    lastAction: _lastKs31Action,
  );

  /// Feeds an optical RGB LED ring distance measurement (from the visor rear
  /// camera) into the Dual-Hand fusion estimator and publishes updated state.
  void applyOpticalControllerDistance({
    required double distanceMeters,
    required double confidence,
    vm.Vector3? leftPositionMeters,
    vm.Vector3? rightPositionMeters,
    DateTime? timestamp,
  }) {
    dualHandFusion.applyOpticalObservation(
      distanceMeters: distanceMeters,
      confidence: confidence,
      leftPositionMeters: leftPositionMeters,
      rightPositionMeters: rightPositionMeters,
      timestamp: timestamp,
    );
    _settings.reportDualHandState(dualHandState);
  }

  /// Clears all held axes, gyro laser offset, and buttons.
  void reset({VrGamepadDriver? driver}) {
    final hadPointer = _pointerActive;
    final hadStick = _stickX != 0.0 || _stickY != 0.0;
    final hadLook = _lookX != 0.0 || _lookY != 0.0;
    final hadB = _btnB;
    final hadX = _btnX;
    final hadY = _btnY;
    final hadL = _btnL || _brake > 0;
    final hadR = _btnR || _throttle > 0 || _airMousePrimaryDown;
    _relativeX = _relativeY = 0.0;
    _hasRelativeAim = _relativeMotion = false;
    _analogX = _analogY = _rightStickX = _rightStickY = _hatX = _hatY = 0.0;
    _analogLTrigger = _analogRTrigger = _throttle = _brake = 0.0;
    _dirUp = _dirDown = _dirLeft = _dirRight = false;
    _btnA = _btnB = _btnX = _btnY = false;
    _btnL = _btnR = _btnZL = _btnZR = false;
    _isTriggerPressed = _isActionPressed = _recenterPulse = false;
    _airMousePrimaryDown = _airMouseSecondaryDown = false;
    _walkShiftHeld = _walkShiftMoved = false;
    _laserHeld = _laserLatched = false;
    _pendingLaserCenterOnFirstImu = false;
    _lastRightBumperPressAt = null;
    _leftGripHeld = _rightGripHeld = _sprintHeld = _l3Held = _r3Held = false;
    _dpadKeyUp = _dpadKeyDown = _dpadKeyLeft = _dpadKeyRight = false;
    _lastKs31Button = null;
    _lastKs31Action = null;
    dualHandFusion.reset();
    gestureDetector.reset();
    _rawX = _rawY = _mappedX = _mappedY = 0.0;
    _stickX = _stickY = _lookX = _lookY = _laserX = _laserY = 0.0;
    _pointerActive = false;
    _gyroPointerActive = false;
    _usingAnalogSource = false;
    if (driver != null && driver.isAttached) {
      if (hadPointer) driver.updatePointer(0.0, 0.0, active: false);
      if (hadStick) driver.updateStick(0.0, 0.0, edgeTurnEnabled: false);
      if (hadLook) {
        driver.updateStick(
          0.0,
          0.0,
          stick: VrGamepadStick.right,
          edgeTurnEnabled: false,
        );
      }
      // A is a press-only action. Duplicate resets must not synthesize edges.
      if (hadB) driver.updateButton(VrGamepadButton.b, false);
      if (hadX) driver.updateButton(VrGamepadButton.x, false);
      if (hadY) driver.updateButton(VrGamepadButton.y, false);
      if (hadL) driver.updateTrigger(VrGamepadButton.l2, 0.0);
      if (hadR) driver.updateTrigger(VrGamepadButton.r2, 0.0);
    }
  }

  /// Applies a Flutter [KeyEvent] (from `HardwareKeyboard`).
  bool handleKeyEvent(KeyEvent event, {VrGamepadDriver? driver}) {
    final token = _tokenFromLogicalKey(event.logicalKey);
    if (token == null) return false;
    final isRepeat = event is KeyRepeatEvent;
    final isDown = event is KeyDownEvent || isRepeat;
    final label = event.logicalKey.debugName ?? event.logicalKey.keyLabel;
    return _applyToken(
      token,
      pressed: isDown,
      isRepeat: isRepeat,
      rawLabel: label,
      androidKeyCode: null,
      driver: driver,
    );
  }

  /// Applies a native Android [VrRawHardwareControllerEvent] (`device`,
  /// `motion`, `gyro`, `airMouse`, or `key`).
  bool handleNativeEvent(
    VrRawHardwareControllerEvent event, {
    VrGamepadDriver? driver,
  }) {
    if (event.kind == VrRawHardwareEventKind.reset) {
      reset(driver: driver);
      _deviceName = null;
      _nativeAxisSeen = false;
      _settings.reportTelemetry(const VrMiniControllerTelemetrySnapshot());
      return true;
    }
    if (event.kind == VrRawHardwareEventKind.device) {
      final dev = event.detectedDevice ?? const VrDetectedHardwareController();
      _detected = dev;
      if (dev.name != null && dev.name!.isNotEmpty) {
        _deviceName = dev.name;
      }
      if (!dev.isConnected) {
        reset(driver: driver);
      } else if (dev.isSplitPair) {
        // If one half of a split pair dropped while its stick was deflected,
        // neutralize that half immediately so movement/look never stays stuck.
        if (!dev.leftHandConnected &&
            (_analogX != 0.0 || _analogY != 0.0 || _stickX != 0.0 || _stickY != 0.0)) {
          _analogX = _analogY = _hatX = _hatY = _analogLTrigger = 0.0;
          _recomputeAxes(driver: driver, rawLabel: 'IZQ DESCONECTADO');
        }
        if (!dev.rightHandConnected &&
            (_rightStickX != 0.0 || _rightStickY != 0.0 || _lookX != 0.0 || _lookY != 0.0)) {
          _rightStickX = _rightStickY = _analogRTrigger = 0.0;
          _recomputeRightStick(driver: driver);
        }
      }
      _settings.reportDetectedController(dev);
      _publishTelemetry(
        rawLabel: dev.isConnected ? 'CONECTADO' : 'DESCONECTADO',
        actionLabel: dev.isConnected
            ? 'Detectado: ${dev.kind.shortLabel}'
            : 'Control desconectado',
      );
      return true;
    }

    if (event.deviceName != null && event.deviceName!.isNotEmpty) {
      _deviceName = event.deviceName;
    }

    if (event.kind == VrRawHardwareEventKind.gyro) {
      final hand = _resolveHand(event);
      _ensureDetectedUpgrade(
        deviceId: event.deviceId,
        name: event.deviceName,
        vendorId: event.vendorId,
        productId: event.productId,
        hasGyroscope: true,
        leftImuConnected: hand == VrControllerHand.left,
        rightImuConnected: hand == VrControllerHand.right,
        hasAccelerometer: event.hasAccel,
        hand: hand,
      );
      return _handleGyroSample(event, hand: hand, driver: driver);
    }

    if (event.kind == VrRawHardwareEventKind.airMouse) {
      _ensureDetectedUpgrade(
        deviceId: event.deviceId,
        name: event.deviceName,
        isAirMouse: true,
      );
      return _handleAirMouseSample(event, driver: driver);
    }

    if (event.kind == VrRawHardwareEventKind.motion) {
      _nativeAxisSeen = true;
      final hand = _resolveHand(event);

      // Independent Left / Right split Bluetooth controllers (e.g. LinYuvo
      // KS31 / KS42 / KS52 or Switch Joy-Con L + R): fuse both halves without
      // one side overwriting the other's stick or trigger state.
      if (hand == VrControllerHand.left) {
        _ensureDetectedUpgrade(
          deviceId: event.deviceId,
          name: event.deviceName,
          hasLeftStick: true,
          hasDpadHat: event.hatX.abs() > 0.1 || event.hatY.abs() > 0.1,
          hasAnalogTriggers: event.lTrigger > 0.02,
          hand: VrControllerHand.left,
        );
        _relativeMotion = false;
        _hasRelativeAim = false;
        _relativeX = _relativeY = 0.0;
        _analogX = event.axisX;
        _analogY = event.axisY;
        _hatX = event.hatX;
        _hatY = event.hatY;
        final prevL = _analogLTrigger;
        _analogLTrigger = event.lTrigger;
        _applyAnalogTriggers(
          prevL: prevL,
          prevR: _analogRTrigger,
          driver: driver,
        );
        _recomputeAxes(driver: driver, rawLabel: 'STICK IZQ.');
        return true;
      }

      if (hand == VrControllerHand.right) {
        // When native Android sets `hasRightStick: true`, ALWAYS read rightX/Y
        // and rTrigger directly — never fall back to axisX/axisY/lTrigger, which
        // would copy a held Left stick into Right look on release and spin!
        final double rx;
        final double ry;
        final double rt;
        if (event.hasRightStick) {
          rx = event.rightX;
          ry = event.rightY;
          rt = event.rTrigger;
        } else {
          rx = event.rightX.abs() >= event.axisX.abs()
              ? event.rightX
              : event.axisX;
          ry = event.rightY.abs() >= event.axisY.abs()
              ? event.rightY
              : event.axisY;
          rt = math.max(event.rTrigger, event.lTrigger);
        }
        _ensureDetectedUpgrade(
          deviceId: event.deviceId,
          name: event.deviceName,
          hasRightStick: true,
          hasAnalogTriggers: rt > 0.02,
          hand: VrControllerHand.right,
        );
        _rightStickX = rx;
        _rightStickY = ry;
        final prevR = _analogRTrigger;
        _analogRTrigger = rt;
        _applyAnalogTriggers(
          prevL: _analogLTrigger,
          prevR: prevR,
          driver: driver,
        );
        _recomputeRightStick(driver: driver);
        return true;
      }

      final hasRight =
          event.hasRightStick ||
          event.rightX.abs() > 0.05 ||
          event.rightY.abs() > 0.05;
      _ensureDetectedUpgrade(
        deviceId: event.deviceId,
        name: event.deviceName,
        hasLeftStick: true,
        hasRightStick: hasRight,
        hasDpadHat: event.hatX.abs() > 0.1 || event.hatY.abs() > 0.1,
        hasAnalogTriggers: event.lTrigger > 0.02 || event.rTrigger > 0.02,
      );

      _relativeMotion = event.relative && _isSingleStickPointerMode;
      if (!_relativeMotion) {
        _hasRelativeAim = false;
        _relativeX = _relativeY = 0.0;
      }
      if (_relativeMotion && !_walkShiftHeld) {
        // Integrate each sample once, never again on key or shift changes.
        // The VR-PARK sends full stick travel as repeated mouse deltas.
        // Move the laser in small increments even when walking uses full range.
        final gain =
            VrDetectedHardwareController.isVrPark(
              event.deviceId,
              event.deviceName,
            )
            ? 0.10
            : 1.0;
        _relativeX = (_relativeX + event.axisX * gain).clamp(-1.0, 1.0);
        _relativeY = (_relativeY + event.axisY * gain).clamp(-1.0, 1.0);
        if (event.axisX != 0 || event.axisY != 0) _hasRelativeAim = true;
        _analogX = _analogY = 0.0;
      } else {
        _analogX = event.axisX;
        _analogY = event.axisY;
      }
      _rightStickX = event.rightX;
      _rightStickY = event.rightY;
      _hatX = event.hatX;
      _hatY = event.hatY;
      final prevL = _analogLTrigger;
      final prevR = _analogRTrigger;
      _analogLTrigger = event.lTrigger;
      _analogRTrigger = event.rTrigger;

      _applyAnalogTriggers(prevL: prevL, prevR: prevR, driver: driver);

      _recomputeAxes(driver: driver, rawLabel: 'STICK');
      if (hasRight || _lookX != 0.0 || _lookY != 0.0) {
        _recomputeRightStick(driver: driver);
      }
      return true;
    }

    final keyCode = event.keyCode;
    if (keyCode == null) return false;
    final keyHand = _resolveHand(event);
    if ((_detected.kind == VrHardwareControllerKind.unknown &&
            event.deviceName != null) ||
        keyHand != VrControllerHand.none) {
      _ensureDetectedUpgrade(
        deviceId: event.deviceId,
        name: event.deviceName,
        vendorId: event.vendorId,
        productId: event.productId,
        hand: keyHand,
      );
    }
    if (_isSplitDualHandActive && keyHand != VrControllerHand.none) {
      final handled = _handleSplitDualHandKey(
        event,
        hand: keyHand,
        driver: driver,
      );
      if (handled) return true;
    }
    final token = event.isVrParkKey
        ? _vrParkToken(keyCode) ?? _tokenFromAndroidKeyCode(keyCode)
        : _tokenFromAndroidKeyCode(keyCode);
    final label = event.keyLabel ?? 'KEYCODE_$keyCode';
    if (token == null) {
      _publishTelemetry(
        rawLabel: label,
        androidKeyCode: keyCode,
        actionLabel: 'Sin mapear',
      );
      return false;
    }
    return _applyToken(
      token,
      pressed: event.pressed,
      isRepeat: event.repeatCount > 0 && event.pressed,
      vrPark: event.isVrParkKey,
      rawLabel: label,
      androidKeyCode: keyCode,
      driver: driver,
    );
  }

  bool get _isDualStickActive =>
      config.autoDetectProfile && effectiveKind.hasDualStick;

  bool get _isSplitDualHandActive =>
      config.autoDetectProfile &&
      (effectiveKind == VrHardwareControllerKind.dualHandSplitGyro ||
          _detected.isSplitPair);

  bool get _isSingleStickPointerMode =>
      !_isDualStickActive &&
      effectiveKind != VrHardwareControllerKind.airMouseGyro &&
      config.mode == VrMiniControllerMode.pointer;

  VrControllerHand _resolveHand(VrRawHardwareControllerEvent event) {
    if (event.hand != VrControllerHand.none) return event.hand;
    return VrControllerHand.infer(
      name: event.deviceName,
      vendorId: event.vendorId,
      productId: event.productId,
    );
  }

  bool _shouldUnswapNintendoFace(VrRawHardwareControllerEvent event) {
    if (!config.unswapNintendoFaceButtons) return false;
    return event.vendorId == VrKs31StandardSpec.nintendoVendorId ||
        _detected.vendorId == VrKs31StandardSpec.nintendoVendorId ||
        _detected.verifiedProfile?.usesNintendoPrintedFaceLayout == true ||
        _isSplitDualHandActive;
  }

  bool _handleSplitDualHandKey(
    VrRawHardwareControllerEvent event, {
    required VrControllerHand hand,
    required VrGamepadDriver? driver,
  }) {
    if (event.repeatCount > 0 && event.pressed) return true;
    final keyCode = event.keyCode!;
    final spec = VrKs31StandardSpec.resolveFromAndroidKeyCode(
      hand: hand,
      keyCode: keyCode,
      unswapNintendoFace: _shouldUnswapNintendoFace(event),
    );
    if (spec == null || (spec.isOsReserved && spec.button != VrKs31Button.home)) {
      return false;
    }

    final pressed = event.pressed;
    final rawLabel = event.keyLabel ?? 'KEYCODE_$keyCode';
    _lastKs31Button = spec.button;
    _lastKs31Action = spec.action;

    switch (spec.button) {
      case VrKs31Button.a:
        _btnA = pressed;
        if (_pointerActive) _isTriggerPressed = pressed;
        driver?.updateButton(VrGamepadButton.a, pressed);
        if (pressed && _detected.hasVibrator) {
          unawaited(
            VrHardwareControllerChannel.instance.vibrate(
              VrHapticPattern.uiConfirm,
              hand: VrHapticHand.right,
            ),
          );
        }
      case VrKs31Button.b:
        _btnB = pressed;
        _isActionPressed = pressed;
        driver?.updateButton(VrGamepadButton.b, pressed);
      case VrKs31Button.x:
        _btnX = pressed;
        driver?.updateButton(VrGamepadButton.x, pressed);
      case VrKs31Button.y:
        _btnY = pressed;
        driver?.updateButton(VrGamepadButton.y, pressed);
      case VrKs31Button.r:
        _btnR = pressed;
        _throttle = pressed ? 1.0 : 0.0;
        _isTriggerPressed = pressed;
        driver?.updateTrigger(VrGamepadButton.r2, pressed ? 1.0 : 0.0);
        if (pressed && _detected.hasVibrator) {
          unawaited(
            VrHardwareControllerChannel.instance.vibrate(
              VrHapticPattern.uiConfirm,
              hand: VrHapticHand.right,
            ),
          );
        }
      case VrKs31Button.zr:
        _btnZR = pressed;
        _laserHeld = pressed;
        if (pressed) {
          final now = _clock();
          final prev = _lastRightBumperPressAt;
          if (prev != null &&
              now.difference(prev) <=
                  VrKs31StandardSpec.laserLatchDoubleTapWindow) {
            _laserLatched = !_laserLatched;
            _lastRightBumperPressAt = null;
          } else {
            _lastRightBumperPressAt = now;
          }
          _syncSplitLaserActivation(driver: driver);
          if (_detected.hasVibrator) {
            unawaited(
              VrHardwareControllerChannel.instance.vibrate(
                VrHapticPattern.laserToggle,
                hand: VrHapticHand.right,
              ),
            );
          }
        } else {
          _syncSplitLaserActivation(driver: driver);
        }
      case VrKs31Button.l:
        _btnL = pressed;
        driver?.updateSemanticAction(
          VrKs31Action.navigateBack.semanticId,
          pressed,
        );
      case VrKs31Button.zl:
        _btnZL = pressed;
        _leftGripHeld = pressed;
        _brake = pressed ? 1.0 : 0.0;
        driver?.updateTrigger(VrGamepadButton.l2, pressed ? 1.0 : 0.0);
        driver?.updateSemanticAction(
          VrHardwareControllerChannel.instance.twoHandActionGameMode
              ? VrKs31Action.gripLeft.semanticId
              : VrKs31Action.voiceAssistant.semanticId,
          pressed,
        );
        if (pressed && _detected.hasVibrator) {
          unawaited(
            VrHardwareControllerChannel.instance.vibrate(
              VrHardwareControllerChannel.instance.twoHandActionGameMode
                  ? VrHapticPattern.grab
                  : VrHapticPattern.voiceReady,
              hand: VrHapticHand.left,
            ),
          );
        }
      case VrKs31Button.slLeft:
        if (pressed) {
          _passthroughToggled = !_passthroughToggled;
          _passthroughCommandRevision++;
          if (_detected.hasVibrator) {
            unawaited(
              VrHardwareControllerChannel.instance.vibrate(
                VrHapticPattern.menuToggle,
                hand: VrHapticHand.left,
              ),
            );
          }
        }
        driver?.updateSemanticAction(
          VrKs31Action.passthroughToggle.semanticId,
          pressed,
        );
      case VrKs31Button.srLeft:
        driver?.updateSemanticAction(
          VrKs31Action.wordsphereQuick.semanticId,
          pressed,
        );
      case VrKs31Button.srRight:
        driver?.updateSemanticAction(
          VrKs31Action.navigateForward.semanticId,
          pressed,
        );
      case VrKs31Button.slRight:
        _rightGripHeld = pressed;
        driver?.updateSemanticAction(
          VrKs31Action.gripRight.semanticId,
          pressed,
        );
        if (pressed && _detected.hasVibrator) {
          unawaited(
            VrHardwareControllerChannel.instance.vibrate(
              VrHapticPattern.grab,
              hand: VrHapticHand.right,
            ),
          );
        }
      case VrKs31Button.plus:
        driver?.updateSemanticAction(
          VrKs31Action.openMenu.semanticId,
          pressed,
        );
      case VrKs31Button.minus:
        driver?.updateSemanticAction(
          VrKs31Action.openSettings.semanticId,
          pressed,
        );
      case VrKs31Button.capture:
        driver?.updateSemanticAction(
          VrKs31Action.voiceAssistant.semanticId,
          pressed,
        );
      case VrKs31Button.l3:
        _l3Held = pressed;
        _sprintHeld = pressed;
        if (pressed && _r3Held) {
          _lastKs31Action = VrKs31Action.calibrateSpan;
          dualHandFusion.calibrateSpanFromCurrentPose();
          driver?.updateSemanticAction(
            VrKs31Action.calibrateSpan.semanticId,
            true,
          );
        } else {
          driver?.updateSemanticAction(
            VrKs31Action.sprintTurbo.semanticId,
            pressed,
          );
        }
      case VrKs31Button.r3:
        _r3Held = pressed;
        if (pressed) {
          if (_l3Held) {
            _lastKs31Action = VrKs31Action.calibrateSpan;
            dualHandFusion.calibrateSpanFromCurrentPose();
            driver?.updateSemanticAction(
              VrKs31Action.calibrateSpan.semanticId,
              true,
            );
          } else {
            dualHandFusion.recenter();
          }
          _laserX = 0.0;
          _laserY = 0.0;
          _recenterPulse = true;
          final keepPointer = _laserHeld || _laserLatched;
          _pointerActive = keepPointer;
          _gyroPointerActive = keepPointer;
          driver?.updatePointer(0.0, 0.0, active: keepPointer);
          driver?.pulseRecenter();
        }
      case VrKs31Button.dpadUp:
        _dpadKeyUp = pressed;
        _hatY = (_dpadKeyUp ? 1.0 : 0.0) - (_dpadKeyDown ? 1.0 : 0.0);
        driver?.updateSemanticAction(
          VrKs31Action.scrollUp.semanticId,
          pressed,
        );
      case VrKs31Button.dpadDown:
        _dpadKeyDown = pressed;
        _hatY = (_dpadKeyUp ? 1.0 : 0.0) - (_dpadKeyDown ? 1.0 : 0.0);
        driver?.updateSemanticAction(
          VrKs31Action.scrollDown.semanticId,
          pressed,
        );
      case VrKs31Button.dpadLeft:
        _dpadKeyLeft = pressed;
        _hatX = (_dpadKeyRight ? 1.0 : 0.0) - (_dpadKeyLeft ? 1.0 : 0.0);
        driver?.updateSemanticAction(
          VrKs31Action.navigateBack.semanticId,
          pressed,
        );
      case VrKs31Button.dpadRight:
        _dpadKeyRight = pressed;
        _hatX = (_dpadKeyRight ? 1.0 : 0.0) - (_dpadKeyLeft ? 1.0 : 0.0);
        driver?.updateSemanticAction(
          VrKs31Action.navigateForward.semanticId,
          pressed,
        );
      case VrKs31Button.home:
        // If Android delivers gamepad KEYCODE_HOME to the activity instead of
        // exiting to the OS launcher, route it safely into VRlizate's Menu.
        _lastKs31Action = VrKs31Action.openMenu;
        driver?.updateSemanticAction(
          VrKs31Action.openMenu.semanticId,
          pressed,
        );
    }

    final actionLabel = switch (_lastKs31Action!) {
      VrKs31Action.laserHold => _laserLatched
          ? 'Láser 3D FIJADO (2×ZR)'
          : (_laserHeld ? 'Láser 3D ACTIVO (ZR)' : 'Láser 3D OFF'),
      VrKs31Action.voiceAssistant => pressed
          ? '🎙️ Itzli IA escuchando (ZL)'
          : '🎙️ Itzli IA procesando…',
      VrKs31Action.calibrateSpan =>
        'Separación calibrada (${(dualHandFusion.calibratedRestingSpanMeters * 100).toStringAsFixed(0)} cm)',
      _ => _lastKs31Action!.labelEs,
    };

    _settings.reportDualHandState(dualHandState);
    _publishTelemetry(
      rawLabel: '${spec.printedLabel} · $rawLabel',
      androidKeyCode: keyCode,
      actionLabel: actionLabel,
    );
    return true;
  }

  void _syncSplitLaserActivation({required VrGamepadDriver? driver}) {
    final cfg = config;
    final wasActive = _pointerActive;
    final active =
        cfg.useGyroPointer &&
        (!cfg.splitHoldRForLaser || _laserHeld || _laserLatched);
    if (active) {
      final primaryLaserHand =
          dualHandFusion.rightImuActive ? _laserHand : VrControllerHand.left;
      if (!wasActive) {
        // Always start every new 3D laser activation dead-center (0, 0) right
        // in front of the user, then track wrist motion smoothly from there.
        final laserImuReady = primaryLaserHand == VrControllerHand.right
            ? dualHandFusion.rightImuActive
            : dualHandFusion.leftImuActive;
        if (laserImuReady) {
          dualHandFusion.recenterHand(primaryLaserHand);
          _pendingLaserCenterOnFirstImu = false;
        } else {
          _pendingLaserCenterOnFirstImu = true;
        }
        _laserX = 0.0;
        _laserY = 0.0;
      } else {
        final aim = dualHandFusion.computeLaserOffset(
          hand: primaryLaserHand,
          sensitivity: cfg.gyroSensitivity,
          rangeX: cfg.pointerRangeX,
          rangeY: cfg.pointerRangeY,
          invertX: cfg.invertX,
          invertY: cfg.invertY,
        );
        _laserX = aim.laserX;
        _laserY = aim.laserY;
      }
      _pointerActive = true;
      _gyroPointerActive = true;
      driver?.updatePointer(_laserX, _laserY, active: true);
    } else {
      _pointerActive = false;
      _gyroPointerActive = false;
      _pendingLaserCenterOnFirstImu = false;
      _laserX = 0.0;
      _laserY = 0.0;
      driver?.updatePointer(0.0, 0.0, active: false);
    }
  }

  void _applyAnalogTriggers({
    required double prevL,
    required double prevR,
    required VrGamepadDriver? driver,
  }) {
    final cfg = config;
    final effL = cfg.swapTriggers ? _analogRTrigger : _analogLTrigger;
    final effR = cfg.swapTriggers ? _analogLTrigger : _analogRTrigger;
    _brake = effL;
    _throttle = effR;
    if ((prevL - _analogLTrigger).abs() > 0.02 ||
        (prevR - _analogRTrigger).abs() > 0.02) {
      _btnZL = effL > 0.25;
      _btnL = effL > 0.25;
      _btnZR = effR > 0.25;
      _btnR = effR > 0.25;
      if (_isSingleStickPointerMode) {
        _isTriggerPressed = effR > 0.25;
        _btnA = effR > 0.25;
      }
      driver?.updateTrigger(VrGamepadButton.l2, effL);
      driver?.updateTrigger(VrGamepadButton.r2, effR);
    }
  }

  void _ensureDetectedUpgrade({
    int? deviceId,
    String? name,
    int vendorId = 0,
    int productId = 0,
    bool hasLeftStick = false,
    bool hasRightStick = false,
    bool hasDpadHat = false,
    bool hasAnalogTriggers = false,
    bool hasGyroscope = false,
    bool leftImuConnected = false,
    bool rightImuConnected = false,
    bool hasAccelerometer = false,
    bool isAirMouse = false,
    VrControllerHand hand = VrControllerHand.none,
  }) {
    final mergedVendor = vendorId != 0 ? vendorId : _detected.vendorId;
    final mergedProduct = productId != 0 ? productId : _detected.productId;
    final mergedLeft = _detected.hasLeftStick || hasLeftStick;
    final mergedRight = _detected.hasRightStick || hasRightStick;
    final mergedHat = _detected.hasDpadHat || hasDpadHat;
    final mergedTriggers = _detected.hasAnalogTriggers || hasAnalogTriggers;
    final mergedGyro = _detected.hasGyroscope || hasGyroscope;
    final mergedLeftImu = _detected.leftImuConnected || leftImuConnected;
    final mergedRightImu = _detected.rightImuConnected || rightImuConnected;
    final mergedDualImu =
        _detected.hasDualImu || (mergedLeftImu && mergedRightImu);
    final mergedAccel = _detected.hasAccelerometer || hasAccelerometer;
    final mergedAirMouse = _detected.isAirMouse || isAirMouse;
    final mergedLeftHand =
        _detected.leftHandConnected || hand == VrControllerHand.left;
    final mergedRightHand =
        _detected.rightHandConnected || hand == VrControllerHand.right;
    final mergedLeftName =
        hand == VrControllerHand.left && name != null && name.isNotEmpty
        ? name
        : _detected.leftDeviceName;
    final mergedRightName =
        hand == VrControllerHand.right && name != null && name.isNotEmpty
        ? name
        : _detected.rightDeviceName;
    final resolvedName = (name != null && name.isNotEmpty)
        ? name
        : _detected.name;
    final verifiedProfile =
        _detected.verifiedProfile ??
        VrVerifiedControllerProfile.match(
          name: resolvedName,
          secondaryName: mergedRightName ?? mergedLeftName,
          vendorId: mergedVendor,
          productId: mergedProduct,
        );
    final mergedSplit =
        _detected.isSplitPair ||
        (mergedLeftHand && mergedRightHand) ||
        (verifiedProfile?.isSplitDualHand == true &&
            (mergedLeftHand || mergedRightHand));
    final nextKind = VrDetectedHardwareController.classify(
      name: resolvedName,
      secondaryName: mergedRightName ?? mergedLeftName,
      vendorId: mergedVendor,
      productId: mergedProduct,
      hasLeftStick: mergedLeft,
      hasRightStick: mergedRight,
      hasGyroscope: mergedGyro,
      isAirMouse: mergedAirMouse,
      isSplitPair: mergedSplit,
      verifiedProfile: verifiedProfile,
    );
    final next = VrDetectedHardwareController(
      deviceId: deviceId ?? _detected.deviceId,
      name: resolvedName,
      vendorId: mergedVendor,
      productId: mergedProduct,
      kind: nextKind,
      verifiedProfile: verifiedProfile,
      hasLeftStick: mergedLeft,
      hasRightStick: mergedRight,
      hasDpadHat: mergedHat,
      hasAnalogTriggers: mergedTriggers,
      hasGyroscope: mergedGyro,
      hasTouchpad: _detected.hasTouchpad,
      isAirMouse: mergedAirMouse,
      hasVibrator: _detected.hasVibrator,
      isSplitPair: mergedSplit,
      leftHandConnected: mergedLeftHand,
      rightHandConnected: mergedRightHand,
      leftDeviceName: mergedLeftName,
      rightDeviceName: mergedRightName,
      leftImuConnected: mergedLeftImu,
      rightImuConnected: mergedRightImu,
      hasDualImu: mergedDualImu,
      hasAccelerometer: mergedAccel,
    );
    if (next != _detected) {
      _detected = next;
      _settings.reportDetectedController(next);
    }
  }

  bool _handleGyroSample(
    VrRawHardwareControllerEvent event, {
    required VrControllerHand hand,
    required VrGamepadDriver? driver,
  }) {
    final cfg = config;
    final dt = event.dtSeconds;
    if (!dt.isFinite ||
        dt <= 0.0 ||
        dt > VrKs31StandardSpec.maxGyroBatchSeconds) {
      return false;
    }

    // Dual-Hand Split controllers (LinYuvo KS31 / KS42 / KS52 / Joy-Con L+R):
    // ALWAYS fuse BOTH Left & Right 6-axis IMUs (Gyro + Accelerometer) into
    // real-time spatial hand poses and inter-controller distance, while gating
    // the visible 3DoF laser beam on Hold R (or double-tap R latch).
    if (_isSplitDualHandActive || hand != VrControllerHand.none) {
      final effectiveHand = hand != VrControllerHand.none
          ? hand
          : VrControllerHand.right;
      dualHandFusion.ingestSample(
        hand: effectiveHand,
        gyroX: event.gyroX,
        gyroY: event.gyroY,
        gyroZ: event.gyroZ,
        accelX: event.accelX,
        accelY: event.accelY,
        accelZ: event.accelZ,
        hasAccel: event.hasAccel,
        dtSeconds: dt,
      );

      final laserAllowed =
          cfg.useGyroPointer &&
          (!cfg.splitHoldRForLaser || _laserHeld || _laserLatched);
      final primaryLaserHand =
          dualHandFusion.rightImuActive ? _laserHand : VrControllerHand.left;

      if (laserAllowed && effectiveHand == primaryLaserHand) {
        if (!_pointerActive || _pendingLaserCenterOnFirstImu) {
          dualHandFusion.recenterHand(primaryLaserHand);
          _pendingLaserCenterOnFirstImu = false;
        }
        final aim = dualHandFusion.computeLaserOffset(
          hand: primaryLaserHand,
          sensitivity: cfg.gyroSensitivity,
          rangeX: cfg.pointerRangeX,
          rangeY: cfg.pointerRangeY,
          invertX: cfg.invertX,
          invertY: cfg.invertY,
        );
        _laserX = aim.laserX;
        _laserY = aim.laserY;
        _pointerActive = true;
        _gyroPointerActive = true;
        driver?.updatePointer(_laserX, _laserY, active: true);
      } else if (!laserAllowed && _gyroPointerActive) {
        _pointerActive = false;
        _gyroPointerActive = false;
        _pendingLaserCenterOnFirstImu = false;
        _laserX = 0.0;
        _laserY = 0.0;
        driver?.updatePointer(0.0, 0.0, active: false);
      }

      final spatial = dualHandState;
      _settings.reportDualHandState(spatial);
      final firedGestures = gestureDetector.ingestSample(
        hand: effectiveHand,
        gyroX: event.gyroX,
        gyroY: event.gyroY,
        gyroZ: event.gyroZ,
        spatial: spatial,
        twoHandScaleArmed: _leftGripHeld && _rightGripHeld,
      );
      for (final g in firedGestures) {
        _settings.reportGesture(g);
      }
      if (_detected.hasVibrator || _detected.isSplitPair) {
        for (final g in firedGestures) {
          if (g.type == VrKs31GestureType.swing ||
              g.type == VrKs31GestureType.shake) {
            final dur = (38 + (g.intensity.clamp(0.0, 1.0) * 32)).round();
            final amp = (145 + (g.intensity.clamp(0.0, 1.0) * 85)).round();
            unawaited(
              VrHardwareControllerChannel.instance.vibrateCustom(
                hand: g.hand == VrControllerHand.left
                    ? VrHapticHand.left
                    : VrHapticHand.right,
                durationMs: dur,
                amplitude: amp,
              ),
            );
          } else if (g.type == VrKs31GestureType.wristWatchPeek && g.active) {
            unawaited(
              VrHardwareControllerChannel.instance.vibrate(
                VrHapticPattern.hoverTick,
                hand: VrHapticHand.left,
              ),
            );
          }
        }
      }
      _publishTelemetry(
        rawLabel: effectiveHand == VrControllerHand.left
            ? 'IMU IZQ 6-EJES'
            : 'IMU DER 6-EJES',
        actionLabel: _pointerActive
            ? 'Láser 3D (${_laserX.toStringAsFixed(2)}, ${_laserY.toStringAsFixed(2)}) · ${spatial.interControllerDistanceCm.toStringAsFixed(0)} cm'
            : 'Dual-IMU · Sep. ${spatial.interControllerDistanceCm.toStringAsFixed(0)} cm (Mantén ZR para Láser)',
      );
      return true;
    }

    if (!cfg.useGyroPointer) return false;
    final gx = event.gyroX;
    final gy = event.gyroY;
    if (gx.abs() < 0.015 && gy.abs() < 0.015) return false;

    // On DualShock 4 / DualSense / Switch Pro, +Y is counter-clockwise (left),
    // so -gy moves laser right; +X pitches nose up.
    final gain = cfg.gyroSensitivity;
    final dxSign = cfg.invertX ? -1.0 : 1.0;
    final dySign = cfg.invertY ? -1.0 : 1.0;
    _laserX = (_laserX - gy * dt * gain * dxSign).clamp(
      -cfg.pointerRangeX,
      cfg.pointerRangeX,
    );
    _laserY = (_laserY + gx * dt * gain * dySign).clamp(
      -cfg.pointerRangeY,
      cfg.pointerRangeY,
    );
    _pointerActive = true;
    _gyroPointerActive = true;
    driver?.updatePointer(_laserX, _laserY, active: true);
    _publishTelemetry(
      rawLabel: 'GYRO 6-DOF',
      actionLabel:
          'Láser Giroscopio (${_laserX.toStringAsFixed(2)}, ${_laserY.toStringAsFixed(2)})',
    );
    return true;
  }

  bool _handleAirMouseSample(
    VrRawHardwareControllerEvent event, {
    required VrGamepadDriver? driver,
  }) {
    final cfg = config;
    var changed = false;

    if (cfg.useGyroPointer &&
        (event.deltaX.abs() > 0.01 || event.deltaY.abs() > 0.01)) {
      final dxSign = cfg.invertX ? -1.0 : 1.0;
      final dySign = cfg.invertY ? 1.0 : -1.0;
      _laserX = (_laserX + event.deltaX * cfg.airMouseSensitivity * dxSign)
          .clamp(-cfg.pointerRangeX, cfg.pointerRangeX);
      _laserY = (_laserY + event.deltaY * cfg.airMouseSensitivity * dySign)
          .clamp(-cfg.pointerRangeY, cfg.pointerRangeY);
      _pointerActive = true;
      _gyroPointerActive = true;
      driver?.updatePointer(_laserX, _laserY, active: true);
      changed = true;
    }

    if (event.scrollY.abs() > 0.01) {
      final stepY = event.scrollY.clamp(-1.0, 1.0);
      _stickY = stepY;
      driver?.updateStick(0.0, stepY, edgeTurnEnabled: false);
      changed = true;
    }

    if (event.primaryDown != _airMousePrimaryDown) {
      _airMousePrimaryDown = event.primaryDown;
      _isTriggerPressed = event.primaryDown;
      _btnA = event.primaryDown;
      driver?.updateTrigger(VrGamepadButton.r2, event.primaryDown ? 1.0 : 0.0);
      changed = true;
    }

    if (event.secondaryDown != _airMouseSecondaryDown) {
      _airMouseSecondaryDown = event.secondaryDown;
      _btnB = event.secondaryDown;
      _isActionPressed = event.secondaryDown;
      driver?.updateButton(VrGamepadButton.b, event.secondaryDown);
      changed = true;
    }

    if (changed) {
      _publishTelemetry(
        rawLabel: 'AIR MOUSE',
        actionLabel: _airMousePrimaryDown
            ? 'Clic Láser 3DoF'
            : 'Apuntador 3DoF (${_laserX.toStringAsFixed(2)}, ${_laserY.toStringAsFixed(2)})',
      );
    }
    return changed;
  }

  /// Builds a canonical [RemoteControllerState] snapshot matching the active
  /// hardware controller family for `VrRemoteControllerService.emitLocalHandheldState`.
  RemoteControllerState toRemoteControllerState({
    RemoteControllerMode? preferredMode,
  }) {
    final isPointerOnly =
        _isSingleStickPointerMode ||
        effectiveKind == VrHardwareControllerKind.airMouseGyro;
    final pointerOn = _pointerActive;
    final mag = math.sqrt(_stickX * _stickX + _stickY * _stickY);

    // Prefer dedicated D-Pad hat when present on dual-stick gamepads; otherwise
    // derive crisp digital D-Pad from the left stick (for NES/GB/GBC/GBA).
    final double dpadX;
    final double dpadY;
    if (_hatX.abs() >= 0.35 || _hatY.abs() >= 0.35) {
      dpadX = _hatX.abs() >= 0.35 ? _hatX.sign : 0.0;
      dpadY = _hatY.abs() >= 0.35 ? _hatY.sign : 0.0;
    } else {
      dpadX = _stickX.abs() >= 0.35 ? _stickX.sign : 0.0;
      dpadY = _stickY.abs() >= 0.35 ? _stickY.sign : 0.0;
    }

    final recenter = _recenterPulse;
    _recenterPulse = false;

    final effectiveMode = isPointerOnly
        ? RemoteControllerMode.laser
        : (preferredMode ?? RemoteControllerMode.joystick);
    final spatial = dualHandState;
    final orientation = spatial.rightHand.imuActive
        ? spatial.rightHand.orientation
        : (spatial.leftHand.imuActive
              ? spatial.leftHand.orientation
              : vm.Quaternion.identity());

    return RemoteControllerState(
      orientation: orientation,
      mode: effectiveMode,
      isTriggerPressed:
          _isTriggerPressed ||
          _btnA ||
          (_btnR && (_isSplitDualHandActive || !_isDualStickActive)),
      isActionPressed: _isActionPressed || _btnB,
      btnA: _btnA || (isPointerOnly && _isTriggerPressed),
      btnB: _btnB || _isActionPressed,
      btnX: _btnX,
      btnY: _btnY,
      btnL: _btnL,
      btnR: _btnR,
      btnZL: _btnZL,
      btnZR: _btnZR,
      btnGrip: _leftGripHeld || _rightGripHeld,
      stickClick: _l3Held || _r3Held,
      stickX: _stickX,
      stickY: _stickY,
      moveAtEdge: !_isDualStickActive && _usingAnalogSource && mag >= 0.88,
      turnRate: _lookX,
      pitchRate: _lookY,
      dpadX: dpadX,
      dpadY: dpadY,
      steering: _stickX,
      throttle: _throttle > 0.05
          ? _throttle
          : (_btnR ? 1.0 : 0.0),
      brake: _brake > 0.05
          ? _brake
          : (_isSplitDualHandActive
                ? (_btnZL ? 1.0 : 0.0)
                : (_btnL ? 1.0 : 0.0)),
      laserX: pointerOn ? _laserX : 0.0,
      laserY: pointerOn ? _laserY : 0.0,
      laserSlideActive: pointerOn,
      pointerPoseReady: pointerOn || isPointerOnly,
      controllerVisible: pointerOn || isPointerOnly,
      motionAvailable:
          dualHandFusion.leftImuActive ||
          dualHandFusion.rightImuActive ||
          _gyroPointerActive,
      passthroughMix: _passthroughToggled ? 1.0 : 0.0,
      passthroughActive: _passthroughToggled,
      passthroughCommandRevision: _passthroughCommandRevision,
      recenter: recenter,
      isNeutralized: false,
    );
  }

  bool _applyToken(
    _PhysicalToken token, {
    required bool pressed,
    required bool isRepeat,
    bool vrPark = false,
    required String rawLabel,
    required int? androidKeyCode,
    required VrGamepadDriver? driver,
  }) {
    // A held key can repeat after refocus without a new physical press.
    if (isRepeat) return true;
    // 1. Directional digital keys
    switch (token) {
      case _PhysicalToken.dirUp:
        _dirUp = pressed;
        _recomputeAxes(
          driver: driver,
          rawLabel: rawLabel,
          androidKeyCode: androidKeyCode,
        );
        return true;
      case _PhysicalToken.dirDown:
        _dirDown = pressed;
        _recomputeAxes(
          driver: driver,
          rawLabel: rawLabel,
          androidKeyCode: androidKeyCode,
        );
        return true;
      case _PhysicalToken.dirLeft:
        _dirLeft = pressed;
        _recomputeAxes(
          driver: driver,
          rawLabel: rawLabel,
          androidKeyCode: androidKeyCode,
        );
        return true;
      case _PhysicalToken.dirRight:
        _dirRight = pressed;
        _recomputeAxes(
          driver: driver,
          rawLabel: rawLabel,
          androidKeyCode: androidKeyCode,
        );
        return true;
      default:
        break;
    }

    final cfg = config;
    final isPointer = _isSingleStickPointerMode;

    // 2. Mode toggle button
    if (token == _PhysicalToken.modeToggle) {
      if (pressed && _configOverride == null) {
        final next = _settings.toggleMode();
        reset(driver: driver);
        _publishTelemetry(
          rawLabel: rawLabel,
          androidKeyCode: androidKeyCode,
          actionLabel: 'Cambio → ${next.shortLabel}',
        );
      }
      return true;
    }

    // 3. Dedicated recenter (thumbstick click L3/R3): also centers gyro laser!
    if (token == _PhysicalToken.recenter) {
      if (pressed) {
        _relativeX = _relativeY = 0.0;
        _hasRelativeAim = false;
        _laserX = 0.0;
        _laserY = 0.0;
        _pointerActive = false;
        _gyroPointerActive = false;
        _recenterPulse = true;
        driver?.updatePointer(0.0, 0.0, active: false);
        driver?.pulseRecenter();
        _publishTelemetry(
          rawLabel: rawLabel,
          androidKeyCode: androidKeyCode,
          actionLabel: 'Recentrar vista y láser',
        );
      }
      return true;
    }

    // 4. Direct Back (Escape / Backspace / Android BACK) always maps to B/Back
    if (token == _PhysicalToken.directBack) {
      _btnB = pressed;
      _isActionPressed = pressed;
      driver?.updateButton(VrGamepadButton.b, pressed);
      _publishTelemetry(
        rawLabel: rawLabel,
        androidKeyCode: androidKeyCode,
        actionLabel: pressed ? 'Atrás (B)' : 'Soltar Atrás',
      );
      return true;
    }

    // 5. Explicit L2 / R2 triggers
    if (token == _PhysicalToken.analogL2 || token == _PhysicalToken.analogR2) {
      final isRight = (token == _PhysicalToken.analogR2) != cfg.swapTriggers;
      if (isRight) {
        _btnZR = pressed;
        _btnR = pressed;
        _throttle = pressed ? 1.0 : 0.0;
        if (isPointer || _gyroPointerActive) {
          _isTriggerPressed = pressed;
        }
        driver?.updateTrigger(VrGamepadButton.r2, pressed ? 1.0 : 0.0);
        _publishTelemetry(
          rawLabel: rawLabel,
          androidKeyCode: androidKeyCode,
          actionLabel: isPointer || _gyroPointerActive
              ? 'Gatillo Primario (R2)'
              : 'Gatillo R2',
        );
      } else {
        _btnZL = pressed;
        _btnL = pressed;
        _brake = pressed ? 1.0 : 0.0;
        driver?.updateTrigger(VrGamepadButton.l2, pressed ? 1.0 : 0.0);
        _publishTelemetry(
          rawLabel: rawLabel,
          androidKeyCode: androidKeyCode,
          actionLabel: 'Gatillo L2',
        );
      }
      return true;
    }

    // 6. Rear triggers / bumpers R1 & L1
    if (token == _PhysicalToken.upperTrigger ||
        token == _PhysicalToken.lowerTrigger) {
      final isUpper =
          (token == _PhysicalToken.upperTrigger) != cfg.swapTriggers;
      if (isPointer && !vrPark) {
        if (isUpper) {
          _isTriggerPressed = pressed;
          _btnR = pressed;
          driver?.updateTrigger(VrGamepadButton.r2, pressed ? 1.0 : 0.0);
          _publishTelemetry(
            rawLabel: rawLabel,
            androidKeyCode: androidKeyCode,
            actionLabel: 'Gatillo Confirmar (Disparo)',
          );
        } else {
          _btnB = pressed;
          _isActionPressed = pressed;
          driver?.updateButton(VrGamepadButton.b, pressed);
          _publishTelemetry(
            rawLabel: rawLabel,
            androidKeyCode: androidKeyCode,
            actionLabel: 'Gatillo Atrás / Home (B)',
          );
        }
      } else {
        if (isUpper) {
          _btnR = pressed;
          _btnZR = pressed;
          driver?.updateTrigger(VrGamepadButton.r2, pressed ? 1.0 : 0.0);
          _publishTelemetry(
            rawLabel: rawLabel,
            androidKeyCode: androidKeyCode,
            actionLabel: 'Hombro Derecho (R1)',
          );
        } else {
          _btnL = pressed;
          _btnZL = pressed;
          driver?.updateTrigger(VrGamepadButton.l2, pressed ? 1.0 : 0.0);
          _publishTelemetry(
            rawLabel: rawLabel,
            androidKeyCode: androidKeyCode,
            actionLabel: 'Hombro Izquierdo (L1)',
          );
        }
      }
      return true;
    }

    // 7. Start / Select
    if (token == _PhysicalToken.start) {
      _btnY = pressed;
      driver?.updateButton(VrGamepadButton.y, pressed);
      _publishTelemetry(
        rawLabel: rawLabel,
        androidKeyCode: androidKeyCode,
        actionLabel: 'Start / Y',
      );
      return true;
    }
    if (token == _PhysicalToken.select) {
      if (isPointer) {
        _btnX = pressed;
        driver?.updateButton(VrGamepadButton.x, pressed);
        _publishTelemetry(
          rawLabel: rawLabel,
          androidKeyCode: androidKeyCode,
          actionLabel: 'Menú / X',
        );
      } else {
        _btnL = pressed;
        driver?.updateTrigger(VrGamepadButton.l2, pressed ? 1.0 : 0.0);
        _publishTelemetry(
          rawLabel: rawLabel,
          androidKeyCode: androidKeyCode,
          actionLabel: 'Select / L',
        );
      }
      return true;
    }

    // 8. Diamond 4 face buttons (A, B, C/X, D/Y)
    if (isPointer && token == _PhysicalToken.faceC) {
      _walkShiftHeld = pressed;
      if (pressed) {
        _walkShiftMoved = false;
        _btnX = true;
        driver?.updateButton(VrGamepadButton.x, true);
        if (_pointerActive || _mappedX != 0.0 || _mappedY != 0.0) {
          _recomputeAxes(
            driver: driver,
            rawLabel: rawLabel,
            androidKeyCode: androidKeyCode,
          );
        }
        _publishTelemetry(
          rawLabel: rawLabel,
          androidKeyCode: androidKeyCode,
          actionLabel: 'Caminar (mantener + stick) / X',
        );
      } else {
        _btnX = false;
        driver?.updateButton(VrGamepadButton.x, false);
        if (_relativeMotion) _analogX = _analogY = 0.0;
        if (_walkShiftMoved || _hasRelativeAim) {
          _walkShiftMoved = false;
          _recomputeAxes(
            driver: driver,
            rawLabel: rawLabel,
            androidKeyCode: androidKeyCode,
          );
        }
        _publishTelemetry(
          rawLabel: rawLabel,
          androidKeyCode: androidKeyCode,
          actionLabel: 'Soltar C / X',
        );
      }
      return true;
    }

    final rotateDiamond =
        !vrPark && !_isDualStickActive && !isPointer && cfg.rotateStick90Ccw;
    final VrGamepadButton logicalButton;
    if (rotateDiamond) {
      logicalButton = switch (token) {
        _PhysicalToken.faceB => VrGamepadButton.a,
        _PhysicalToken.faceD => VrGamepadButton.b,
        _PhysicalToken.faceC => VrGamepadButton.x,
        _PhysicalToken.faceA => VrGamepadButton.y,
        _ => VrGamepadButton.a,
      };
    } else {
      logicalButton = switch (token) {
        _PhysicalToken.faceA => VrGamepadButton.a,
        _PhysicalToken.faceB => VrGamepadButton.b,
        _PhysicalToken.faceC => VrGamepadButton.x,
        _PhysicalToken.faceD => VrGamepadButton.y,
        _ => VrGamepadButton.a,
      };
    }

    switch (logicalButton) {
      case VrGamepadButton.a:
        _btnA = pressed;
        if (isPointer || _gyroPointerActive) _isTriggerPressed = pressed;
        driver?.updateButton(VrGamepadButton.a, pressed);
        _publishTelemetry(
          rawLabel: rawLabel,
          androidKeyCode: androidKeyCode,
          actionLabel: 'Botón A (Confirmar / Saltar)',
        );
      case VrGamepadButton.b:
        _btnB = pressed;
        _isActionPressed = pressed;
        driver?.updateButton(VrGamepadButton.b, pressed);
        _publishTelemetry(
          rawLabel: rawLabel,
          androidKeyCode: androidKeyCode,
          actionLabel: 'Botón B (Atrás / Home)',
        );
      case VrGamepadButton.x:
        _btnX = pressed;
        driver?.updateButton(VrGamepadButton.x, pressed);
        _publishTelemetry(
          rawLabel: rawLabel,
          androidKeyCode: androidKeyCode,
          actionLabel: 'Botón X (Especial / NES B)',
        );
      case VrGamepadButton.y:
        _btnY = pressed;
        driver?.updateButton(VrGamepadButton.y, pressed);
        _publishTelemetry(
          rawLabel: rawLabel,
          androidKeyCode: androidKeyCode,
          actionLabel: 'Botón Y (Start / Categoría)',
        );
      case VrGamepadButton.l2:
      case VrGamepadButton.r2:
        break;
    }
    return true;
  }

  void _recomputeRightStick({required VrGamepadDriver? driver}) {
    final cfg = config;
    final dz2 = cfg.stickDeadzone * cfg.stickDeadzone;
    final rx = (cfg.invertX ? -_rightStickX : _rightStickX).clamp(-1.0, 1.0);
    final ry = (cfg.invertY ? -_rightStickY : _rightStickY).clamp(-1.0, 1.0);
    final active = rx * rx + ry * ry > dz2;
    _lookX = active ? rx : 0.0;
    _lookY = active ? ry : 0.0;
    driver?.updateStick(
      _lookX,
      _lookY,
      stick: VrGamepadStick.right,
      edgeTurnEnabled: false,
    );
    if (active) {
      _publishTelemetry(
        rawLabel: 'RIGHT STICK',
        actionLabel:
            'Mirar 360° (${_lookX.toStringAsFixed(2)}, ${_lookY.toStringAsFixed(2)})',
      );
    }
  }

  void _recomputeAxes({
    required VrGamepadDriver? driver,
    required String rawLabel,
    int? androidKeyCode,
  }) {
    final cfg = config;
    final digitalX = (_dirRight ? 1.0 : 0.0) - (_dirLeft ? 1.0 : 0.0);
    final digitalY = (_dirUp ? 1.0 : 0.0) - (_dirDown ? 1.0 : 0.0);

    final analogMag2 = _analogX * _analogX + _analogY * _analogY;
    final hatMag2 = _hatX * _hatX + _hatY * _hatY;
    final dz2 = cfg.stickDeadzone * cfg.stickDeadzone;

    double rx;
    double ry;
    bool analogSource = false;
    final relativeAim = _hasRelativeAim && !_walkShiftHeld;
    if (relativeAim) {
      rx = _relativeX;
      ry = _relativeY;
    } else if (analogMag2 > dz2) {
      rx = _analogX;
      ry = _analogY;
      analogSource = true;
    } else if (hatMag2 > dz2) {
      rx = _hatX;
      ry = _hatY;
      analogSource = true;
    } else {
      rx = digitalX;
      ry = digitalY;
    }

    _rawX = rx.clamp(-1.0, 1.0);
    _rawY = ry.clamp(-1.0, 1.0);
    _usingAnalogSource = analogSource;

    double mx = _rawX;
    double my = _rawY;
    if (cfg.invertX) mx = -mx;
    if (cfg.invertY) my = -my;

    if (!_isDualStickActive &&
        cfg.mode == VrMiniControllerMode.retroGamepad &&
        cfg.rotateStick90Ccw) {
      final rotatedX = -my;
      final rotatedY = mx;
      mx = rotatedX;
      my = rotatedY;
    }

    final mag2 = mx * mx + my * my;
    final active = relativeAim || mag2 > dz2;
    _mappedX = active ? mx.clamp(-1.0, 1.0) : 0.0;
    _mappedY = active ? my.clamp(-1.0, 1.0) : 0.0;

    if (_isSingleStickPointerMode) {
      if (_walkShiftHeld) {
        if (active) _walkShiftMoved = true;
        if (_pointerActive && !_gyroPointerActive) {
          _pointerActive = false;
          _laserX = 0.0;
          _laserY = 0.0;
          driver?.updatePointer(0.0, 0.0, active: false);
        }
        _stickX = _mappedX;
        _stickY = _mappedY;
        driver?.updateStick(_stickX, _stickY, edgeTurnEnabled: analogSource);
        _publishTelemetry(
          rawLabel: rawLabel,
          androidKeyCode: androidKeyCode,
          actionLabel: active ? 'Caminar (Modo Apuntador + C)' : 'Detenido',
        );
      } else {
        if (_stickX != 0.0 || _stickY != 0.0) {
          _stickX = 0.0;
          _stickY = 0.0;
          driver?.updateStick(0.0, 0.0, edgeTurnEnabled: false);
        }
        _pointerActive = active;
        _gyroPointerActive = false;
        _laserX = active
            ? (_mappedX * cfg.pointerRangeX).clamp(-1.0, 1.0)
            : 0.0;
        _laserY = active
            ? (_mappedY * cfg.pointerRangeY).clamp(-1.0, 1.0)
            : 0.0;
        driver?.updatePointer(_laserX, _laserY, active: _pointerActive);
        _publishTelemetry(
          rawLabel: rawLabel,
          androidKeyCode: androidKeyCode,
          actionLabel: _pointerActive
              ? 'Puntero Láser (${_laserX.toStringAsFixed(2)}, ${_laserY.toStringAsFixed(2)})'
              : 'Puntero centrado',
        );
      }
      return;
    }

    // Dual-Stick (PS4/PS5/Xbox/8BitDo) or Retro Gamepad: left stick walks!
    // Never clear a live external gyroscope pointer when walking with dual-stick.
    if (_pointerActive && !_gyroPointerActive) {
      _pointerActive = false;
      _laserX = 0.0;
      _laserY = 0.0;
      driver?.updatePointer(0.0, 0.0, active: false);
    }
    _stickX = _mappedX;
    _stickY = _mappedY;
    driver?.updateStick(
      _stickX,
      _stickY,
      // Dual-stick controllers have a dedicated right look stick, so keep left
      // stick pure strafe/walk; single-stick retro remotes keep edge turn!
      edgeTurnEnabled: analogSource && !_isDualStickActive,
    );
    _publishTelemetry(
      rawLabel: rawLabel,
      androidKeyCode: androidKeyCode,
      actionLabel: active
          ? (_isDualStickActive
                ? 'Caminar Stick Izq. (${_stickX.toStringAsFixed(2)}, ${_stickY.toStringAsFixed(2)})'
                : 'Joystick Retro (${_stickX.toStringAsFixed(2)}, ${_stickY.toStringAsFixed(2)})')
          : 'Palanca neutral',
    );
  }

  void _publishTelemetry({
    required String rawLabel,
    int? androidKeyCode,
    required String actionLabel,
  }) {
    _settings.reportTelemetry(
      VrMiniControllerTelemetrySnapshot(
        rawX: _rawX,
        rawY: _rawY,
        mappedX: _mappedX,
        mappedY: _mappedY,
        rightX: _lookX,
        rightY: _lookY,
        laserX: _laserX,
        laserY: _laserY,
        pointerActive: _pointerActive,
        gyroPointerActive: _gyroPointerActive,
        walkShiftHeld: _walkShiftHeld,
        detectedKind: effectiveKind,
        lastRawInputLabel: rawLabel,
        lastAndroidKeyCode: androidKeyCode,
        lastMappedAction: actionLabel,
        deviceName: _deviceName,
        nativeAxisSeen: _nativeAxisSeen,
        updatedAt: _clock(),
        leftImuActive: dualHandFusion.leftImuActive,
        rightImuActive: dualHandFusion.rightImuActive,
        laserHeld: _laserHeld,
        laserLatched: _laserLatched,
        interControllerDistanceMeters:
            dualHandFusion.interControllerDistanceMeters,
        distanceSource: dualHandFusion.distanceSource,
        lastKs31Button: _lastKs31Button,
        lastKs31Action: _lastKs31Action,
      ),
    );
  }

  static _PhysicalToken? _tokenFromLogicalKey(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.keyW) {
      return _PhysicalToken.dirUp;
    }
    if (key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.keyS) {
      return _PhysicalToken.dirDown;
    }
    if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.keyA) {
      return _PhysicalToken.dirLeft;
    }
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.keyD) {
      return _PhysicalToken.dirRight;
    }
    if (key == LogicalKeyboardKey.gameButtonA ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.select) {
      return _PhysicalToken.faceA;
    }
    if (key == LogicalKeyboardKey.gameButtonB) {
      return _PhysicalToken.faceB;
    }
    if (key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.backspace ||
        key == LogicalKeyboardKey.goBack) {
      return _PhysicalToken.directBack;
    }
    if (key == LogicalKeyboardKey.gameButtonX ||
        key == LogicalKeyboardKey.gameButtonC) {
      return _PhysicalToken.faceC;
    }
    if (key == LogicalKeyboardKey.gameButtonY ||
        key == LogicalKeyboardKey.gameButtonZ) {
      return _PhysicalToken.faceD;
    }
    if (key == LogicalKeyboardKey.gameButtonRight1) {
      return _PhysicalToken.upperTrigger;
    }
    if (key == LogicalKeyboardKey.gameButtonLeft1) {
      return _PhysicalToken.lowerTrigger;
    }
    if (key == LogicalKeyboardKey.gameButtonRight2) {
      return _PhysicalToken.analogR2;
    }
    if (key == LogicalKeyboardKey.gameButtonLeft2) {
      return _PhysicalToken.analogL2;
    }
    if (key == LogicalKeyboardKey.gameButtonStart) {
      return _PhysicalToken.start;
    }
    if (key == LogicalKeyboardKey.gameButtonSelect) {
      return _PhysicalToken.select;
    }
    if (key == LogicalKeyboardKey.gameButtonThumbLeft ||
        key == LogicalKeyboardKey.gameButtonThumbRight) {
      return _PhysicalToken.recenter;
    }
    if (key == LogicalKeyboardKey.gameButtonMode) {
      return _PhysicalToken.modeToggle;
    }
    return null;
  }

  _PhysicalToken? _vrParkToken(int keyCode) => switch (keyCode) {
    // The media profile can expose the rocker as volume and skip keys.
    24 =>
      config.vrParkVolumeButtons ? _PhysicalToken.faceA : _PhysicalToken.dirUp,
    25 =>
      config.vrParkVolumeButtons
          ? _PhysicalToken.directBack
          : _PhysicalToken.dirDown,
    87 || 90 => _PhysicalToken.dirRight,
    88 || 89 => _PhysicalToken.dirLeft,
    27 || 79 || 85 || 126 || 127 => _PhysicalToken.faceA, // Camera / play
    86 => _PhysicalToken.directBack,
    _ => null,
  };

  static _PhysicalToken? _tokenFromAndroidKeyCode(int keyCode) {
    return switch (keyCode) {
      19 || 51 => _PhysicalToken.dirUp, // DPAD_UP, W
      20 || 47 => _PhysicalToken.dirDown, // DPAD_DOWN, S
      21 || 29 => _PhysicalToken.dirLeft, // DPAD_LEFT, A
      22 || 32 => _PhysicalToken.dirRight, // DPAD_RIGHT, D
      96 || 23 || 66 || 62 || 188 || 38 => _PhysicalToken.faceA,
      97 || 189 || 39 => _PhysicalToken.faceB,
      4 || 111 => _PhysicalToken.directBack,
      99 || 98 || 190 || 49 => _PhysicalToken.faceC,
      100 || 101 || 191 || 37 => _PhysicalToken.faceD,
      103 || 193 => _PhysicalToken.upperTrigger,
      102 || 192 => _PhysicalToken.lowerTrigger,
      105 => _PhysicalToken.analogR2,
      104 => _PhysicalToken.analogL2,
      108 => _PhysicalToken.start,
      109 => _PhysicalToken.select,
      106 || 107 => _PhysicalToken.recenter,
      110 => _PhysicalToken.modeToggle,
      _ => null,
    };
  }
}
