import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../utils/enums/vr_hardware_controller_kind.dart';
import '../../utils/enums/vr_mini_controller_mode.dart';
import '../models/vr_mini_controller_config.dart';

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

  void setInvertY(bool enabled) {
    unawaited(updateConfig(value.copyWith(invertY: enabled)));
  }

  void setSwapTriggers(bool enabled) {
    unawaited(updateConfig(value.copyWith(swapTriggers: enabled)));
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

  @visibleForTesting
  void resetForTesting([
    VrMiniControllerConfig config = const VrMiniControllerConfig(),
  ]) {
    _restored = false;
    value = config;
    detectedController.value = const VrDetectedHardwareController();
    liveTelemetry.value = const VrMiniControllerTelemetrySnapshot();
  }
}
