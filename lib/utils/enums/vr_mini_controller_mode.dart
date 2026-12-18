/// Operating mode for generic single-stick Bluetooth VR mini controllers
/// (such as the VR Box / VRPARK Y1 bundled with VRG Pro viewers).
enum VrMiniControllerMode {
  /// One-handed vertical pointer mode (`@ + C` on VR Box / VRPARK Y1).
  ///
  /// - Thumbstick aims the head-relative 3D laser pointer (`laserX`, `laserY`).
  /// - Holding `C` (`X`) + thumbstick temporarily walks and turns with edge turn.
  /// - Upper rear trigger selects/confirms; lower rear trigger acts as Back
  ///   (hold 850 ms for Home).
  pointer(
    id: 'pointer',
    label: 'Modo Apuntador (1 mano)',
    shortLabel: 'Apuntador',
    subtitle:
        'Vertical en 1 mano (@+C): palanca apunta láser 3D, gatillo superior confirma, '
        'mantén C + palanca para caminar.',
  ),

  /// Two-handed horizontal retro joystick mode (`@ + B` or `@ + C` rotated 90°).
  ///
  /// - Left hand thumbstick drives locomotion + NES/GB/GBC/GBA D-Pad.
  /// - Right hand 4-button diamond maps to South=A, East=B, West=X, North=Y.
  /// - Top triggers map to L / R shoulders.
  retroGamepad(
    id: 'retro_gamepad',
    label: 'Modo Joystick Retro (2 manos)',
    shortLabel: 'Joystick Retro',
    subtitle:
        'Horizontal en 2 manos (@+B): palanca izquierda (caminar / D-Pad NES-GBA), '
        '4 botones a la derecha (A/B/X/Y) y gatillos L/R arriba.',
  );

  const VrMiniControllerMode({
    required this.id,
    required this.label,
    required this.shortLabel,
    required this.subtitle,
  });

  final String id;
  final String label;
  final String shortLabel;
  final String subtitle;

  static VrMiniControllerMode fromId(String? id) {
    for (final mode in values) {
      if (mode.id == id) return mode;
    }
    return VrMiniControllerMode.retroGamepad;
  }
}
