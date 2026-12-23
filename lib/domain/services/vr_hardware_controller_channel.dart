import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../utils/enums/vr_hardware_controller_kind.dart';
import '../models/vr_ks31_controller_standard.dart' show VrKs31StandardSpec;
import '../models/vr_verified_controller_profile.dart';
import 'vr_ks31_gesture_detector.dart';
import 'vr_mini_controller_settings.dart';

/// Event kind produced by the native Android `VrHardwareControllerPlugin`.
enum VrRawHardwareEventKind { motion, key, gyro, airMouse, device, reset }

/// Structured raw hardware controller event forwarded from native Android
/// `onGenericMotionEvent` (dual sticks, triggers, air-mouse deltas),
/// `dispatchKeyEvent` (gamepad buttons), `InputDevice.sensorManager` (6-axis
/// controller gyroscope on API 31+), or `InputManager.InputDeviceListener`.
@immutable
class VrRawHardwareControllerEvent {
  /// Window focus or the active HID device was lost, possibly before key-up.
  const VrRawHardwareControllerEvent.reset({
    this.deviceId,
    this.deviceName,
    this.vendorId = 0,
    this.productId = 0,
    this.hand = VrControllerHand.none,
  }) : kind = VrRawHardwareEventKind.reset,
       relative = false,
       keyCode = null,
       keyLabel = null,
       pressed = false,
       repeatCount = 0,
       hasMouseSource = false,
       axisX = 0.0,
       axisY = 0.0,
       rightX = 0.0,
       rightY = 0.0,
       hatX = 0.0,
       hatY = 0.0,
       lTrigger = 0.0,
       rTrigger = 0.0,
       hasRightStick = false,
       gyroX = 0.0,
       gyroY = 0.0,
       gyroZ = 0.0,
       accelX = 0.0,
       accelY = 0.0,
       accelZ = 0.0,
       hasAccel = false,
       dtSeconds = 0.0,
       deltaX = 0.0,
       deltaY = 0.0,
       scrollY = 0.0,
       primaryDown = false,
       secondaryDown = false,
       detectedDevice = null;

  const VrRawHardwareControllerEvent.motion({
    this.deviceId,
    this.deviceName,
    this.vendorId = 0,
    this.productId = 0,
    this.hand = VrControllerHand.none,
    this.relative = false,
    this.axisX = 0.0,
    this.axisY = 0.0,
    this.rightX = 0.0,
    this.rightY = 0.0,
    this.hatX = 0.0,
    this.hatY = 0.0,
    this.lTrigger = 0.0,
    this.rTrigger = 0.0,
    this.hasRightStick = false,
  }) : kind = VrRawHardwareEventKind.motion,
       keyCode = null,
       keyLabel = null,
       pressed = false,
       repeatCount = 0,
       hasMouseSource = false,
       gyroX = 0.0,
       gyroY = 0.0,
       gyroZ = 0.0,
       accelX = 0.0,
       accelY = 0.0,
       accelZ = 0.0,
       hasAccel = false,
       dtSeconds = 0.0,
       deltaX = 0.0,
       deltaY = 0.0,
       scrollY = 0.0,
       primaryDown = false,
       secondaryDown = false,
       detectedDevice = null;

  const VrRawHardwareControllerEvent.key({
    required this.keyCode,
    required this.pressed,
    this.deviceId,
    this.vendorId = 0,
    this.productId = 0,
    this.hand = VrControllerHand.none,
    this.keyLabel,
    this.repeatCount = 0,
    this.hasMouseSource = false,
    this.deviceName,
  }) : kind = VrRawHardwareEventKind.key,
       relative = false,
       axisX = 0.0,
       axisY = 0.0,
       rightX = 0.0,
       rightY = 0.0,
       hatX = 0.0,
       hatY = 0.0,
       lTrigger = 0.0,
       rTrigger = 0.0,
       hasRightStick = false,
       gyroX = 0.0,
       gyroY = 0.0,
       gyroZ = 0.0,
       accelX = 0.0,
       accelY = 0.0,
       accelZ = 0.0,
       hasAccel = false,
       dtSeconds = 0.0,
       deltaX = 0.0,
       deltaY = 0.0,
       scrollY = 0.0,
       primaryDown = false,
       secondaryDown = false,
       detectedDevice = null;

  const VrRawHardwareControllerEvent.gyro({
    required this.gyroX,
    required this.gyroY,
    required this.gyroZ,
    required this.dtSeconds,
    this.accelX = 0.0,
    this.accelY = 0.0,
    this.accelZ = 0.0,
    this.hasAccel = false,
    this.deviceId,
    this.deviceName,
    this.vendorId = 0,
    this.productId = 0,
    this.hand = VrControllerHand.none,
  }) : kind = VrRawHardwareEventKind.gyro,
       relative = false,
       axisX = 0.0,
       axisY = 0.0,
       rightX = 0.0,
       rightY = 0.0,
       hatX = 0.0,
       hatY = 0.0,
       lTrigger = 0.0,
       rTrigger = 0.0,
       hasRightStick = false,
       keyCode = null,
       keyLabel = null,
       pressed = false,
       repeatCount = 0,
       hasMouseSource = false,
       deltaX = 0.0,
       deltaY = 0.0,
       scrollY = 0.0,
       primaryDown = false,
       secondaryDown = false,
       detectedDevice = null;

  const VrRawHardwareControllerEvent.airMouse({
    this.deltaX = 0.0,
    this.deltaY = 0.0,
    this.scrollY = 0.0,
    this.primaryDown = false,
    this.secondaryDown = false,
    this.deviceId,
    this.deviceName,
    this.vendorId = 0,
    this.productId = 0,
    this.hand = VrControllerHand.none,
  }) : kind = VrRawHardwareEventKind.airMouse,
       relative = false,
       axisX = 0.0,
       axisY = 0.0,
       rightX = 0.0,
       rightY = 0.0,
       hatX = 0.0,
       hatY = 0.0,
       lTrigger = 0.0,
       rTrigger = 0.0,
       hasRightStick = false,
       keyCode = null,
       keyLabel = null,
       pressed = false,
       repeatCount = 0,
       hasMouseSource = false,
       gyroX = 0.0,
       gyroY = 0.0,
       gyroZ = 0.0,
       accelX = 0.0,
       accelY = 0.0,
       accelZ = 0.0,
       hasAccel = false,
       dtSeconds = 0.0,
       detectedDevice = null;

  const VrRawHardwareControllerEvent.device({
    required VrDetectedHardwareController device,
  }) : kind = VrRawHardwareEventKind.device,
       hand = VrControllerHand.none,
       relative = false,
       deviceId = null,
       deviceName = null,
       vendorId = 0,
       productId = 0,
       axisX = 0.0,
       axisY = 0.0,
       rightX = 0.0,
       rightY = 0.0,
       hatX = 0.0,
       hatY = 0.0,
       lTrigger = 0.0,
       rTrigger = 0.0,
       hasRightStick = false,
       keyCode = null,
       keyLabel = null,
       pressed = false,
       repeatCount = 0,
       hasMouseSource = false,
       gyroX = 0.0,
       gyroY = 0.0,
       gyroZ = 0.0,
       accelX = 0.0,
       accelY = 0.0,
       accelZ = 0.0,
       hasAccel = false,
       dtSeconds = 0.0,
       deltaX = 0.0,
       deltaY = 0.0,
       scrollY = 0.0,
       primaryDown = false,
       secondaryDown = false,
       detectedDevice = device;

  final VrRawHardwareEventKind kind;
  bool get isVrParkKey =>
      kind == VrRawHardwareEventKind.key &&
      VrDetectedHardwareController.isVrPark(deviceId, deviceName);

  final int? deviceId;
  final String? deviceName;
  final int vendorId;
  final int productId;

  /// Hand role (`left` / `right`) for split dual-hand Bluetooth controllers.
  final VrControllerHand hand;

  /// True when axisX/Y are motion deltas from a mouse-style HID remote.
  final bool relative;

  /// Normalized left analog stick X (`-1` left .. `+1` right).
  final double axisX;

  /// Normalized left analog stick Y (`+1` up .. `-1` down).
  final double axisY;

  /// Normalized right analog stick X (`-1` left .. `+1` right).
  final double rightX;

  /// Normalized right analog stick Y (`+1` up .. `-1` down).
  final double rightY;

  /// True when the native device reports dedicated right-stick motion ranges.
  final bool hasRightStick;

  /// Normalized D-pad / HAT X (`-1` left .. `+1` right).
  final double hatX;

  /// Normalized D-pad / HAT Y (`+1` up .. `-1` down).
  final double hatY;

  /// Normalized left analog trigger (`0..1`).
  final double lTrigger;

  /// Normalized right analog trigger (`0..1`).
  final double rTrigger;

  /// Android `KeyEvent.KEYCODE_*` integer when [kind] is [VrRawHardwareEventKind.key].
  final int? keyCode;

  /// The same physical remote also supplies a mouse for the stick.
  final bool hasMouseSource;

  /// Human-readable Android keycode label (e.g. `KEYCODE_BUTTON_A`).
  final String? keyLabel;

  /// True on key down / held repeat; false on key up.
  final bool pressed;

  /// Android `KeyEvent.getRepeatCount()`.
  final int repeatCount;

  /// External controller gyroscope angular rates in rad/s (X=pitch, Y=yaw, Z=roll).
  final double gyroX;
  final double gyroY;
  final double gyroZ;

  /// External controller linear accelerometer vector in m/s² (6-axis IMU).
  final double accelX;
  final double accelY;
  final double accelZ;

  /// True when the native IMU stream also reported a valid accelerometer sample.
  final bool hasAccel;

  /// Integration step in seconds since the prior gyroscope batch.
  final double dtSeconds;

  /// Relative Air Mouse / 3DoF HID mouse movement deltas.
  final double deltaX;
  final double deltaY;
  final double scrollY;
  final bool primaryDown;
  final bool secondaryDown;

  /// Capability snapshot when [kind] is [VrRawHardwareEventKind.device].
  final VrDetectedHardwareController? detectedDevice;

  static VrRawHardwareControllerEvent? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final type = raw['type'] as String?;
    final deviceId = raw['deviceId'] is int ? raw['deviceId'] as int : null;
    final deviceName = raw['deviceName'] as String?;
    final vendorId = raw['vendorId'] is int ? raw['vendorId'] as int : 0;
    final productId = raw['productId'] is int ? raw['productId'] as int : 0;
    final hand = VrControllerHand.fromId(raw['hand'] as String?);

    double readDouble(String key, [double min = -1.0, double max = 1.0]) {
      final v = raw[key];
      return v is num && v.isFinite ? v.toDouble().clamp(min, max) : 0.0;
    }

    if (type == 'reset') {
      return VrRawHardwareControllerEvent.reset(
        deviceId: deviceId,
        deviceName: deviceName,
        vendorId: vendorId,
        productId: productId,
        hand: hand,
      );
    }
    if (type == 'motion') {
      return VrRawHardwareControllerEvent.motion(
        deviceId: deviceId,
        deviceName: deviceName,
        vendorId: vendorId,
        productId: productId,
        hand: hand,
        relative: raw['relative'] == true,
        axisX: readDouble('axisX'),
        // Android MotionEvent AXIS_Y / AXIS_HAT_Y / AXIS_RZ are negative UP; normalize +Y UP.
        axisY: -readDouble('axisY'),
        rightX: readDouble('rightX'),
        rightY: -readDouble('rightY'),
        hatX: readDouble('hatX'),
        hatY: -readDouble('hatY'),
        lTrigger: readDouble('lTrigger', 0.0, 1.0),
        rTrigger: readDouble('rTrigger', 0.0, 1.0),
        hasRightStick: raw['hasRightStick'] == true,
      );
    }

    if (type == 'key') {
      final keyCode = raw['keyCode'];
      if (keyCode is! int) return null;
      final action = raw['action'] as String?;
      final pressed = action == 'down';
      final repeat = raw['repeatCount'] is int ? raw['repeatCount'] as int : 0;
      return VrRawHardwareControllerEvent.key(
        deviceId: deviceId,
        vendorId: vendorId,
        productId: productId,
        hand: hand,
        keyCode: keyCode,
        pressed: pressed,
        keyLabel: raw['keyLabel'] as String?,
        repeatCount: repeat,
        hasMouseSource: raw['hasMouseSource'] == true,
        deviceName: deviceName,
      );
    }

    if (type == 'gyro') {
      final dt = raw['dt'];
      if (dt is! num || !dt.isFinite || dt <= 0 || dt > VrKs31StandardSpec.maxGyroBatchSeconds) {
        return null;
      }
      return VrRawHardwareControllerEvent.gyro(
        deviceId: deviceId,
        deviceName: deviceName,
        vendorId: vendorId,
        productId: productId,
        hand: hand,
        gyroX: readDouble('gx', -35.0, 35.0),
        gyroY: readDouble('gy', -35.0, 35.0),
        gyroZ: readDouble('gz', -35.0, 35.0),
        accelX: readDouble('ax', -80.0, 80.0),
        accelY: readDouble('ay', -80.0, 80.0),
        accelZ: readDouble('az', -80.0, 80.0),
        hasAccel: raw['hasAccel'] == true,
        dtSeconds: dt.toDouble(),
      );
    }

    if (type == 'air_mouse') {
      return VrRawHardwareControllerEvent.airMouse(
        deviceId: deviceId,
        deviceName: deviceName,
        vendorId: vendorId,
        productId: productId,
        hand: hand,
        deltaX: readDouble('deltaX', -500.0, 500.0),
        deltaY: readDouble('deltaY', -500.0, 500.0),
        scrollY: readDouble('scrollY', -20.0, 20.0),
        primaryDown: raw['primaryDown'] == true,
        secondaryDown: raw['secondaryDown'] == true,
      );
    }

    if (type == 'device') {
      final connected = raw['connected'] == true;
      if (!connected) {
        return const VrRawHardwareControllerEvent.device(
          device: VrDetectedHardwareController(),
        );
      }
      final hasLeftStick = raw['hasLeftStick'] == true;
      final hasRightStick = raw['hasRightStick'] == true;
      final hasDpadHat = raw['hasDpadHat'] == true;
      final hasAnalogTriggers = raw['hasAnalogTriggers'] == true;
      final hasGyroscope = raw['hasGyroscope'] == true;
      final hasTouchpad = raw['hasTouchpad'] == true;
      final isAirMouse = raw['isAirMouse'] == true;
      final hasVibrator = raw['hasVibrator'] == true;
      final isSplitPair = raw['isSplitPair'] == true;
      final leftHandConnected = raw['leftHandConnected'] == true;
      final rightHandConnected = raw['rightHandConnected'] == true;
      final leftDeviceName = raw['leftDeviceName'] as String?;
      final rightDeviceName = raw['rightDeviceName'] as String?;
      final leftImuConnected = raw['leftImuConnected'] == true;
      final rightImuConnected = raw['rightImuConnected'] == true;
      final hasDualImu =
          raw['hasDualImu'] == true || (leftImuConnected && rightImuConnected);
      final hasAccelerometer = raw['hasAccelerometer'] == true;
      final verifiedProfile =
          VrVerifiedControllerProfile.fromId(
            raw['verifiedProfileId'] as String?,
          ) ??
          VrVerifiedControllerProfile.match(
            name: deviceName,
            secondaryName: rightDeviceName ?? leftDeviceName,
            vendorId: vendorId,
            productId: productId,
          );
      final kind = VrDetectedHardwareController.classify(
        name: deviceName,
        secondaryName: rightDeviceName ?? leftDeviceName,
        vendorId: vendorId,
        productId: productId,
        hasLeftStick: hasLeftStick,
        hasRightStick: hasRightStick,
        hasGyroscope: hasGyroscope,
        isAirMouse: isAirMouse,
        isSplitPair: isSplitPair,
        verifiedProfile: verifiedProfile,
      );
      return VrRawHardwareControllerEvent.device(
        device: VrDetectedHardwareController(
          deviceId: deviceId,
          name: deviceName,
          vendorId: vendorId,
          productId: productId,
          kind: kind,
          verifiedProfile: verifiedProfile,
          hasLeftStick: hasLeftStick,
          hasRightStick: hasRightStick,
          hasDpadHat: hasDpadHat,
          hasAnalogTriggers: hasAnalogTriggers,
          hasGyroscope: hasGyroscope,
          hasTouchpad: hasTouchpad,
          isAirMouse: isAirMouse,
          hasVibrator: hasVibrator,
          isSplitPair: isSplitPair || (leftHandConnected && rightHandConnected),
          leftHandConnected: leftHandConnected,
          rightHandConnected: rightHandConnected,
          leftDeviceName: leftDeviceName,
          rightDeviceName: rightDeviceName,
          leftImuConnected: leftImuConnected,
          rightImuConnected: rightImuConnected,
          hasDualImu: hasDualImu,
          hasAccelerometer: hasAccelerometer,
          leftBatteryPercent: (raw['leftBatteryPercent'] as num?)?.toInt(),
          rightBatteryPercent: (raw['rightBatteryPercent'] as num?)?.toInt(),
          batteryPercent: (raw['batteryPercent'] as num?)?.toInt(),
        ),
      );
    }

    return null;
  }
}

/// System panels are handled once by the active host, never by the scene.
enum VrHardwareMenuAction {
  apps,
  settings,
  quickMenu,
  voiceStart,
  voiceStop,
  wordsphere,
  musicToggle,
}

/// Platform channel bridge to Android's native `VrHardwareControllerPlugin`.
class VrHardwareControllerChannel {
  VrHardwareControllerChannel._();

  static final VrHardwareControllerChannel instance =
      VrHardwareControllerChannel._();

  static const EventChannel _eventChannel = EventChannel(
    'vrlizate/hardware_controller/events',
  );
  static const MethodChannel _controlChannel = MethodChannel(
    'vrlizate/hardware_controller/control',
  );

  final StreamController<VrRawHardwareControllerEvent> _controller =
      StreamController<VrRawHardwareControllerEvent>.broadcast(sync: true);

  final _diagnostics = StreamController<VrRawHardwareControllerEvent>.broadcast(
    sync: true,
  );
  Stream<VrRawHardwareControllerEvent> get diagnosticEvents =>
      _diagnostics.stream;
  bool get isTesting => _diagnosticUsers > 0;

  final _menus = StreamController<VrHardwareMenuAction>.broadcast(sync: true);
  final _heldMenus = <(int, VrHardwareMenuAction)>{};
  bool _ks31LeftShoulderHeld = false;
  bool _ks31RightShoulderHeld = false;
  bool _ks31MusicChordConsumed = false;

  Stream<VrHardwareMenuAction> get menuActions => _menus.stream;

  StreamSubscription<dynamic>? _nativeSub;
  // In media mode some VR-PARK firmware sends down/up within a single
  // millisecond. Merge adjacent pulses and hold the release long enough
  // for the locomotion tick, without delaying the first press.
  final _heldMedia = <(int, int)>{};
  final _pendingUps = <(int, int), Timer>{};

  // Some VR-PARK firmwares expose only four distinct inputs. Reserve the
  // two mouse triggers for immediate A/B. Only the +/− rocker waits for
  // a second tap. A reset or loss of capture discards unfinished gestures.
  final _rockerDown = <(int, int)>{};
  final _rockerTaps = <int, (int, Timer)>{};

  void _rocker(VrRawHardwareControllerEvent event) {
    final id = event.deviceId!;
    final key = event.keyCode!;
    if (!event.pressed) {
      _rockerDown.remove((id, key));
      return;
    }
    if (event.repeatCount != 0 || !_rockerDown.add((id, key))) return;

    void tap(int code, String label) {
      for (final down in [true, false]) {
        _publish(
          VrRawHardwareControllerEvent.key(
            deviceName: event.deviceName,
            deviceId: id,
            keyCode: code,
            keyLabel: label,
            pressed: down,
          ),
        );
      }
    }

    final first = _rockerTaps.remove(id);
    if (first == null) {
      _rockerTaps[id] = (
        key,
        Timer(const Duration(milliseconds: 350), () {
          _rockerTaps.remove(id);
          final cfg = VrMiniControllerSettings.instance.value;
          if (cfg.vrParkShortcuts && !cfg.vrParkVolumeButtons) {
            tap(key == 24 ? 99 : 100, key == 24 ? 'VOL +' : 'VOL −'); // X / Y
          }
        }),
      );
      return;
    }
    first.$2.cancel();
    if (first.$1 == key) {
      tap(key == 24 ? 103 : 102, key == 24 ? 'VOL + +' : 'VOL − −'); // R / L
    } else {
      tap(key == 25 ? 108 : 109, key == 25 ? 'VOL + −' : 'VOL − +'); // Apps / Settings
    }
  }

  void _cancelPulses() {
    for (final gesture in _rockerTaps.values) {
      gesture.$2.cancel();
    }
    _rockerTaps.clear();
    _rockerDown.clear();
    for (final timer in _pendingUps.values) {
      timer.cancel();
    }
    _pendingUps.clear();
    _heldMenus.clear();
    _heldMedia.clear();
    _ks31LeftShoulderHeld = false;
    _ks31RightShoulderHeld = false;
    _ks31MusicChordConsumed = false;
  }

  void _publish(VrRawHardwareControllerEvent event) {
    if (event.kind == VrRawHardwareEventKind.reset ||
        (event.kind == VrRawHardwareEventKind.device &&
            event.detectedDevice?.isConnected != true)) {
      _cancelPulses();
    }
    if (event.isVrParkKey &&
        event.hasMouseSource &&
        (event.keyCode == 24 || event.keyCode == 25)) {
      final config = VrMiniControllerSettings.instance.value;
      if (config.vrParkShortcuts && !config.vrParkVolumeButtons) {
        _rocker(event);
        return;
      }
    }
    // A test owns all buttons, axes and menus. Send only device lifecycle
    // notifications to the rest of the app while the test is visible.
    if (isTesting) {
      _diagnostics.add(event);
      if (event.kind != VrRawHardwareEventKind.device &&
          event.kind != VrRawHardwareEventKind.reset) {
        return;
      }
    }
    if (event.isVrParkKey && _menus.hasListener) {
      // A remote may use media/Start and Mode/Select for its two system
      // buttons. Android POWER, HOME and the phone's own keys are excluded.
      final menu = switch (event.keyCode) {
        82 || 85 || 108 => VrHardwareMenuAction.apps,
        77 || 109 || 110 => VrHardwareMenuAction.settings,
        _ => null,
      };
      if (menu != null) {
        final id = (event.deviceId!, menu);
        if (!event.pressed) {
          _heldMenus.remove(id);
        } else if (event.repeatCount == 0 && _heldMenus.add(id)) {
          _menus.add(menu);
        }
        return;
      }
    }
    // Official LinYuvo KS31-04 Dual-Hand Standard v1 (Hybrid Meta Quest + Itzli):
    // - Left Capture O (110): ALWAYS Itzli IA Push-to-Talk / Tap-to-Talk (consumed cleanly, zero leak).
    // - Left ZL (104): Itzli IA in Home / Menus / Cinema / Browser (consumed cleanly, zero leak);
    //   when `twoHandActionGameMode == true` (2-hand action games like Selma, Doom, Riviera),
    //   passes through untouched to the game as `triggerLeft` / `gripLeft`!
    // - Left SR (105): Quick WordSphere social bubble.
    // - Right + (108): Unified VRlizate Quick Menu.
    // - Left − (109): VRlizate Settings.
    if (!event.isVrParkKey &&
        event.kind == VrRawHardwareEventKind.key &&
        _menus.hasListener &&
        (event.hand != VrControllerHand.none || event.vendorId == 0x057E)) {
      final devId = event.deviceId ?? 0;
      final isCaptureO = event.hand == VrControllerHand.left && event.keyCode == 110;
      final isZlVoice =
          event.hand == VrControllerHand.left &&
          event.keyCode == 104 &&
          !_twoHandActionGameMode;
      if (isCaptureO || isZlVoice) {
        final holdKey = (devId, VrHardwareMenuAction.voiceStart);
        if (event.pressed) {
          if (event.repeatCount == 0 && _heldMenus.add(holdKey)) {
            _menus.add(VrHardwareMenuAction.voiceStart);
            unawaited(vibrate(VrHapticPattern.voiceReady));
          }
        } else if (_heldMenus.remove(holdKey)) {
          _menus.add(VrHardwareMenuAction.voiceStop);
        }
        // Always consume so talking to Itzli never hits brake/pause/buttonZL in scenes!
        return;
      } else if (event.hand == VrControllerHand.left && event.keyCode == 105) {
        final holdKey = (devId, VrHardwareMenuAction.wordsphere);
        if (!event.pressed) {
          _heldMenus.remove(holdKey);
        } else if (event.repeatCount == 0 && _heldMenus.add(holdKey)) {
          _menus.add(VrHardwareMenuAction.wordsphere);
          unawaited(vibrate(VrHapticPattern.hoverTick, hand: VrHapticHand.left));
        }
        return;
      } else if (event.hand == VrControllerHand.right && event.keyCode == 108) {
        final holdKey = (devId, VrHardwareMenuAction.quickMenu);
        if (!event.pressed) {
          _heldMenus.remove(holdKey);
        } else if (event.repeatCount == 0 && _heldMenus.add(holdKey)) {
          _menus.add(VrHardwareMenuAction.quickMenu);
          unawaited(vibrate(VrHapticPattern.menuToggle));
        }
        return;
      } else if (event.hand == VrControllerHand.left && event.keyCode == 109) {
        final holdKey = (devId, VrHardwareMenuAction.settings);
        if (!event.pressed) {
          _heldMenus.remove(holdKey);
        } else if (event.repeatCount == 0 && _heldMenus.add(holdKey)) {
          _menus.add(VrHardwareMenuAction.settings);
          unawaited(vibrate(VrHapticPattern.menuToggle));
        }
        return;
      } else if ((event.hand == VrControllerHand.left && event.keyCode == 102) ||
          (event.hand == VrControllerHand.right && event.keyCode == 103)) {
        // Joy-Con / LinYuvo KS31-04 L (102) + R (103) chord toggles Gigmeout
        // Music cleanly across every scene without conflicting with + (Menu)
        // or - (Settings). Single L/R presses pass straight through untouched.
        final isLeftL = event.hand == VrControllerHand.left;
        if (isLeftL) {
          _ks31LeftShoulderHeld = event.pressed;
        } else {
          _ks31RightShoulderHeld = event.pressed;
        }
        if (!_ks31LeftShoulderHeld && !_ks31RightShoulderHeld) {
          _ks31MusicChordConsumed = false;
        }
        if (_ks31LeftShoulderHeld &&
            _ks31RightShoulderHeld &&
            event.pressed &&
            event.repeatCount == 0 &&
            !_ks31MusicChordConsumed) {
          _ks31MusicChordConsumed = true;
          _menus.add(VrHardwareMenuAction.musicToggle);
          unawaited(vibrate(VrHapticPattern.menuToggle));
          return;
        }
      }
    }
    if (event.isVrParkKey &&
        const {24, 25, 87, 88, 89, 90}.contains(event.keyCode)) {
      final id = (event.deviceId!, event.keyCode!);
      if (event.pressed) {
        if (event.repeatCount != 0 || !_heldMedia.add(id)) return;
      } else if (!_heldMedia.remove(id)) {
        return;
      }
      final pending = _pendingUps.remove(id);
      pending?.cancel();
      if (!event.pressed) {
        _pendingUps[id] = Timer(const Duration(milliseconds: 120), () {
          _pendingUps.remove(id);
          _controller.add(event);
        });
        return;
      }
      if (pending != null) return;
    }
    _controller.add(event);
  }

  int _captureUsers = 0;
  int _diagnosticUsers = 0;
  bool _twoHandActionGameMode = false;

  /// When `true` (active 2-hand action games such as Legend of Selma, Doom VR,
  /// Riviera Rush), KS31-04 Left `ZL` passes directly to the game as Left
  /// Trigger / Shield / Brake while Left `O` remains dedicated to Itzli IA.
  /// When `false` (Home, Menus, Cinema, YouTube 360°, Browser), both `ZL` and
  /// `O` trigger Itzli IA cleanly without leaking into gameplay.
  bool get twoHandActionGameMode => _twoHandActionGameMode;

  void setTwoHandActionGameMode(bool enabled) {
    if (_twoHandActionGameMode == enabled) return;
    _twoHandActionGameMode = enabled;
    if (enabled) {
      // Clear any stale held voice trigger if switching modes mid-hold.
      _heldMenus.removeWhere((k) => k.$2 == VrHardwareMenuAction.voiceStart);
    }
  }

  Stream<VrRawHardwareControllerEvent> get events {
    _ensureSubscribed();
    return _controller.stream;
  }

  void _ensureSubscribed() {
    if (_nativeSub != null) return;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      _nativeSub = _eventChannel.receiveBroadcastStream().listen(
        (raw) {
          final parsed = VrRawHardwareControllerEvent.tryParse(raw);
          if (parsed != null && !_controller.isClosed) {
            _publish(parsed);
          }
        },
        onError: (_) {
          // Non-fatal if host activity has not registered the optional plugin.
        },
      );
    } catch (_) {
      // Ignore in test/non-Android harnesses.
    }
  }

  void acquireCapture() {
    _ensureSubscribed();
    _captureUsers++;
    if (_captureUsers == 1) {
      unawaited(_invokeControl('setCaptureEnabled', {'enabled': true}));
      unawaited(refreshDetectedControllers());
    }
  }

  void releaseCapture() {
    if (_captureUsers <= 0) return;
    _captureUsers--;
    if (_captureUsers == 0) {
      if (_diagnosticUsers == 0) _cancelPulses();
      unawaited(_invokeControl('setCaptureEnabled', {'enabled': false}));
    }
  }

  void setDiagnosticCapture(bool enabled) {
    _ensureSubscribed();
    if (enabled) {
      _diagnosticUsers++;
      if (_diagnosticUsers == 1) {
        _cancelPulses();
        unawaited(_invokeControl('setDiagnosticCapture', {'enabled': true}));
        unawaited(refreshDetectedControllers());
      }
    } else if (_diagnosticUsers > 0) {
      _diagnosticUsers--;
      if (_diagnosticUsers == 0) {
        _cancelPulses();
        unawaited(_invokeControl('setDiagnosticCapture', {'enabled': false}));
      }
    }
  }

  /// Asks Android to re-scan currently connected Bluetooth/USB controllers and
  /// publish the primary controller's hardware capability snapshot.
  Future<void> refreshDetectedControllers() =>
      _invokeControl('scanDevices', const {});

  /// Fires a standardized tactile haptic pattern on the connected hardware
  /// controller's independent Left and/or Right vibration motor (Android 12+).
  Future<bool> vibrate(
    VrHapticPattern pattern, {
    VrHapticHand? hand,
  }) => vibrateCustom(
    hand: hand ?? pattern.defaultHand,
    durationMs: pattern.durationMs,
    amplitude: pattern.amplitude,
    timings: pattern.timings,
    amplitudes: pattern.amplitudes,
  );

  /// Fires a custom duration/amplitude or waveform rumble on Left/Right/Both motors.
  Future<bool> vibrateCustom({
    VrHapticHand hand = VrHapticHand.both,
    int durationMs = 24,
    int amplitude = 140,
    List<int>? timings,
    List<int>? amplitudes,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      final res = await _controlChannel.invokeMethod<bool>('vibrate', {
        'hand': hand.wireName,
        'durationMs': durationMs.clamp(5, 800),
        'amplitude': amplitude.clamp(1, 255),
        if (timings != null && amplitudes != null) ...{
          'timings': timings,
          'amplitudes': amplitudes,
        },
      });
      return res ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Cancels any active rumble waveform on the specified hand(s).
  Future<void> cancelVibration({VrHapticHand hand = VrHapticHand.both}) =>
      _invokeControl('cancelVibration', {'hand': hand.wireName});

  /// Queries live Android 12+ battery percentages (`0..100` or `null`) for
  /// `left`, `right`, and `single` hardware controllers.
  Future<Map<String, int?>> getBatteryLevels() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const {'left': null, 'right': null, 'single': null};
    }
    try {
      final map = await _controlChannel.invokeMapMethod<String, dynamic>(
        'getBatteryLevels',
      );
      return {
        'left': (map?['left'] as num?)?.toInt(),
        'right': (map?['right'] as num?)?.toInt(),
        'single': (map?['single'] as num?)?.toInt(),
      };
    } on MissingPluginException {
      return const {'left': null, 'right': null, 'single': null};
    } on PlatformException {
      return const {'left': null, 'right': null, 'single': null};
    }
  }

  Future<void> _invokeControl(String method, Map<String, Object?> args) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _controlChannel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // Optional native plugin not registered on this host.
    } on PlatformException {
      // Ignore transient platform channel errors.
    }
  }

  @visibleForTesting
  void debugEmitEvent(VrRawHardwareControllerEvent event) {
    if (!_controller.isClosed) {
      _publish(event);
    }
  }
}
