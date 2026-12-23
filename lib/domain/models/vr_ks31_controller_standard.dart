import 'package:flutter/foundation.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'vr_verified_controller_profile.dart';

/// Every physical button present on the official **VRlizate Dual-Hand Standard**
/// controller pair (reference hardware: **LinYuvo KS31**, Bluetooth HID VID
/// `0x057E`, PID `0x2006` Left / `0x2007` Right).
///
/// Note: The `T` (Turbo) face buttons and rail Sync buttons are handled locally
/// in controller firmware and do not emit Android HID key events.
enum VrKs31Button {
  // Left hand (0x057E:0x2006)
  dpadUp(VrControllerHand.left, '↑', 'Cruceta Arriba'),
  dpadDown(VrControllerHand.left, '↓', 'Cruceta Abajo'),
  dpadLeft(VrControllerHand.left, '←', 'Cruceta Izquierda'),
  dpadRight(VrControllerHand.left, '→', 'Cruceta Derecha'),
  l(VrControllerHand.left, 'L', 'Bumper Izquierdo L'),
  zl(VrControllerHand.left, 'ZL', 'Gatillo Izquierdo ZL'),
  slLeft(VrControllerHand.left, 'SL (Izq)', 'Riel Superior Izquierdo SL'),
  srLeft(VrControllerHand.left, 'SR (Izq)', 'Riel Inferior Izquierdo SR'),
  minus(VrControllerHand.left, '−', 'Botón Menos (−)'),
  capture(VrControllerHand.left, 'O', 'Botón Captura / Mic (O)'),
  l3(VrControllerHand.left, 'L3', 'Clic Stick Izquierdo L3'),

  // Right hand (0x057E:0x2007)
  a(VrControllerHand.right, 'A', 'Botón A (Derecha)'),
  b(VrControllerHand.right, 'B', 'Botón B (Abajo)'),
  x(VrControllerHand.right, 'X', 'Botón X (Arriba)'),
  y(VrControllerHand.right, 'Y', 'Botón Y (Izquierda)'),
  r(VrControllerHand.right, 'R', 'Bumper Derecho R'),
  zr(VrControllerHand.right, 'ZR', 'Gatillo Derecho ZR'),
  srRight(VrControllerHand.right, 'SR (Der)', 'Riel Superior Derecho SR'),
  slRight(VrControllerHand.right, 'SL (Der)', 'Riel Inferior Derecho SL'),
  plus(VrControllerHand.right, '+', 'Botón Más (+)'),
  home(VrControllerHand.right, 'Home', 'Botón Home (Menú VR / Android)'),
  r3(VrControllerHand.right, 'R3', 'Clic Stick Derecho R3');

  const VrKs31Button(this.hand, this.printedLabel, this.labelEs);

  final VrControllerHand hand;
  final String printedLabel;
  final String labelEs;
}

/// Canonical VRlizate semantic actions defined by the official KS31 Dual-Hand
/// ergonomic standard across Home, Browser, Library, Cinema, PDF, and Games.
enum VrKs31Action {
  confirm('confirm', 'Confirmar / Seleccionar (A)'),
  back('back', 'Atrás / Cerrar (B)'),
  primaryAction('primary_action', 'Acción / Modo (X)'),
  secondaryAction('secondary_action', 'Secundario / Contextual (Y)'),
  laserHold('laser_hold', 'Activar Láser 3D (Mantener ZR · 2×ZR Fijar)'),
  laserFire('laser_fire', 'Clic / Interactuar con Láser (R / A)'),
  navigateBack('nav_back', 'Página / Categoría Anterior (L / ←)'),
  navigateForward('nav_forward', 'Página / Categoría Siguiente (SR / →)'),
  scrollUp('scroll_up', 'Subir / Scroll Arriba (↑)'),
  scrollDown('scroll_down', 'Bajar / Scroll Abajo (↓)'),
  gripLeft('grip_left', 'Gatillo / Escudo Izquierdo (ZL en juegos 2-manos)'),
  gripRight('grip_right', 'Agarre Derecho (SL Der)'),
  passthroughToggle('passthrough', 'Cortina Passthrough MR (SL Izq)'),
  wordsphereQuick('wordsphere', 'Burbuja WordSphere 💬 (SR Izq)'),
  openMenu('menu', 'Menú Principal / Biblioteca VRlizate (+)'),
  openSettings('settings', 'Ajustes / HUD (−)'),
  musicToggle('music_toggle', 'Música Gigmeout (L + R)'),
  voiceAssistant('mic', 'Hablar con Itzli IA (O siempre · ZL en Home/Menús)'),
  sprintTurbo('sprint', 'Sprint / Turbo (L3)'),
  recenterView('recenter', 'Recentrar Vista y Dual-IMU (R3)'),
  calibrateSpan('calibrate_span', 'Calibrar Separación de Mandos (L3 + R3)'),
  osReservedHome('os_home', 'Home del Sistema Android');

  const VrKs31Action(this.semanticId, this.labelEs);

  /// Stable identifier emitted through `VrGamepadDriver.updateSemanticAction`.
  final String semanticId;
  final String labelEs;
}

/// Source currently providing [VrDualHandSpatialState.interControllerDistanceMeters].
enum VrControllerDistanceSource {
  /// Estimated from the dual 6-axis IMU biomechanical shoulder-forearm model.
  biomechanical('Biomecánica Dual-IMU'),

  /// Measured directly by the visor rear camera tracking both illuminated KS31
  /// RGB analog stick LED rings (`24.5 mm` outer diameter).
  opticalRgbRing('Óptica Anillos RGB'),

  /// Smooth real-time blend between optical RGB LED rings and Dual-IMU pose.
  fused('Fusión Óptica + Dual-IMU'),

  /// Default calibrated resting span before motion or optical lock.
  calibratedDefault('Calibración Base');

  const VrControllerDistanceSource(this.labelEs);

  final String labelEs;
}

/// Complete binding entry in the official VRlizate LinYuvo KS31 Dual-Hand spec.
@immutable
class VrKs31ButtonSpec {
  const VrKs31ButtonSpec({
    required this.button,
    required this.androidKeyCode,
    required this.action,
    required this.summaryEs,
    this.isOsReserved = false,
  });

  final VrKs31Button button;

  /// Raw Android `KeyEvent.KEYCODE_*` emitted by `hid-nintendo`
  /// (`Vendor_057e_Product_2006.kl` for Left, `Vendor_057e_Product_2007.kl` for Right).
  final int androidKeyCode;

  final VrKs31Action action;
  final String summaryEs;
  final bool isOsReserved;

  VrControllerHand get hand => button.hand;
  String get printedLabel => button.printedLabel;
}

/// Canonical button table and keycode decoder for the official **VRlizate KS31
/// Dual-Hand Standard**.
///
/// Key hardware facts verified on Android 12–17 `hid-nintendo`:
/// - Left controller (`0x057E:0x2006`): `L=102`, `ZL=104`, `SL=103`, `SR=105`,
///   `-=109`, `O(Capture)=110`, `L3=106`, `D-Pad=19/20/21/22`.
/// - Right controller (`0x057E:0x2007`): `Vendor_057e_Product_2007.kl` swaps
///   Nintendo printed letters to Xbox positions (`KEYCODE_BUTTON_B (97)` is
///   physically printed **`A`**, `KEYCODE_BUTTON_A (96)` is printed **`B`**,
///   `KEYCODE_BUTTON_Y (100)` is printed **`X`**, `KEYCODE_BUTTON_X (99)` is
///   printed **`Y`**), while `R=103`, `ZR=105`, top rail `SR=102`, bottom rail
///   `SL=104`, `+=108`, `R3=107`, and `Home=3` (intercepted by Android OS).
abstract final class VrKs31StandardSpec {
  /// Physical outer diameter of the illuminated KS31 thumbstick RGB LED ring
  /// in meters (`24.5 mm`), used by optical camera triangulation.
  static const double rgbStickRingOuterDiameterMeters = 0.0245;

  /// Default ergonomic resting separation between both hands (`34 cm`).
  static const double defaultRestingSpanMeters = 0.34;

  /// A steady 100 ms batch can finish up to one 50 ms sensor interval later.
  static const double maxGyroBatchSeconds = 0.15;

  /// Double-tap window on `ZR` to toggle 3DoF laser latch ON/OFF.
  static const Duration laserLatchDoubleTapWindow = Duration(milliseconds: 320);

  /// Official Nintendo USB Vendor ID used by LinYuvo KS31 / Joy-Con firmware.
  static const int nintendoVendorId = 0x057E;
  static const int joyConLeftProductId = 0x2006;
  static const int joyConRightProductId = 0x2007;

  /// Complete ordered specification of all 22 physical buttons on the KS31 pair.
  static const List<VrKs31ButtonSpec> allButtons = <VrKs31ButtonSpec>[
    // Left half (0x057E:0x2006)
    VrKs31ButtonSpec(
      button: VrKs31Button.l,
      androidKeyCode: 102,
      action: VrKs31Action.navigateBack,
      summaryEs: 'Atrás rápido / Página o categoría anterior',
    ),
    VrKs31ButtonSpec(
      button: VrKs31Button.zl,
      androidKeyCode: 104,
      action: VrKs31Action.voiceAssistant,
      summaryEs: 'Itzli IA en Home/Menús/Cine · Gatillo/Escudo Izq en juegos 2-manos',
    ),
    VrKs31ButtonSpec(
      button: VrKs31Button.slLeft,
      androidKeyCode: 103,
      action: VrKs31Action.passthroughToggle,
      summaryEs: 'Alternar cortina Passthrough (Realidad Mixta)',
    ),
    VrKs31ButtonSpec(
      button: VrKs31Button.srLeft,
      androidKeyCode: 105,
      action: VrKs31Action.wordsphereQuick,
      summaryEs: 'Abrir burbuja social WordSphere 💬',
    ),
    VrKs31ButtonSpec(
      button: VrKs31Button.minus,
      androidKeyCode: 109,
      action: VrKs31Action.openSettings,
      summaryEs: 'Abrir Ajustes / HUD espacial',
    ),
    VrKs31ButtonSpec(
      button: VrKs31Button.capture,
      androidKeyCode: 110,
      action: VrKs31Action.voiceAssistant,
      summaryEs: 'Hablar con Itzli IA (disponible siempre, incluso en juegos 2-manos)',
    ),
    VrKs31ButtonSpec(
      button: VrKs31Button.l3,
      androidKeyCode: 106,
      action: VrKs31Action.sprintTurbo,
      summaryEs: 'Sprint / Turbo (junto con R3: calibrar distancia)',
    ),
    VrKs31ButtonSpec(
      button: VrKs31Button.dpadUp,
      androidKeyCode: 19,
      action: VrKs31Action.scrollUp,
      summaryEs: 'Scroll arriba / Cruceta arriba',
    ),
    VrKs31ButtonSpec(
      button: VrKs31Button.dpadDown,
      androidKeyCode: 20,
      action: VrKs31Action.scrollDown,
      summaryEs: 'Scroll abajo / Cruceta abajo',
    ),
    VrKs31ButtonSpec(
      button: VrKs31Button.dpadLeft,
      androidKeyCode: 21,
      action: VrKs31Action.navigateBack,
      summaryEs: 'Atrás / Página o categoría anterior',
    ),
    VrKs31ButtonSpec(
      button: VrKs31Button.dpadRight,
      androidKeyCode: 22,
      action: VrKs31Action.navigateForward,
      summaryEs: 'Adelante / Página o categoría siguiente',
    ),

    // Right half (0x057E:0x2007) — un-swapped to match physical printed letters
    VrKs31ButtonSpec(
      button: VrKs31Button.a,
      androidKeyCode: 97, // KEYCODE_BUTTON_B in Android .kl -> printed A
      action: VrKs31Action.confirm,
      summaryEs: 'Confirmar / Seleccionar (letra A impresa)',
    ),
    VrKs31ButtonSpec(
      button: VrKs31Button.b,
      androidKeyCode: 96, // KEYCODE_BUTTON_A in Android .kl -> printed B
      action: VrKs31Action.back,
      summaryEs: 'Atrás / Cerrar ventana (letra B impresa)',
    ),
    VrKs31ButtonSpec(
      button: VrKs31Button.x,
      androidKeyCode: 100, // KEYCODE_BUTTON_Y in Android .kl -> printed X
      action: VrKs31Action.primaryAction,
      summaryEs: 'Acción principal / Modo (letra X impresa)',
    ),
    VrKs31ButtonSpec(
      button: VrKs31Button.y,
      androidKeyCode: 99, // KEYCODE_BUTTON_X in Android .kl -> printed Y
      action: VrKs31Action.secondaryAction,
      summaryEs: 'Acción secundaria / Contextual (letra Y impresa)',
    ),
    VrKs31ButtonSpec(
      button: VrKs31Button.r,
      androidKeyCode: 103,
      action: VrKs31Action.laserFire,
      summaryEs: 'Clic / Interactuar con el objeto apuntado / Disparo',
    ),
    VrKs31ButtonSpec(
      button: VrKs31Button.zr,
      androidKeyCode: 105,
      action: VrKs31Action.laserHold,
      summaryEs: 'Mantener = Láser 3D ON (0 ms) · Doble toque = Fijar Láser',
    ),
    VrKs31ButtonSpec(
      button: VrKs31Button.srRight,
      androidKeyCode: 102,
      action: VrKs31Action.navigateForward,
      summaryEs: 'Riel superior derecho SR · Adelante rápido / Página siguiente',
    ),
    VrKs31ButtonSpec(
      button: VrKs31Button.slRight,
      androidKeyCode: 104,
      action: VrKs31Action.gripRight,
      summaryEs: 'Riel inferior derecho SL · Agarre mano derecha',
    ),
    VrKs31ButtonSpec(
      button: VrKs31Button.plus,
      androidKeyCode: 108,
      action: VrKs31Action.openMenu,
      summaryEs: 'Menú Principal / Biblioteca VRlizate',
    ),
    VrKs31ButtonSpec(
      button: VrKs31Button.r3,
      androidKeyCode: 107,
      action: VrKs31Action.recenterView,
      summaryEs: 'Recentrar vista + calibrar ambos IMUs (junto con L3: distancia)',
    ),
    VrKs31ButtonSpec(
      button: VrKs31Button.home,
      androidKeyCode: 3,
      action: VrKs31Action.osReservedHome,
      summaryEs: 'Interceptado por Android OS (usar + para Menú VRlizate)',
      isOsReserved: true,
    ),
  ];

  /// Looks up the canonical [VrKs31ButtonSpec] for a hardware Android keycode
  /// emitted by either the Left or Right half of a split controller.
  ///
  /// When [unswapNintendoFace] is `true` (default for LinYuvo KS31 / Nintendo
  /// `0x057E:0x2007`), Android's Xbox face-button remap is inverted so every
  /// action matches the physical letter printed on the KS31 (`A`, `B`, `X`, `Y`).
  static VrKs31ButtonSpec? resolveFromAndroidKeyCode({
    required VrControllerHand hand,
    required int keyCode,
    bool unswapNintendoFace = true,
  }) {
    if (hand == VrControllerHand.none) return null;

    var effectiveCode = keyCode;
    if (hand == VrControllerHand.right && !unswapNintendoFace) {
      effectiveCode = switch (keyCode) {
        96 => 97, // Xbox A -> spec A
        97 => 96, // Xbox B -> spec B
        99 => 100, // Xbox X -> spec X
        100 => 99, // Xbox Y -> spec Y
        _ => keyCode,
      };
    }

    for (final spec in allButtons) {
      if (spec.hand == hand && spec.androidKeyCode == effectiveCode) {
        return spec;
      }
    }
    return null;
  }

  /// Looks up the specification for a specific [VrKs31Button].
  static VrKs31ButtonSpec specFor(VrKs31Button button) {
    for (final spec in allButtons) {
      if (spec.button == button) return spec;
    }
    throw StateError('Missing VrKs31ButtonSpec for $button');
  }
}

/// Real-time 6-axis fused orientation and head-relative spatial estimate for
/// one hand of a Dual-Hand VR controller pair.
@immutable
class VrHandPose6Dof {
  VrHandPose6Dof({
    required this.hand,
    vm.Quaternion? orientation,
    this.pitchRad = 0.0,
    this.yawRad = 0.0,
    this.rollRad = 0.0,
    vm.Vector3? headRelativePositionMeters,
    vm.Vector3? gravityVector,
    this.accelMagnitudeG = 1.0,
    this.imuActive = false,
    this.lastSampleAt,
    this.hasAccelerometer = false,
    this.sampleCount = 0,
  }) : orientation = orientation ?? vm.Quaternion.identity(),
       headRelativePositionMeters =
           headRelativePositionMeters ??
           vm.Vector3(
             hand == VrControllerHand.left ? -0.17 : 0.17,
             -0.28,
             -0.34,
           ),
       gravityVector = gravityVector ?? vm.Vector3(0.0, 1.0, 0.0);

  final VrControllerHand hand;
  final vm.Quaternion orientation;
  final double pitchRad;
  final double yawRad;
  final double rollRad;

  /// Estimated controller position in meters relative to visor eye center
  /// (`+X` right, `+Y` up, `-Z` forward).
  final vm.Vector3 headRelativePositionMeters;

  /// Unit gravity-up vector in the controller's canonical VR frame
  /// (`+X` right, `+Y` up, `+Z` back). Flat face-up rest is `(0, 1, 0)`.
  final vm.Vector3 gravityVector;

  /// Latest measured accelerometer magnitude in earth gravities (`1.0 G` at rest).
  final double accelMagnitudeG;

  /// Local receipt time of this hand's last valid IMU sample, never a poll.
  final DateTime? lastSampleAt;
  final bool imuActive;
  final bool hasAccelerometer;
  final int sampleCount;

  double get pitchDeg => pitchRad * 57.29577951308232;
  double get yawDeg => yawRad * 57.29577951308232;
  double get rollDeg => rollRad * 57.29577951308232;
}

/// Complete live spatial & ergonomic state of a **LinYuvo KS31 Dual-Hand**
/// VR pair: both 6-axis IMUs, real-time inter-controller separation distance,
/// hold/latch laser state, grips, and last physical button pressed.
@immutable
class VrDualHandSpatialState {
  VrDualHandSpatialState({
    VrHandPose6Dof? leftHand,
    VrHandPose6Dof? rightHand,
    this.interControllerDistanceMeters =
        VrKs31StandardSpec.defaultRestingSpanMeters,
    this.calibratedRestingSpanMeters =
        VrKs31StandardSpec.defaultRestingSpanMeters,
    this.distanceSource = VrControllerDistanceSource.calibratedDefault,
    this.opticalConfidence = 0.0,
    this.laserActive = false,
    this.laserHeld = false,
    this.laserLatched = false,
    this.laserHand = VrControllerHand.right,
    this.laserX = 0.0,
    this.laserY = 0.0,
    this.leftGripPressed = false,
    this.rightGripPressed = false,
    this.sprintHeld = false,
    this.passthroughToggled = false,
    this.lastButton,
    this.lastAction,
  }) : leftHand = leftHand ?? VrHandPose6Dof(hand: VrControllerHand.left),
       rightHand = rightHand ?? VrHandPose6Dof(hand: VrControllerHand.right);

  final VrHandPose6Dof leftHand;
  final VrHandPose6Dof rightHand;

  /// Real-time 3D distance in meters between Left and Right KS31 controllers.
  final double interControllerDistanceMeters;

  /// User-calibrated resting shoulder/hand separation in meters (`L3 + R3`).
  final double calibratedRestingSpanMeters;

  final VrControllerDistanceSource distanceSource;

  /// Confidence `0..1` of the latest optical RGB LED ring measurement.
  final double opticalConfidence;

  final bool laserActive;
  final bool laserHeld;
  final bool laserLatched;
  final VrControllerHand laserHand;
  final double laserX;
  final double laserY;
  final bool leftGripPressed;
  final bool rightGripPressed;
  final bool sprintHeld;
  final bool passthroughToggled;
  final VrKs31Button? lastButton;
  final VrKs31Action? lastAction;

  /// Inter-controller separation in centimeters for live HUD & diagnostics.
  double get interControllerDistanceCm => interControllerDistanceMeters * 100.0;

  /// True when both Left and Right 6-axis controller IMUs have streamed data.
  bool get hasDualImuStreaming => leftHand.imuActive && rightHand.imuActive;
}
