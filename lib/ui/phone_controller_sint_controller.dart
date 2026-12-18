import 'package:flutter/scheduler.dart';
import 'package:sint/sint.dart';
import 'package:vrlizate_commons/vrlizate_commons.dart' show VrSintController;

/// Domain-partitioned SINT controller for [PhoneControllerPage].
///
/// Replaces monolithic page-wide `setState()` rebuilds with 9 independent
/// reactive channels so high-rate 30–60 Hz updates (laser dwell/slide,
/// steering wheel rotation, passthrough curtain gestures, telemetry readouts,
/// and button presses) only repaint their dedicated [Obx] subtrees.
class PhoneControllerSintController extends VrSintController {
  /// Controller mode switch, surface epoch invalidation, or right-stick laser mode.
  final RxInt shellRevision = 0.obs;

  /// Transport link state, status banner, target host, link quality, cast offer,
  /// desktop bridge, advisory banner, and camera hand-sensing toggles.
  final RxInt connectionRevision = 0.obs;

  /// Discrete buttons (A/B/X/Y/L/R/ZL/ZR/Grip/Turbo/Recenter/Pedals),
  /// host button captions, and auto-walk lock visuals.
  final RxInt controlsRevision = 0.obs;

  /// Driving wheel angle, pedal pressures, and pause/resume status (30 Hz).
  final RxInt drivingRevision = 0.obs;

  /// 3DoF laser aim coordinates, steady dwell ring, slide pad, and readiness.
  final RxInt laserRevision = 0.obs;

  /// Wordsphere search overlay visibility and active query state.
  final RxInt wordsphereRevision = 0.obs;

  /// Two-finger passthrough curtain overlay gesture (60 Hz).
  final RxInt passthroughRevision = 0.obs;

  /// Ergonomics preferences, haptics, motion capability, and modal flags.
  final RxInt settingsRevision = 0.obs;

  /// Real-time telemetry footer coordinates and status readout.
  final RxInt telemetryRevision = 0.obs;

  bool get _inBuildPhase =>
      SchedulerBinding.instance.schedulerPhase ==
      SchedulerPhase.persistentCallbacks;

  void _bump(RxInt signal) {
    signal.value = signal.peek + 1;
  }

  /// Runs [mutate] and notifies only the specified reactive UI channels in a
  /// single atomic SINT batch (automatically deferring via `Sint.frameBatch`
  /// if invoked during Flutter's build phase).
  void commit(
    VoidCallback mutate, {
    bool shell = false,
    bool connection = false,
    bool controls = false,
    bool driving = false,
    bool laser = false,
    bool wordsphere = false,
    bool passthrough = false,
    bool settings = false,
    bool telemetry = false,
  }) {
    if (isClosed) return;
    void apply() {
      mutate();
      if (shell) _bump(shellRevision);
      if (connection) _bump(connectionRevision);
      if (controls) _bump(controlsRevision);
      if (driving) _bump(drivingRevision);
      if (laser) _bump(laserRevision);
      if (wordsphere) _bump(wordsphereRevision);
      if (passthrough) _bump(passthroughRevision);
      if (settings) _bump(settingsRevision);
      if (telemetry) _bump(telemetryRevision);
    }

    if (_inBuildPhase) {
      Sint.frameBatch(apply);
    } else {
      Sint.batch(apply);
    }
  }
}
