import 'dart:async';

import 'package:flutter/services.dart';

import 'vr_hardware_controller_channel.dart';
import 'vr_ks31_gesture_detector.dart';
import 'vr_mini_controller_settings.dart';

/// High-level **VRlizate KS31-04 Tactile Haptics Engine** for experiences,
/// games, and spatial UI.
///
/// Routes per-hand rumble (`left`, `right`, `both`) directly to the physical
/// LinYuvo KS31-04 motors via Android `InputDevice.vibratorManager` (and legacy
/// `InputDevice.vibrator` fallback), with gentle per-hand rate-limiting so
/// rapid combat/kerb events never saturate the Bluetooth HID queue. When no
/// hardware motor is active (e.g. 1D visor-only mode), optionally falls back
/// to subtle phone [HapticFeedback].
abstract final class VrKs31Haptics {
  static final Map<VrHapticHand, DateTime> _lastPulseByHand =
      <VrHapticHand, DateTime>{};

  static bool get _hasHardwareController {
    final det = VrMiniControllerSettings.instance.detectedController.value;
    return det.isConnected && (det.hasVibrator || det.isSplitPair);
  }

  /// Fires a standardized [VrHapticPattern] on [hand] (or the pattern's
  /// default hand).
  static Future<bool> pulse(
    VrHapticPattern pattern, {
    VrHapticHand? hand,
    bool phoneFallback = true,
    int minIntervalMs = 28,
  }) async {
    final target = hand ?? pattern.defaultHand;
    if (_isThrottled(target, minIntervalMs)) return false;

    var hardwareFired = false;
    if (_hasHardwareController) {
      hardwareFired = await VrHardwareControllerChannel.instance.vibrate(
        pattern,
        hand: target,
      );
    }
    if (!hardwareFired && phoneFallback) {
      _triggerPhoneFallback(pattern);
    }
    return hardwareFired;
  }

  /// Velocity-scaled melee hit / cyber-saber slice / punch impact.
  static Future<bool> swingImpact({
    VrHapticHand hand = VrHapticHand.right,
    double intensity = 0.8,
    bool heavy = false,
    bool phoneFallback = true,
  }) async {
    if (_isThrottled(hand, 40)) return false;
    final norm = intensity.clamp(0.15, 1.0);
    final durationMs = heavy
        ? (85 + norm * 65).round()
        : (42 + norm * 44).round();
    final amplitude = heavy
        ? (210 + norm * 45).round().clamp(1, 255)
        : (155 + norm * 90).round().clamp(1, 255);

    var hardwareFired = false;
    if (_hasHardwareController) {
      hardwareFired = await VrHardwareControllerChannel.instance.vibrateCustom(
        hand: hand,
        durationMs: durationMs,
        amplitude: amplitude,
      );
    }
    if (!hardwareFired && phoneFallback) {
      if (heavy || norm >= 0.72) {
        unawaited(HapticFeedback.heavyImpact());
      } else {
        unawaited(HapticFeedback.mediumImpact());
      }
    }
    return hardwareFired;
  }

  /// Weapon fire recoil (e.g. shotgun blast, plasma burst, bow release).
  static Future<bool> recoil({
    VrHapticHand hand = VrHapticHand.right,
    bool heavy = false,
    bool phoneFallback = true,
  }) async {
    if (_isThrottled(hand, heavy ? 50 : 28)) return false;
    var hardwareFired = false;
    if (_hasHardwareController) {
      hardwareFired = await VrHardwareControllerChannel.instance.vibrateCustom(
        hand: hand,
        durationMs: heavy ? 92 : 36,
        amplitude: heavy ? 250 : 180,
        timings: heavy ? const <int>[0, 58, 22, 34] : null,
        amplitudes: heavy ? const <int>[0, 255, 0, 155] : null,
      );
    }
    if (!hardwareFired && phoneFallback) {
      unawaited(
        heavy ? HapticFeedback.heavyImpact() : HapticFeedback.lightImpact(),
      );
    }
    return hardwareFired;
  }

  /// Distinct double-thump shield block / parry shockwave (default left hand).
  static Future<bool> shieldParry({
    VrHapticHand hand = VrHapticHand.left,
    bool phoneFallback = true,
  }) async {
    if (_isThrottled(hand, 55)) return false;
    var hardwareFired = false;
    if (_hasHardwareController) {
      hardwareFired = await VrHardwareControllerChannel.instance.vibrateCustom(
        hand: hand,
        durationMs: 110,
        amplitude: 245,
        timings: const <int>[0, 52, 24, 46],
        amplitudes: const <int>[0, 255, 0, 185],
      );
    }
    if (!hardwareFired && phoneFallback) {
      unawaited(HapticFeedback.heavyImpact());
    }
    return hardwareFired;
  }

  /// Directional racing road kerb / drift / explosion vibration.
  static Future<bool> kerbRumble({
    required VrHapticHand hand,
    double intensity = 0.65,
    bool phoneFallback = true,
  }) async {
    if (_isThrottled(hand, 65)) return false;
    final norm = intensity.clamp(0.15, 1.0);
    var hardwareFired = false;
    if (_hasHardwareController) {
      hardwareFired = await VrHardwareControllerChannel.instance.vibrateCustom(
        hand: hand,
        durationMs: (38 + norm * 42).round(),
        amplitude: (125 + norm * 125).round().clamp(1, 255),
      );
    }
    if (!hardwareFired && phoneFallback) {
      unawaited(HapticFeedback.lightImpact());
    }
    return hardwareFired;
  }

  /// Rising ceremonial chime / victory celebration across both hands.
  static Future<bool> celebration({bool phoneFallback = true}) async {
    if (_isThrottled(VrHapticHand.both, 80)) return false;
    var hardwareFired = false;
    if (_hasHardwareController) {
      hardwareFired = await VrHardwareControllerChannel.instance.vibrateCustom(
        hand: VrHapticHand.both,
        durationMs: 180,
        amplitude: 220,
        timings: const <int>[0, 36, 40, 44, 38, 72],
        amplitudes: const <int>[0, 120, 0, 175, 0, 245],
      );
    }
    if (!hardwareFired && phoneFallback) {
      unawaited(HapticFeedback.heavyImpact());
    }
    return hardwareFired;
  }

  static bool _isThrottled(VrHapticHand hand, int minIntervalMs) {
    if (minIntervalMs <= 0) return false;
    final now = DateTime.now();
    final prev = _lastPulseByHand[hand];
    if (prev != null && now.difference(prev).inMilliseconds < minIntervalMs) {
      return true;
    }
    _lastPulseByHand[hand] = now;
    return false;
  }

  static void _triggerPhoneFallback(VrHapticPattern pattern) {
    switch (pattern) {
      case VrHapticPattern.hoverTick:
      case VrHapticPattern.laserToggle:
      case VrHapticPattern.menuToggle:
        unawaited(HapticFeedback.selectionClick());
      case VrHapticPattern.uiConfirm:
      case VrHapticPattern.voiceReady:
        unawaited(HapticFeedback.lightImpact());
      case VrHapticPattern.grab:
      case VrHapticPattern.impactLight:
        unawaited(HapticFeedback.mediumImpact());
      case VrHapticPattern.impactHeavy:
        unawaited(HapticFeedback.heavyImpact());
    }
  }
}
