import 'package:flutter/foundation.dart';
import 'package:vector_math/vector_math.dart' as vm;
import 'package:vrlizate_joystick/vrlizate_joystick.dart';

/// Escenario 1: Remapeo de botones estilo Nintendo/Xbox y aplicación a un
/// snapshot inmutable de mando (`RemoteControllerState`).
void scenarioButtonRemapping() {
  const nintendoSwap = VrButtonMapping(
    swapConfirmCancel: true,
    buttonOverrides: {'Y': 'R'}, // Mapea Y físico al gatillo lógico R
  );

  final rawInput = RemoteControllerState(
    orientation: vm.Quaternion.identity(),
    stickX: 0.45,
    stickY: 0.80,
    btnA: true, // Se convertirá en B (Cancelar)
    btnY: true, // Se convertirá en R (Gatillo)
  );
  final mapped = nintendoSwap.applyToState(rawInput);

  assert(mapped.btnB && !mapped.btnA && mapped.btnR);
  debugPrint(
    '[1] Remapeo aplicado: A->B (${mapped.btnB}), Y->R (${mapped.btnR}), '
    'stick=(${mapped.stickX}, ${mapped.stickY})',
  );
}

/// Escenario 2: Giro cómodo por pasos (Comfort Snap-Turn) y Flick Stick en el stick derecho.
void scenarioSnapTurnAndFlickStick() {
  final look = VrFlickStickController();

  // Empujar el stick derecho al borde emite un pulso discreto anti-mareo.
  final snapPulse = look.update(
    mode: VrRightStickLookMode.comfortSnapTurn,
    x: 0.95,
    y: 0.0,
    dtSeconds: 0.016,
  );
  assert(snapPulse != 0.0);

  // En modo Flick Stick, apuntar al borde gira instantáneamente hacia ese ángulo.
  look.reset();
  final flickTurn = look.update(
    mode: VrRightStickLookMode.flickStick,
    x: 1.0,
    y: 0.0,
    dtSeconds: 0.016,
  );
  assert(flickTurn != 0.0);
  debugPrint(
    '[2] Comfort Snap-Turn=${snapPulse.toStringAsFixed(3)} | '
    'Flick Stick=${flickTurn.toStringAsFixed(3)}',
  );
}

/// Escenario 3: Perfiles de mando dirigidos por la experiencia (Joystick, Volante 3DoF y NES).
void scenarioHostDrivenControllerModes() {
  final modes = [
    RemoteControllerMode.joystick,
    RemoteControllerMode.driving,
    RemoteControllerMode.nes,
  ];
  final drivingState = RemoteControllerState(
    orientation: vm.Quaternion.identity(),
    mode: RemoteControllerMode.driving,
    steering: -0.35,
    throttle: 0.85,
    brake: 0.0,
  );

  assert(modes.length == 3 && drivingState.mode == RemoteControllerMode.driving);
  debugPrint(
    '[3] Modos disponibles: ${modes.map((m) => m.name).join(', ')} | '
    'Volante=${drivingState.steering}, acelerador=${drivingState.throttle}',
  );
}

void main() {
  scenarioButtonRemapping();
  scenarioSnapTurnAndFlickStick();
  scenarioHostDrivenControllerModes();
}
