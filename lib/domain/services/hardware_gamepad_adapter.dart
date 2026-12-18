import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:vrlizate/vrlizate.dart';

import '../models/vr_mini_controller_config.dart';
import 'vr_hardware_controller_channel.dart';
import 'vr_mini_controller_mapper.dart';
import 'vr_mini_controller_settings.dart';

/// Bridges Flutter's [HardwareKeyboard] events AND native Android joystick
/// `MotionEvent` / `KeyEvent` packets from [VrHardwareControllerChannel]
/// directly into a [VrGamepadDriver].
///
/// Supports two user-configurable layouts via [VrMiniControllerSettings]:
/// - **Modo Apuntador (`pointer`)**: 1-handed vertical VR Box / VRPARK Y1
///   (`@+C`) — thumbstick aims the head-relative 3D laser pointer, holding `C`
///   + stick walks with edge turn, upper rear trigger confirms, lower rear
///   trigger acts as Back.
/// - **Modo Joystick Retro (`retroGamepad`)**: 2-handed horizontal (`@+B`, or
///   `@+C` with `rotateStick90Ccw`) — left stick walks + D-Pad, right-hand
///   4-button diamond maps to `A/B/X/Y`, and top triggers act as `L`/`R`.
class HardwareGamepadAdapter {
  final VrGamepadDriver driver;
  final VrMiniControllerMapper _mapper;
  final VrHardwareControllerChannel _nativeChannel;
  final VrMiniControllerSettings _settings;

  StreamSubscription<VrRawHardwareControllerEvent>? _nativeSub;
  bool _attached = false;

  static final _adapters = <HardwareGamepadAdapter>[];
  static bool _overlayCaptured = false;

  /// True while at least one scene-owned [HardwareGamepadAdapter] is attached.
  /// Global fallback bridges check this to avoid emitting duplicate inputs.
  static bool get hasActiveHardwareListener => _adapters.isNotEmpty;

  /// An overlay with its own native event listener takes over from the scene.
  static void setSystemOverlayCapture(bool captured) {
    if (_overlayCaptured == captured) return;
    _overlayCaptured = captured;
    if (captured && _adapters.isNotEmpty) _adapters.last._release();
  }

  bool get _ownsInput =>
      _attached && !_overlayCaptured && identical(_adapters.last, this);

  HardwareGamepadAdapter({
    VrGamepadDriver? driver,
    VrMiniControllerConfig? configOverride,
    VrMiniControllerSettings? settings,
    VrHardwareControllerChannel? nativeChannel,
  }) : driver = driver ?? VrGamepadDriver(),
       _settings = settings ?? VrMiniControllerSettings.instance,
       _nativeChannel = nativeChannel ?? VrHardwareControllerChannel.instance,
       _mapper = VrMiniControllerMapper(
         configOverride: configOverride,
         settings: settings,
       );

  VrMiniControllerMapper get mapper => _mapper;

  void attachToHardware() {
    if (_attached) return;
    _attached = true;
    if (_adapters.isNotEmpty) _adapters.last._release();
    _adapters.add(this);
    HardwareKeyboard.instance.addHandler(_handleHardwareKeyEvent);
    _nativeChannel.acquireCapture();
    _nativeSub = _nativeChannel.events.listen(_handleNativeEvent);
    _settings.addListener(_release);
  }

  void detachFromHardware() {
    if (!_attached) return;
    _attached = false;
    _adapters.remove(this);
    _settings.removeListener(_release);
    _nativeSub?.cancel();
    _nativeSub = null;
    _nativeChannel.releaseCapture();
    HardwareKeyboard.instance.removeHandler(_handleHardwareKeyEvent);
    _mapper.reset(driver: driver);
  }

  void _release() {
    if (!_attached) return;
    _mapper.reset(driver: driver);
  }

  void _handleNativeEvent(VrRawHardwareControllerEvent event) {
    if (!_ownsInput || !driver.isAttached) return;
    _mapper.handleNativeEvent(event, driver: driver);
  }

  bool _handleHardwareKeyEvent(KeyEvent event) {
    if (_nativeChannel.isTesting || !_ownsInput || !driver.isAttached) return false;
    if (_shouldYieldToTextField(event.logicalKey)) return false;
    return _mapper.handleKeyEvent(event, driver: driver);
  }

  static bool _shouldYieldToTextField(LogicalKeyboardKey key) {
    final isGamepadKey =
        key == LogicalKeyboardKey.gameButtonA ||
        key == LogicalKeyboardKey.gameButtonB ||
        key == LogicalKeyboardKey.gameButtonC ||
        key == LogicalKeyboardKey.gameButtonX ||
        key == LogicalKeyboardKey.gameButtonY ||
        key == LogicalKeyboardKey.gameButtonZ ||
        key == LogicalKeyboardKey.gameButtonLeft1 ||
        key == LogicalKeyboardKey.gameButtonRight1 ||
        key == LogicalKeyboardKey.gameButtonLeft2 ||
        key == LogicalKeyboardKey.gameButtonRight2 ||
        key == LogicalKeyboardKey.gameButtonStart ||
        key == LogicalKeyboardKey.gameButtonSelect ||
        key == LogicalKeyboardKey.gameButtonMode ||
        key == LogicalKeyboardKey.gameButtonThumbLeft ||
        key == LogicalKeyboardKey.gameButtonThumbRight;
    if (isGamepadKey) return false;
    final focusContext = FocusManager.instance.primaryFocus?.context;
    return focusContext?.widget is EditableText ||
        focusContext?.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  /// Test hook for raw key handling without registering a process-wide
  /// [HardwareKeyboard] callback.
  bool debugHandleKeyEvent(KeyEvent event) {
    if (!driver.isAttached) return false;
    return _mapper.handleKeyEvent(event, driver: driver);
  }

  /// Test hook for native Android `MotionEvent` / `KeyEvent` packets.
  bool debugHandleNativeEvent(VrRawHardwareControllerEvent event) {
    if (!driver.isAttached) return false;
    return _mapper.handleNativeEvent(event, driver: driver);
  }
}
