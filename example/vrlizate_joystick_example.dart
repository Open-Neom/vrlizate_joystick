import 'package:vector_math/vector_math.dart' as vm;
import 'package:vrlizate_joystick/vrlizate_joystick.dart';

/// Minimal example creating an immutable controller snapshot from
/// `vrlizate_joystick`.
RemoteControllerState buildNeutralControllerState() {
  return RemoteControllerState(
    orientation: vm.Quaternion.identity(),
    stickX: 0.0,
    stickY: 0.0,
    btnA: false,
  );
}

void main() {
  final state = buildNeutralControllerState();
  assert(state.stickX == 0.0 && !state.btnA);
}
