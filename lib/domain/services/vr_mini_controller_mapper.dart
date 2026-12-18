import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:vector_math/vector_math.dart' as vm;
import 'package:vrlizate/vrlizate.dart';

import '../../utils/enums/remote_controller_mode.dart';
import '../../utils/enums/vr_hardware_controller_kind.dart';
import '../../utils/enums/vr_mini_controller_mode.dart';
import '../models/remote_controller_state.dart';
import '../models/vr_mini_controller_config.dart';
import '../models/vr_verified_controller_profile.dart';
import 'vr_hardware_controller_channel.dart';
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
  }) : _configOverride = configOverride,
       _settings = settings ?? VrMiniControllerSettings.instance;

  final VrMiniControllerConfig? _configOverride;
  final VrMiniControllerSettings _settings;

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
  double get stickX => _stickX;
  double get stickY => _stickY;
  double get lookX => _lookX;
  double get lookY => _lookY;
  double get laserX => _laserX;
  double get laserY => _laserY;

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
        hasGyroscope: true,
        hand: hand,
      );
      return _handleGyroSample(event, driver: driver);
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
        final rx = event.rightX.abs() >= event.axisX.abs()
            ? event.rightX
            : event.axisX;
        final ry = event.rightY.abs() >= event.axisY.abs()
            ? event.rightY
            : event.axisY;
        final rt = math.max(event.rTrigger, event.lTrigger);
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
        hand: keyHand,
      );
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

  bool get _isSingleStickPointerMode =>
      !_isDualStickActive &&
      effectiveKind != VrHardwareControllerKind.airMouseGyro &&
      config.mode == VrMiniControllerMode.pointer;

  VrControllerHand _resolveHand(VrRawHardwareControllerEvent event) {
    if (event.hand != VrControllerHand.none) return event.hand;
    return VrControllerHand.infer(name: event.deviceName);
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
    bool hasLeftStick = false,
    bool hasRightStick = false,
    bool hasDpadHat = false,
    bool hasAnalogTriggers = false,
    bool hasGyroscope = false,
    bool isAirMouse = false,
    VrControllerHand hand = VrControllerHand.none,
  }) {
    final mergedLeft = _detected.hasLeftStick || hasLeftStick;
    final mergedRight = _detected.hasRightStick || hasRightStick;
    final mergedHat = _detected.hasDpadHat || hasDpadHat;
    final mergedTriggers = _detected.hasAnalogTriggers || hasAnalogTriggers;
    final mergedGyro = _detected.hasGyroscope || hasGyroscope;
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
        );
    final mergedSplit =
        _detected.isSplitPair ||
        (mergedLeftHand && mergedRightHand) ||
        (verifiedProfile?.isSplitDualHand == true &&
            (mergedLeftHand || mergedRightHand));
    final nextKind = VrDetectedHardwareController.classify(
      name: resolvedName,
      secondaryName: mergedRightName ?? mergedLeftName,
      vendorId: _detected.vendorId,
      productId: _detected.productId,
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
      vendorId: _detected.vendorId,
      productId: _detected.productId,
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
    );
    if (next != _detected) {
      _detected = next;
      _settings.reportDetectedController(next);
    }
  }

  bool _handleGyroSample(
    VrRawHardwareControllerEvent event, {
    required VrGamepadDriver? driver,
  }) {
    final cfg = config;
    if (!cfg.useGyroPointer) return false;
    final dt = event.dtSeconds.clamp(0.0, 0.05);
    if (dt <= 0.0) return false;

    final gx = event.gyroX;
    final gy = event.gyroY;
    if (gx.abs() < 0.015 && gy.abs() < 0.015) return false;

    // On DualShock 4 / DualSense / Switch Pro, +Y is counter-clockwise (left),
    // so -gy moves laser right; +X pitches nose up.
    final gain = cfg.gyroSensitivity;
    final dySign = cfg.invertY ? -1.0 : 1.0;
    _laserX = (_laserX - gy * dt * gain).clamp(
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
      final dySign = cfg.invertY ? 1.0 : -1.0;
      _laserX = (_laserX + event.deltaX * cfg.airMouseSensitivity).clamp(
        -cfg.pointerRangeX,
        cfg.pointerRangeX,
      );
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

    return RemoteControllerState(
      orientation: vm.Quaternion.identity(),
      mode: effectiveMode,
      isTriggerPressed:
          _isTriggerPressed || _btnA || (_btnR && !_isDualStickActive),
      isActionPressed: _isActionPressed || _btnB,
      btnA: _btnA || (isPointerOnly && _isTriggerPressed),
      btnB: _btnB || _isActionPressed,
      btnX: _btnX,
      btnY: _btnY,
      btnL: _btnL,
      btnR: _btnR,
      btnZL: _btnZL,
      btnZR: _btnZR,
      stickX: _stickX,
      stickY: _stickY,
      moveAtEdge: !_isDualStickActive && _usingAnalogSource && mag >= 0.88,
      turnRate: _lookX,
      pitchRate: _lookY,
      dpadX: dpadX,
      dpadY: dpadY,
      steering: _stickX,
      throttle: _throttle > 0.05 ? _throttle : (_btnR ? 1.0 : 0.0),
      brake: _brake > 0.05 ? _brake : (_btnL ? 1.0 : 0.0),
      laserX: pointerOn ? _laserX : 0.0,
      laserY: pointerOn ? _laserY : 0.0,
      laserSlideActive: pointerOn,
      pointerPoseReady: pointerOn || isPointerOnly,
      controllerVisible: pointerOn || isPointerOnly,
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
    final rx = _rightStickX.clamp(-1.0, 1.0);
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
        updatedAt: DateTime.now(),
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
