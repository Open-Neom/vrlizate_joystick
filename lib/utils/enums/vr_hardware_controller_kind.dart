import '../../domain/models/vr_verified_controller_profile.dart';

/// Detected hardware family of a connected Bluetooth or USB controller.
///
/// VRlizate inspects hardware capabilities (`InputDevice` axes, sensors, and
/// sources) plus verified model profiles (including dual-hand split pairs like
/// LinYuvo KS31 / KS42 / KS52 and Switch Joy-Con L+R) to automatically enable
/// the richest input feature set supported by whatever controller the user owns.
enum VrHardwareControllerKind {
  /// No external controller detected yet (or standard keyboard fallback).
  unknown(
    id: 'unknown',
    label: 'Sin control detectado',
    shortLabel: 'Automático',
    capabilitiesSummary:
        'Conecta cualquier mando Bluetooth o USB para detectarlo.',
  ),

  /// Single-stick mini VR remote (VR Box, VRPARK Y1, Shinecon SC-B03, MOCUTE).
  miniSingleStick(
    id: 'mini_single_stick',
    label: 'Mini Control VR (1 palanca)',
    shortLabel: 'Mini VR',
    capabilitiesSummary:
        '1 palanca · 4 botones · 2 gatillos · Apuntador o Retro',
  ),

  /// Full dual-stick gamepad without IMU (Xbox, 8BitDo, GameSir, PS4 clones w/o gyro).
  dualStickStandard(
    id: 'dual_stick_standard',
    label: 'Gamepad Doble Stick (Xbox / PS / 8BitDo)',
    shortLabel: 'Doble Stick',
    capabilitiesSummary:
        'Stick izq. caminar · Stick der. mirar 360° · D-Pad · Gatillos L2/R2',
  ),

  /// Full dual-stick gamepad with real 6-axis IMU (PS4 DualShock 4, PS5 DualSense,
  /// Switch Pro, or verified PS5-style clones exposing Android InputDevice gyro).
  dualStickGyro(
    id: 'dual_stick_gyro',
    label: 'Gamepad Pro con Giroscopio (6-Ejes)',
    shortLabel: 'Pro + Giroscopio',
    capabilitiesSummary:
        '2 sticks · Apuntador láser 3DoF por giroscopio · D-Pad · Gatillos Hall',
  ),

  /// Two independent left & right Bluetooth controllers held one in each hand
  /// for standing VR + PC «Estación Faro» 3D-VR (LinYuvo KS31-04 / KS42 / KS52 / KS53).
  dualHandSplitGyro(
    id: 'dual_hand_split_gyro',
    label: 'Mandos Dual-Hand LinYuvo KS31-04 (Izq + Der)',
    shortLabel: 'KS31-04 Dual-Hand',
    capabilitiesSummary:
        'Mano Izq.: caminar + L/ZL · Mano Der.: mirar 360°, láser 3DoF y A/B/X/Y · Listo para 3D Faro',
  ),

  /// One-handed Bluetooth 6-axis Air Mouse / VR Ring / 3DoF wand emitting
  /// relative HID mouse deltas + click/back buttons.
  airMouseGyro(
    id: 'air_mouse_gyro',
    label: 'Apuntador Giroscópico / Air Mouse 3DoF',
    shortLabel: 'Air Mouse 3DoF',
    capabilitiesSummary:
        'Puntero láser 3DoF por muñeca · Clic confirmar · Botón atrás · Scroll',
  );

  const VrHardwareControllerKind({
    required this.id,
    required this.label,
    required this.shortLabel,
    required this.capabilitiesSummary,
  });

  final String id;
  final String label;
  final String shortLabel;
  final String capabilitiesSummary;

  bool get hasDualStick =>
      this == dualStickStandard ||
      this == dualStickGyro ||
      this == dualHandSplitGyro;

  bool get hasGyroPointer =>
      this == dualStickGyro ||
      this == dualHandSplitGyro ||
      this == airMouseGyro;

  bool get isSplitDualHand => this == dualHandSplitGyro;

  static VrHardwareControllerKind fromId(String? id) {
    for (final kind in values) {
      if (kind.id == id) return kind;
    }
    return VrHardwareControllerKind.unknown;
  }
}

/// Hardware capability snapshot reported when a Bluetooth/USB controller
/// (or a merged Left + Right dual-hand split pair) connects or streams input.
class VrDetectedHardwareController {
  const VrDetectedHardwareController({
    this.deviceId,
    this.name,
    this.vendorId = 0,
    this.productId = 0,
    this.kind = VrHardwareControllerKind.unknown,
    this.verifiedProfile,
    this.hasLeftStick = false,
    this.hasRightStick = false,
    this.hasDpadHat = false,
    this.hasAnalogTriggers = false,
    this.hasGyroscope = false,
    this.hasTouchpad = false,
    this.isAirMouse = false,
    this.hasVibrator = false,
    this.isSplitPair = false,
    this.leftHandConnected = false,
    this.rightHandConnected = false,
    this.leftDeviceName,
    this.rightDeviceName,
    this.leftImuConnected = false,
    this.rightImuConnected = false,
    this.hasDualImu = false,
    this.hasAccelerometer = false,
    this.leftBatteryPercent,
    this.rightBatteryPercent,
    this.batteryPercent,
  });

  final int? deviceId;
  final String? name;
  final int vendorId;
  final int productId;
  final VrHardwareControllerKind kind;
  final VrVerifiedControllerProfile? verifiedProfile;
  final bool hasLeftStick;
  final bool hasRightStick;
  final bool hasDpadHat;
  final bool hasAnalogTriggers;
  final bool hasGyroscope;
  final bool hasTouchpad;
  final bool isAirMouse;
  final bool hasVibrator;

  /// True when VRlizate is fusing two separate Bluetooth halves (`L` + `R`)
  /// into a single standing two-hand VR control pair.
  final bool isSplitPair;
  final bool leftHandConnected;
  final bool rightHandConnected;
  final String? leftDeviceName;
  final String? rightDeviceName;
  final bool leftImuConnected;
  final bool rightImuConnected;
  final bool hasDualImu;
  final bool hasAccelerometer;
  final int? leftBatteryPercent;
  final int? rightBatteryPercent;
  final int? batteryPercent;

  bool get isConnected => kind != VrHardwareControllerKind.unknown;

  static final RegExp _vrParkName = RegExp(
    r'^VR[- ]?PARK(?:[ -]Y1)?$',
    caseSensitive: false,
  );

  /// True when the event comes from a real physical VR-PARK / VRPARK Y1 remote
  /// (never phone hardware buttons, virtual devices, or unrelated keyboards).
  static bool isVrPark(int? deviceId, String? name) =>
      deviceId != null &&
      deviceId > 0 &&
      name != null &&
      _vrParkName.hasMatch(name.trim());

  /// Sanitizes raw Android kernel HID device names so third-party console
  /// trademarks never appear in user-facing UI labels.
  static String? sanitizeUserFacingName(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final lower = trimmed.toLowerCase();
    if (lower.contains('nintendo') ||
        lower.contains('switch') ||
        lower.contains('joy-con') ||
        lower.contains('joycon')) {
      return 'LinYuvo KS31-04';
    }
    return trimmed;
  }

  /// Concise display name preferring verified model metadata when present.
  String get displayLabel {
    if (verifiedProfile != null) {
      if (leftHandConnected && rightHandConnected) {
        return '${verifiedProfile!.displayName} (Izq + Der)';
      }
      if (leftHandConnected) return '${verifiedProfile!.displayName} (Mano Izq.)';
      if (rightHandConnected) return '${verifiedProfile!.displayName} (Mano Der.)';
      return verifiedProfile!.displayName;
    }
    final cleanName = sanitizeUserFacingName(name);
    if (isSplitPair && leftHandConnected && rightHandConnected) {
      return '${cleanName ?? 'LinYuvo KS31-04'} (Izq + Der)';
    }
    return cleanName ?? kind.shortLabel;
  }

  /// Classifies a physical controller from measured Android/HID capabilities,
  /// verified LinYuvo profiles, split-pair state, and conservative model hints.
  static VrHardwareControllerKind classify({
    String? name,
    String? secondaryName,
    int vendorId = 0,
    int productId = 0,
    bool hasLeftStick = false,
    bool hasRightStick = false,
    bool hasGyroscope = false,
    bool isAirMouse = false,
    bool isSplitPair = false,
    VrVerifiedControllerProfile? verifiedProfile,
  }) {
    final resolvedProfile =
        verifiedProfile ??
        VrVerifiedControllerProfile.match(
          name: name,
          secondaryName: secondaryName,
          vendorId: vendorId,
          productId: productId,
        );
    final lower = '${name ?? ''} ${secondaryName ?? ''}'.toLowerCase();

    // 0. Verified dual-hand split controllers (LinYuvo KS31 / KS42 / KS52) or
    //    active Left + Right split Bluetooth pair (Joy-Con L + R).
    final isJoyConHint =
        (vendorId == 0x057E &&
            (productId == 0x2006 || productId == 0x2007)) ||
        lower.contains('joy-con') ||
        lower.contains('joycon');
    if (isSplitPair ||
        resolvedProfile?.isSplitDualHand == true ||
        isJoyConHint) {
      return VrHardwareControllerKind.dualHandSplitGyro;
    }

    final isMiniVrHint =
        lower.contains('vr box') ||
        lower.contains('vrbox') ||
        lower.contains('vrpark') ||
        lower.contains('vr-park') ||
        lower.contains('shinecon') ||
        lower.contains('mocute') ||
        lower.contains('mijoy') ||
        lower.contains('vr-sky') ||
        lower.contains('vr remote') ||
        lower.contains('magicsee');

    // 1. Known mini 1-stick VR remotes (even when paired in HID mouse mode
    //    like VR-PARK / VR Box) stay in miniSingleStick unless dual-stick.
    if (isMiniVrHint && !hasRightStick) {
      return VrHardwareControllerKind.miniSingleStick;
    }

    // 2. Explicit Air Mouse / 3DoF gyro wand (not a dual-stick gamepad)
    if (isAirMouse && !hasRightStick && !hasLeftStick) {
      return VrHardwareControllerKind.airMouseGyro;
    }
    if (!hasRightStick &&
        (lower.contains('air mouse') ||
            lower.contains('airmouse') ||
            lower.contains('g10s') ||
            lower.contains('g20s') ||
            lower.contains('vr ring') ||
            lower.contains('gyro remote'))) {
      return VrHardwareControllerKind.airMouseGyro;
    }

    // 3. Dual-stick gamepads (hardware axis proof takes priority)
    if (hasRightStick) {
      return hasGyroscope
          ? VrHardwareControllerKind.dualStickGyro
          : VrHardwareControllerKind.dualStickStandard;
    }

    // 4. Well-known Sony (0x054C), Nintendo (0x057E), Microsoft (0x045E),
    //    8BitDo (0x2DC8) dual-stick vendors even before first motion sample
    final isSonyOrNintendo =
        vendorId == 0x054C ||
        vendorId == 0x057E ||
        lower.contains('dualsense') ||
        lower.contains('dualshock') ||
        lower.contains('wireless controller') ||
        lower.contains('pro controller') ||
        lower.contains('p4') ||
        lower.contains('ps4') ||
        lower.contains('ps5');
    if (isSonyOrNintendo) {
      return hasGyroscope
          ? VrHardwareControllerKind.dualStickGyro
          : VrHardwareControllerKind.dualStickStandard;
    }

    final isXboxOrDualBrand =
        vendorId == 0x045E ||
        vendorId == 0x2DC8 ||
        lower.contains('xbox') ||
        lower.contains('8bitdo') ||
        lower.contains('gamesir') ||
        lower.contains('backbone') ||
        lower.contains('kishi') ||
        lower.contains('gpd');
    if (isXboxOrDualBrand) {
      return hasGyroscope
          ? VrHardwareControllerKind.dualStickGyro
          : VrHardwareControllerKind.dualStickStandard;
    }

    // 5. Generic single-stick HID controllers
    if (hasLeftStick) {
      return VrHardwareControllerKind.miniSingleStick;
    }

    if (isAirMouse) {
      return VrHardwareControllerKind.airMouseGyro;
    }

    return VrHardwareControllerKind.unknown;
  }

  List<String> get capabilityBadges => [
    if (verifiedProfile != null) 'Verificado VRlizate',
    if (isSplitPair && leftHandConnected && rightHandConnected)
      '2 Manos (Izq + Der)'
    else if (leftHandConnected)
      'Mano Izq.'
    else if (rightHandConnected)
      'Mano Der.'
    else if (hasLeftStick && hasRightStick)
      '2 Sticks'
    else if (hasLeftStick)
      '1 Stick',
    if (verifiedProfile?.hasHallEffectSticks == true) 'Hall Effect',
    if (verifiedProfile?.hasMechanicalButtons == true) 'Botones Mecánicos',
    if (hasGyroscope || verifiedProfile?.hasGyroscope == true)
      'Giroscopio 6-Ejes',
    if (hasDualImu) 'Dual-IMU Izq+Der',
    if (isAirMouse) 'Air Mouse 3DoF',
    if (hasDpadHat) 'D-Pad',
    if (hasAnalogTriggers || verifiedProfile?.hasHallLinearTriggers == true)
      'Gatillos Analógicos',
    if (verifiedProfile?.hasUsbCPerSide == true) 'USB-C',
    if (hasTouchpad) 'Touchpad',
    if (hasVibrator) 'Vibración',
    if (leftBatteryPercent != null && rightBatteryPercent != null)
      'Bat Izq $leftBatteryPercent% · Der $rightBatteryPercent%'
    else if (batteryPercent != null)
      'Batería $batteryPercent%',
  ];

  @override
  bool operator ==(Object other) =>
      other is VrDetectedHardwareController &&
      other.deviceId == deviceId &&
      other.name == name &&
      other.vendorId == vendorId &&
      other.productId == productId &&
      other.kind == kind &&
      other.verifiedProfile == verifiedProfile &&
      other.hasLeftStick == hasLeftStick &&
      other.hasRightStick == hasRightStick &&
      other.hasDpadHat == hasDpadHat &&
      other.hasAnalogTriggers == hasAnalogTriggers &&
      other.hasGyroscope == hasGyroscope &&
      other.hasTouchpad == hasTouchpad &&
      other.isAirMouse == isAirMouse &&
      other.hasVibrator == hasVibrator &&
      other.isSplitPair == isSplitPair &&
      other.leftHandConnected == leftHandConnected &&
      other.rightHandConnected == rightHandConnected &&
      other.leftDeviceName == leftDeviceName &&
      other.rightDeviceName == rightDeviceName &&
      other.leftImuConnected == leftImuConnected &&
      other.rightImuConnected == rightImuConnected &&
      other.hasDualImu == hasDualImu &&
      other.hasAccelerometer == hasAccelerometer &&
      other.leftBatteryPercent == leftBatteryPercent &&
      other.rightBatteryPercent == rightBatteryPercent &&
      other.batteryPercent == batteryPercent;

  @override
  int get hashCode => Object.hashAll([
    deviceId,
    name,
    vendorId,
    productId,
    kind,
    verifiedProfile,
    hasLeftStick,
    hasRightStick,
    hasDpadHat,
    hasAnalogTriggers,
    hasGyroscope,
    hasTouchpad,
    isAirMouse,
    hasVibrator,
    isSplitPair,
    leftHandConnected,
    rightHandConnected,
    leftDeviceName,
    rightDeviceName,
    leftImuConnected,
    rightImuConnected,
    hasDualImu,
    hasAccelerometer,
    leftBatteryPercent,
    rightBatteryPercent,
    batteryPercent,
  ]);
}
