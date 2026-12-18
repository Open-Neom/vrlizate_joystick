import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../utils/enums/vr_hardware_controller_kind.dart';
import '../../utils/enums/vr_mini_controller_mode.dart';
import '../models/vr_ks31_controller_standard.dart';
import '../models/vr_mini_controller_config.dart';
import 'vr_ks31_gesture_detector.dart';

/// Shared persisted configuration, auto-detected hardware capabilities, and
/// live diagnostic telemetry for external Bluetooth/USB VR controllers.
class VrMiniControllerSettings extends ValueNotifier<VrMiniControllerConfig> {
  VrMiniControllerSettings._() : super(const VrMiniControllerConfig());

  static final VrMiniControllerSettings instance = VrMiniControllerSettings._();

  static const String _prefKey = 'vrlizate_mini_controller_config_v1';

  bool _restored = false;

  /// Latest auto-detected external Bluetooth/USB controller and its physical
  /// capabilities (dual-stick, 6-axis gyroscope, D-Pad, analog triggers, etc.).
  final ValueNotifier<VrDetectedHardwareController> detectedController =
      ValueNotifier<VrDetectedHardwareController>(
        const VrDetectedHardwareController(),
      );

  /// Live diagnostic telemetry updated on each physical controller sample.
  final ValueNotifier<VrMiniControllerTelemetrySnapshot> liveTelemetry =
      ValueNotifier<VrMiniControllerTelemetrySnapshot>(
        const VrMiniControllerTelemetrySnapshot(),
      );

  /// Live Dual-Hand 6-axis IMU & inter-controller distance snapshot for
  /// verified split pairs (official LinYuvo KS31 Dual-Hand Standard).
  final ValueNotifier<VrDualHandSpatialState> dualHandState =
      ValueNotifier<VrDualHandSpatialState>(VrDualHandSpatialState());

  final StreamController<VrKs31GestureEvent> _gestureEvents =
      StreamController<VrKs31GestureEvent>.broadcast();

  /// Global broadcast stream of high-level 6-axis Dual-IMU gestures (`swing`,
  /// `shake`, `raiseGuard`, `wristWatchPeek`, `twoHandScale`) emitted by the
  /// active LinYuvo KS31-04 split pair so every VR experience can react to
  /// physical sword slashes, punches, shield guards, throws, and wrist peeks.
  Stream<VrKs31GestureEvent> get gestures => _gestureEvents.stream;

  /// Latest active `wristWatchPeek` state on the left KS31-04 controller.
  final ValueNotifier<bool> wristWatchPeekActive = ValueNotifier<bool>(false);

  /// Latest active `raiseGuard` state on the left KS31-04 controller.
  final ValueNotifier<bool> raiseGuardActive = ValueNotifier<bool>(false);

  /// Loads persisted configuration once; safe to call multiple times.
  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        value = VrMiniControllerConfig.fromJson(decoded);
      }
    } catch (_) {
      // Keep default config when storage is unavailable in tests/sandbox.
    }
  }

  /// Replaces and persists the active controller configuration.
  Future<void> updateConfig(VrMiniControllerConfig next) async {
    if (value == next) return;
    value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, jsonEncode(next.toJson()));
    } catch (_) {
      // Non-fatal in headless tests.
    }
  }

  void setMode(VrMiniControllerMode mode) {
    unawaited(updateConfig(value.copyWith(mode: mode)));
  }

  void setAutoDetectProfile(bool enabled) {
    unawaited(updateConfig(value.copyWith(autoDetectProfile: enabled)));
  }

  void setUseGyroPointer(bool enabled) {
    unawaited(updateConfig(value.copyWith(useGyroPointer: enabled)));
  }

  void setRotateStick90Ccw(bool enabled) {
    unawaited(updateConfig(value.copyWith(rotateStick90Ccw: enabled)));
  }

  void setInvertX(bool enabled) {
    unawaited(updateConfig(value.copyWith(invertX: enabled)));
  }

  void setInvertY(bool enabled) {
    unawaited(updateConfig(value.copyWith(invertY: enabled)));
  }

  void setSwapTriggers(bool enabled) {
    unawaited(updateConfig(value.copyWith(swapTriggers: enabled)));
  }

  void setSplitHoldRForLaser(bool enabled) {
    unawaited(updateConfig(value.copyWith(splitHoldRForLaser: enabled)));
  }

  void setUnswapNintendoFaceButtons(bool enabled) {
    unawaited(
      updateConfig(value.copyWith(unswapNintendoFaceButtons: enabled)),
    );
  }

  /// Cycles between [VrMiniControllerMode.pointer] and
  /// [VrMiniControllerMode.retroGamepad].
  VrMiniControllerMode toggleMode() {
    final next = value.mode == VrMiniControllerMode.pointer
        ? VrMiniControllerMode.retroGamepad
        : VrMiniControllerMode.pointer;
    setMode(next);
    return next;
  }

  void reportDetectedController(VrDetectedHardwareController controller) {
    if (detectedController.value != controller) {
      detectedController.value = controller;
    }
  }

  void reportTelemetry(VrMiniControllerTelemetrySnapshot snapshot) {
    liveTelemetry.value = snapshot;
  }

  void reportDualHandState(VrDualHandSpatialState state) {
    dualHandState.value = state;
  }

  /// Publishes a live Dual-IMU motion gesture to all subscribed VR experiences.
  void reportGesture(VrKs31GestureEvent event) {
    if (event.type == VrKs31GestureType.wristWatchPeek &&
        wristWatchPeekActive.value != event.active) {
      wristWatchPeekActive.value = event.active;
    } else if (event.type == VrKs31GestureType.raiseGuard &&
        raiseGuardActive.value != event.active) {
      raiseGuardActive.value = event.active;
    }
    if (!_gestureEvents.isClosed) {
      _gestureEvents.add(event);
    }
  }

  @visibleForTesting
  void resetForTesting([
    VrMiniControllerConfig config = const VrMiniControllerConfig(),
  ]) {
    _restored = false;
    value = config;
    detectedController.value = const VrDetectedHardwareController();
    liveTelemetry.value = const VrMiniControllerTelemetrySnapshot();
    dualHandState.value = VrDualHandSpatialState();
    wristWatchPeekActive.value = false;
    raiseGuardActive.value = false;
  }
}
