/// Hand assignment for split dual-hand Bluetooth VR controllers (such as
/// LinYuvo KS31 / KS42 / KS52 or Nintendo Switch Joy-Con Left + Right pairs).
enum VrControllerHand {
  none('none'),
  left('left'),
  right('right');

  const VrControllerHand(this.id);

  final String id;

  static VrControllerHand fromId(String? raw) => switch (raw?.toLowerCase()) {
    'left' || 'l' => VrControllerHand.left,
    'right' || 'r' => VrControllerHand.right,
    _ => VrControllerHand.none,
  };

  /// Infers left/right hand assignment from standard Bluetooth HID names or
  /// Nintendo Joy-Con product IDs (`0x2006` Left / `0x2007` Right).
  static VrControllerHand infer({
    String? name,
    int vendorId = 0,
    int productId = 0,
  }) {
    if (vendorId == 0x057E) {
      if (productId == 0x2006) return VrControllerHand.left;
      if (productId == 0x2007) return VrControllerHand.right;
    }
    final text = (name ?? '').trim().toLowerCase();
    if (text.isEmpty) return VrControllerHand.none;
    if (_leftHandPattern.hasMatch(text)) return VrControllerHand.left;
    if (_rightHandPattern.hasMatch(text)) return VrControllerHand.right;
    return VrControllerHand.none;
  }

  static final RegExp _leftHandPattern = RegExp(
    r'(\(l\)|\[l\]|\bleft\b|\bizq(?:uierd[oa])?\b|(?:vrlizate|ks(?:31|42|52|53)|joy[- ]?con|linyuvo)[-_ ]l$)',
  );
  static final RegExp _rightHandPattern = RegExp(
    r'(\(r\)|\[r\]|\bright\b|\bder(?:ech[oa])?\b|(?:vrlizate|ks(?:31|42|52|53)|joy[- ]?con|linyuvo)[-_ ]r$)',
  );
}

/// Official hardware recommendation tier inside the VRlizate ecosystem.
enum VrVerifiedControllerTier {
  entry('Entrada'),
  standard('Inicial · Delgado'),
  ergonomic('Ergonómico'),
  pro('Pro · Precisión');

  const VrVerifiedControllerTier(this.labelEs);

  final String labelEs;
}

/// Verified physical dual-hand controller profiles natively supported inside
/// `vrlizate_joystick` (standing 2-hand VR + PC «Estación Faro» 3D-VR).
///
/// User-facing labels stay white-labeled under the **VRlizate** brand even when
/// factory Bluetooth firmware advertises reference OEM model codes.
enum VrVerifiedControllerProfile {
  linyuvoKs31(
    id: 'linyuvo_ks31',
    brand: 'LinYuvo',
    modelCode: 'KS31-04',
    referenceHardwareName: 'LinYuvo KS31-04',
    displayName: 'LinYuvo KS31-04',
    tier: VrVerifiedControllerTier.standard,
    isSplitDualHand: true,
    hasHallEffectSticks: true,
    hasHallLinearTriggers: false,
    hasMechanicalButtons: false,
    hasGyroscope: true,
    hasUsbCPerSide: true,
    batteryMahPerSide: 400,
    recommendedForFaro3d: true,
    summaryEs:
        'LinYuvo KS31-04 · 2 manos Dual-Hand · Sticks Hall Effect · Giroscopio 6 ejes · USB-C',
    pairingHintEs:
        'Empareja ambas mitades LinYuvo KS31-04 (Izq + Der) por Bluetooth; VRlizate las fusiona automáticamente.',
  ),
  linyuvoKs42(
    id: 'linyuvo_ks42',
    brand: 'VRlizate',
    modelCode: 'KS42',
    referenceHardwareName: 'LinYuvo KS42',
    displayName: 'VRlizate Dual-Hand Ergo',
    tier: VrVerifiedControllerTier.ergonomic,
    isSplitDualHand: true,
    hasHallEffectSticks: true,
    hasHallLinearTriggers: false,
    hasMechanicalButtons: false,
    hasGyroscope: true,
    hasUsbCPerSide: true,
    batteryMahPerSide: 500,
    recommendedForFaro3d: true,
    summaryEs:
        'VRlizate Ergonómico · 2 manos separables · Sticks Hall Effect · Giroscopio 6 ejes · USB-C',
    pairingHintEs:
        'Empareja Izq y Der por Bluetooth: Izq. camina/strafe, Der. mira 360° + láser 3DoF.',
  ),
  linyuvoKs52(
    id: 'linyuvo_ks52',
    brand: 'VRlizate',
    modelCode: 'KS52',
    referenceHardwareName: 'LinYuvo KS52',
    displayName: 'VRlizate Dual-Hand Pro',
    tier: VrVerifiedControllerTier.pro,
    isSplitDualHand: true,
    hasHallEffectSticks: true,
    hasHallLinearTriggers: true,
    hasMechanicalButtons: true,
    hasGyroscope: true,
    hasUsbCPerSide: true,
    batteryMahPerSide: 500,
    recommendedForFaro3d: true,
    summaryEs:
        'VRlizate Pro · 2 manos · Sticks y gatillos lineales Hall · Botones mecánicos · Giroscopio 6 ejes',
    pairingHintEs:
        'Empareja Izq y Der por Bluetooth: activa gatillos proporcionales Hall y respuesta mecánica.',
  ),
  linyuvoKs53(
    id: 'linyuvo_ks53',
    brand: 'VRlizate',
    modelCode: 'KS53',
    referenceHardwareName: 'LinYuvo KS53',
    displayName: 'VRlizate Dual-Hand Pro',
    tier: VrVerifiedControllerTier.pro,
    isSplitDualHand: true,
    hasHallEffectSticks: true,
    hasHallLinearTriggers: true,
    hasMechanicalButtons: true,
    hasGyroscope: true,
    hasUsbCPerSide: true,
    batteryMahPerSide: 500,
    recommendedForFaro3d: true,
    summaryEs:
        'VRlizate Pro · 2 manos ergonómicas · Sticks Hall Effect · Giroscopio 6 ejes · USB-C',
    pairingHintEs:
        'Empareja Izq y Der por Bluetooth: agarre Pro con sticks Hall Effect, giroscopio 6 ejes y 3D Faro.',
  );

  const VrVerifiedControllerProfile({
    required this.id,
    required this.brand,
    required this.modelCode,
    required this.referenceHardwareName,
    required this.displayName,
    required this.tier,
    required this.isSplitDualHand,
    required this.hasHallEffectSticks,
    required this.hasHallLinearTriggers,
    required this.hasMechanicalButtons,
    required this.hasGyroscope,
    required this.hasUsbCPerSide,
    required this.batteryMahPerSide,
    required this.recommendedForFaro3d,
    required this.summaryEs,
    required this.pairingHintEs,
  });

  final String id;
  final String brand;
  final String modelCode;
  final String referenceHardwareName;
  final String displayName;
  final VrVerifiedControllerTier tier;
  final bool isSplitDualHand;
  final bool hasHallEffectSticks;
  final bool hasHallLinearTriggers;
  final bool hasMechanicalButtons;
  final bool hasGyroscope;
  final bool hasUsbCPerSide;
  final int batteryMahPerSide;
  final bool recommendedForFaro3d;
  final String summaryEs;
  final String pairingHintEs;

  /// True for split Joy-Con / LinYuvo controllers whose Android `hid-nintendo`
  /// keylayout (`Vendor_057e_Product_2007.kl`) swaps Nintendo printed letters
  /// `A↔B` and `X↔Y` to Xbox positions.
  bool get usesNintendoPrintedFaceLayout => isSplitDualHand;

  static VrVerifiedControllerProfile? fromId(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final profile in values) {
      if (profile.id == id) return profile;
    }
    return null;
  }

  /// Matches a verified VRlizate hardware controller profile from reported
  /// Bluetooth/USB device names (primary and optional paired half) and USB
  /// vendor/product IDs.
  static VrVerifiedControllerProfile? match({
    String? name,
    String? secondaryName,
    int vendorId = 0,
    int productId = 0,
  }) {
    final combined = '${name ?? ''} ${secondaryName ?? ''}'.toLowerCase();
    if (combined.trim().isNotEmpty) {
      if (_ks53Pattern.hasMatch(combined)) {
        return VrVerifiedControllerProfile.linyuvoKs53;
      }
      if (_ks52Pattern.hasMatch(combined)) {
        return VrVerifiedControllerProfile.linyuvoKs52;
      }
      if (_ks42Pattern.hasMatch(combined)) {
        return VrVerifiedControllerProfile.linyuvoKs42;
      }
      if (_ks31Pattern.hasMatch(combined) ||
          combined.contains('united travel') ||
          combined.contains('travel ks')) {
        return VrVerifiedControllerProfile.linyuvoKs31;
      }
      if (combined.contains('vrlizate')) {
        return combined.contains('pro')
            ? VrVerifiedControllerProfile.linyuvoKs53
            : VrVerifiedControllerProfile.linyuvoKs31;
      }
      if (combined.contains('linyuvo')) {
        return VrVerifiedControllerProfile.linyuvoKs31;
      }
    }
    if ((vendorId == 0x057E &&
            (productId == 0x2006 || productId == 0x2007)) ||
        combined.contains('joy-con') ||
        combined.contains('joycon')) {
      return VrVerifiedControllerProfile.linyuvoKs31;
    }
    return null;
  }

  static final RegExp _ks53Pattern = RegExp(r'\bks[-_ ]?53\b');
  static final RegExp _ks52Pattern = RegExp(r'\bks[-_ ]?52\b');
  static final RegExp _ks42Pattern = RegExp(r'\bks[-_ ]?42\b');
  static final RegExp _ks31Pattern = RegExp(r'\bks[-_ ]?31(?:[-_ ]?04)?\b');
}
