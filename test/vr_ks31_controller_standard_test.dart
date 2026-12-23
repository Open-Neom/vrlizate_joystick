import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;
import 'package:vrlizate/vrlizate.dart';
import 'package:vrlizate_joystick/vrlizate_joystick.dart';

void main() {
  group('Official LinYuvo KS31 Dual-Hand VR Standard', () {
    setUp(() {
      VrMiniControllerSettings.instance.resetForTesting();
    });

    test('auto-detects Nintendo hid-nintendo 0x057E:0x2006/2007 as KS31 with Dual-IMU', () {
      final parsed = VrRawHardwareControllerEvent.tryParse({
        'type': 'device',
        'connected': true,
        'deviceId': 19,
        'deviceName': 'Nintendo Switch Right Joy-Con',
        'vendorId': 0x057E,
        'productId': 0x2007,
        'isSplitPair': true,
        'leftHandConnected': true,
        'rightHandConnected': true,
        'leftDeviceName': 'Nintendo Switch Left Joy-Con',
        'rightDeviceName': 'Nintendo Switch Right Joy-Con',
        'leftImuConnected': true,
        'rightImuConnected': true,
        'hasDualImu': true,
        'hasAccelerometer': true,
        'hasLeftStick': true,
        'hasRightStick': true,
        'hasDpadHat': false,
        'hasAnalogTriggers': false,
        'hasGyroscope': true,
      })!;

      final dev = parsed.detectedDevice!;
      expect(dev.kind, VrHardwareControllerKind.dualHandSplitGyro);
      expect(dev.verifiedProfile, VrVerifiedControllerProfile.linyuvoKs31);
      expect(dev.isSplitPair, isTrue);
      expect(dev.leftImuConnected, isTrue);
      expect(dev.rightImuConnected, isTrue);
      expect(dev.hasDualImu, isTrue);
      expect(dev.hasAccelerometer, isTrue);
      expect(dev.capabilityBadges, contains('Dual-IMU Izq+Der'));
    });

    test('un-swaps Android Vendor_057e_Product_2007.kl so A/B/X/Y match printed KS31 letters', () {
      final arbiter = VrInputArbiter();
      addTearDown(arbiter.dispose);
      final driver = VrGamepadDriver();
      arbiter.attachDriver(driver);

      final recorded = <(VrInputType, Object?, bool)>[];
      arbiter.addListener((event) {
        recorded.add((
          event.type,
          event.data?[VrGamepadDriver.buttonKey],
          event.active,
        ));
      });

      final mapper = VrMiniControllerMapper();
      mapper.handleNativeEvent(
        VrRawHardwareControllerEvent.tryParse({
          'type': 'device',
          'connected': true,
          'deviceId': 19,
          'deviceName': 'Nintendo Switch Right Joy-Con',
          'vendorId': 0x057E,
          'productId': 0x2007,
          'isSplitPair': true,
          'leftHandConnected': true,
          'rightHandConnected': true,
          'hasGyroscope': true,
        })!,
        driver: driver,
      );

      // Android 2007.kl sends KEYCODE_BUTTON_B (97) for physically printed 'A'.
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 19,
          deviceName: 'Nintendo Switch Right Joy-Con',
          vendorId: 0x057E,
          productId: 0x2007,
          hand: VrControllerHand.right,
          keyCode: 97,
          pressed: true,
        ),
        driver: driver,
      );
      expect(mapper.lastKs31Button, VrKs31Button.a);
      expect(recorded.last, (VrInputType.select, VrGamepadButton.a, true));

      // Android 2007.kl sends KEYCODE_BUTTON_A (96) for physically printed 'B'.
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 19,
          deviceName: 'Nintendo Switch Right Joy-Con',
          vendorId: 0x057E,
          productId: 0x2007,
          hand: VrControllerHand.right,
          keyCode: 96,
          pressed: true,
        ),
        driver: driver,
      );
      expect(mapper.lastKs31Button, VrKs31Button.b);
      expect(recorded.last, (VrInputType.back, VrGamepadButton.b, true));

      // Android 2007.kl sends KEYCODE_BUTTON_Y (100) for physically printed 'X'.
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 19,
          deviceName: 'Nintendo Switch Right Joy-Con',
          vendorId: 0x057E,
          productId: 0x2007,
          hand: VrControllerHand.right,
          keyCode: 100,
          pressed: true,
        ),
        driver: driver,
      );
      expect(mapper.lastKs31Button, VrKs31Button.x);
      expect(recorded.last, (VrInputType.trigger, VrGamepadButton.x, true));

      // Android 2007.kl sends KEYCODE_BUTTON_X (99) for physically printed 'Y'.
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 19,
          deviceName: 'Nintendo Switch Right Joy-Con',
          vendorId: 0x057E,
          productId: 0x2007,
          hand: VrControllerHand.right,
          keyCode: 99,
          pressed: true,
        ),
        driver: driver,
      );
      expect(mapper.lastKs31Button, VrKs31Button.y);
      expect(recorded.last, (VrInputType.trigger, VrGamepadButton.y, true));
    });

    test('Hold ZR activates 3D laser at 0 ms, release hides it, double-tap ZR latches ON/OFF, R fires', () {
      var now = DateTime(2026, 12, 18, 10, 0, 0);
      final arbiter = VrInputArbiter();
      addTearDown(arbiter.dispose);
      final driver = VrGamepadDriver();
      arbiter.attachDriver(driver);
      final spatial = VrSpatialInputState();
      arbiter.addListener(spatial.handleEvent);

      final triggers = <(Object?, bool)>[];
      arbiter.addListener((event) {
        if (event.type == VrInputType.trigger) {
          triggers.add((event.data?[VrGamepadDriver.buttonKey], event.active));
        }
      });

      final mapper = VrMiniControllerMapper(clock: () => now);
      mapper.handleNativeEvent(
        VrRawHardwareControllerEvent.tryParse({
          'type': 'device',
          'connected': true,
          'deviceId': 19,
          'deviceName': 'Nintendo Switch Right Joy-Con',
          'vendorId': 0x057E,
          'productId': 0x2007,
          'isSplitPair': true,
          'leftHandConnected': true,
          'rightHandConnected': true,
          'hasGyroscope': true,
          'hasDualImu': true,
        })!,
        driver: driver,
      );

      // Moving right IMU without holding ZR updates 6-axis pose but keeps laser OFF.
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.gyro(
          deviceId: 20,
          deviceName: 'Nintendo Switch Right Joy-Con IMU',
          vendorId: 0x057E,
          productId: 0x2007,
          hand: VrControllerHand.right,
          gyroX: 0.8,
          gyroY: -1.2,
          gyroZ: 0.0,
          accelX: 0.0,
          accelY: 9.81,
          accelZ: 0.0,
          hasAccel: true,
          dtSeconds: 0.05,
        ),
        driver: driver,
      );
      expect(mapper.dualHandState.rightHand.imuActive, isTrue);
      expect(mapper.isPointerActive, isFalse);
      expect(spatial.pointerActive, isFalse);

      // Press & hold ZR (keyCode 105 on Right) -> 3D laser beam turns ON immediately.
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 19,
          hand: VrControllerHand.right,
          vendorId: 0x057E,
          productId: 0x2007,
          keyCode: 105,
          pressed: true,
        ),
        driver: driver,
      );
      expect(mapper.isLaserHeld, isTrue);
      expect(mapper.isPointerActive, isTrue);
      expect(spatial.pointerActive, isTrue);

      // Press R bumper (keyCode 103 on Right) -> fires primary laser click/trigger (R2).
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 19,
          hand: VrControllerHand.right,
          vendorId: 0x057E,
          productId: 0x2007,
          keyCode: 103,
          pressed: true,
        ),
        driver: driver,
      );
      expect(triggers.last, (VrGamepadButton.r2, true));

      // Release ZR after >320 ms -> laser turns OFF immediately!
      now = now.add(const Duration(milliseconds: 500));
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 19,
          hand: VrControllerHand.right,
          vendorId: 0x057E,
          productId: 0x2007,
          keyCode: 105,
          pressed: false,
        ),
        driver: driver,
      );
      expect(mapper.isLaserHeld, isFalse);
      expect(mapper.isLaserLatched, isFalse);
      expect(mapper.isPointerActive, isFalse);
      expect(spatial.pointerActive, isFalse);

      // Quick double-tap ZR within 200 ms -> latches laser ON even after releasing ZR!
      now = now.add(const Duration(milliseconds: 400));
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 19,
          hand: VrControllerHand.right,
          keyCode: 105,
          pressed: true,
        ),
        driver: driver,
      );
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 19,
          hand: VrControllerHand.right,
          keyCode: 105,
          pressed: false,
        ),
        driver: driver,
      );
      now = now.add(const Duration(milliseconds: 180));
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 19,
          hand: VrControllerHand.right,
          keyCode: 105,
          pressed: true,
        ),
        driver: driver,
      );
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 19,
          hand: VrControllerHand.right,
          keyCode: 105,
          pressed: false,
        ),
        driver: driver,
      );
      expect(mapper.isLaserLatched, isTrue);
      expect(mapper.isPointerActive, isTrue);
    });

    test('disambiguates Left & Right rail SL/SR, Back/Forward, Grips, Passthrough, +, -, O, L3/R3', () {
      final arbiter = VrInputArbiter();
      addTearDown(arbiter.dispose);
      final driver = VrGamepadDriver();
      arbiter.attachDriver(driver);

      final semanticActions = <(Object?, bool)>[];
      var recenterCount = 0;
      arbiter.addListener((event) {
        if (event.type == VrInputType.trigger) {
          semanticActions.add((
            event.data?[VrGamepadDriver.buttonKey],
            event.active,
          ));
        } else if (event.type == VrInputType.recenter) {
          recenterCount++;
        }
      });

      final mapper = VrMiniControllerMapper();
      mapper.handleNativeEvent(
        VrRawHardwareControllerEvent.tryParse({
          'type': 'device',
          'connected': true,
          'deviceId': 19,
          'deviceName': 'Nintendo Switch Right Joy-Con',
          'vendorId': 0x057E,
          'productId': 0x2007,
          'isSplitPair': true,
          'leftHandConnected': true,
          'rightHandConnected': true,
          'hasGyroscope': true,
        })!,
        driver: driver,
      );

      void press(VrControllerHand hand, int keyCode, {bool down = true}) {
        mapper.handleNativeEvent(
          VrRawHardwareControllerEvent.key(
            deviceId: hand == VrControllerHand.left ? 21 : 19,
            hand: hand,
            vendorId: 0x057E,
            productId: hand == VrControllerHand.left ? 0x2006 : 0x2007,
            keyCode: keyCode,
            pressed: down,
          ),
          driver: driver,
        );
      }

      // Left L (102) -> nav_back; Right SR (102, top rail!) -> nav_forward!
      press(VrControllerHand.left, 102);
      expect(mapper.lastKs31Button, VrKs31Button.l);
      expect(semanticActions.last, ('nav_back', true));

      press(VrControllerHand.right, 102);
      expect(mapper.lastKs31Button, VrKs31Button.srRight);
      expect(semanticActions.last, ('nav_forward', true));

      // Left SL (103) -> passthrough toggle; Left SR (105) -> wordsphere
      press(VrControllerHand.left, 103);
      expect(mapper.lastKs31Button, VrKs31Button.slLeft);
      expect(mapper.isPassthroughToggled, isTrue);
      expect(semanticActions.last, ('passthrough', true));

      press(VrControllerHand.left, 105);
      expect(mapper.lastKs31Button, VrKs31Button.srLeft);
      expect(semanticActions.last, ('wordsphere', true));

      // Right SL (104, bottom rail!) -> grip_right; Left ZL (104) -> voiceAssistant ('mic')
      press(VrControllerHand.right, 104);
      expect(mapper.lastKs31Button, VrKs31Button.slRight);
      expect(mapper.isRightGripHeld, isTrue);
      expect(semanticActions.last, ('grip_right', true));

      press(VrControllerHand.left, 104);
      expect(mapper.lastKs31Button, VrKs31Button.zl);
      expect(mapper.lastKs31Action, VrKs31Action.voiceAssistant);
      expect(mapper.isLeftGripHeld, isTrue);
      expect(semanticActions.last, ('mic', true));

      // D-Pad Left (21) & Right (22) -> nav_back / nav_forward
      press(VrControllerHand.left, 21);
      expect(semanticActions.last, ('nav_back', true));
      press(VrControllerHand.left, 22);
      expect(semanticActions.last, ('nav_forward', true));

      // Plus (108) -> menu; Minus (109) -> settings; O Capture (110) -> mic
      press(VrControllerHand.right, 108);
      expect(semanticActions.last, ('menu', true));
      press(VrControllerHand.left, 109);
      expect(semanticActions.last, ('settings', true));
      press(VrControllerHand.left, 110);
      expect(semanticActions.last, ('mic', true));

      // L3 (106) -> sprint; L3 + R3 (107) -> calibrateSpan + recenter
      press(VrControllerHand.left, 106);
      expect(mapper.isSprintHeld, isTrue);
      expect(semanticActions.last, ('sprint', true));

      press(VrControllerHand.right, 107);
      expect(mapper.lastKs31Action, VrKs31Action.calibrateSpan);
      expect(recenterCount, 1);
      expect(semanticActions.last, ('calibrate_span', true));
    });

    test('Dual-IMU 6-axis fusion computes biomechanical distance and blends optical RGB ring lock', () {
      var now = DateTime(2026, 12, 18, 12, 0, 0);
      final fusion = VrDualHandImuFusion(clock: () => now);

      expect(
        fusion.interControllerDistanceMeters,
        closeTo(VrKs31StandardSpec.defaultRestingSpanMeters, 1e-4),
      );
      expect(fusion.distanceSource, VrControllerDistanceSource.calibratedDefault);

      // Spread hands outward: Left turns left (+gy -> negative yaw), Right turns right (-gy -> positive yaw)
      // Canonical VR frame flat face-up rest has gravity along +Y (0, 9.81, 0).
      for (var i = 0; i < 20; i++) {
        fusion.ingestSample(
          hand: VrControllerHand.left,
          gyroX: 0.0,
          gyroY: 1.5, // CCW -> outward left
          gyroZ: 0.0,
          accelX: 0.0,
          accelY: 9.81,
          accelZ: 0.0,
          hasAccel: true,
          dtSeconds: 0.02,
        );
        fusion.ingestSample(
          hand: VrControllerHand.right,
          gyroX: 0.0,
          gyroY: -1.5, // CW -> outward right
          gyroZ: 0.0,
          accelX: 0.0,
          accelY: 9.81,
          accelZ: 0.0,
          hasAccel: true,
          dtSeconds: 0.02,
        );
      }
      final spreadDist = fusion.interControllerDistanceMeters;
      expect(fusion.hasDualImu, isTrue);
      expect(fusion.distanceSource, VrControllerDistanceSource.biomechanical);
      expect(spreadDist, greaterThan(0.42));

      // Verify exact non-inverted left/right yaw, pitch, roll, and upright grip!
      final snap = fusion.snapshot();
      expect(snap.leftHand.yawRad, lessThan(-0.3)); // swung LEFT -> negative
      expect(snap.rightHand.yawRad, greaterThan(0.3)); // swung RIGHT -> positive
      expect(snap.rightHand.accelMagnitudeG, closeTo(1.0, 0.05));

      // Optical RGB LED ring tracker sees real separation of 58 cm with high confidence!
      fusion.applyOpticalObservation(
        distanceMeters: 0.58,
        confidence: 0.90,
        leftPositionMeters: vm.Vector3(-0.29, -0.15, -0.45),
        rightPositionMeters: vm.Vector3(0.29, -0.15, -0.45),
        timestamp: now,
      );
      expect(fusion.distanceSource, VrControllerDistanceSource.opticalRgbRing);
      expect(fusion.interControllerDistanceMeters, greaterThan(0.50));

      // Calibrating span while optical lock is active saves the real measured span.
      final calibrated = fusion.calibrateSpanFromCurrentPose();
      expect(calibrated, closeTo(0.58, 1e-4));

      // After optical observation expires (>450 ms), falls back cleanly to biomechanical.
      now = now.add(const Duration(milliseconds: 600));
      fusion.ingestSample(
        hand: VrControllerHand.right,
        gyroX: 0.0,
        gyroY: 0.0,
        gyroZ: 0.0,
        accelX: 0.0,
        accelY: 9.81,
        accelZ: 0.0,
        hasAccel: true,
        dtSeconds: 0.02,
      );
      expect(fusion.distanceSource, VrControllerDistanceSource.biomechanical);
    });

    test('Dual-IMU preserves exact non-inverted left/right/up/down/roll in flat & upright grips', () {
      final fusion = VrDualHandImuFusion();

      // 1. Flat grip: roll LEFT (+gyroZ, +accelX) -> negative roll (CCW/left),
      //    pitch UP (+gyroX, -accelZ) -> positive pitch (+laserY),
      //    yaw LEFT (+gyroY) -> negative yaw (-laserX).
      for (var i = 0; i < 15; i++) {
        fusion.ingestSample(
          hand: VrControllerHand.right,
          gyroX: 0.9, // nose UP
          gyroY: 1.0, // turn LEFT
          gyroZ: 0.7, // roll CCW (LEFT)
          accelX: 3.5, // right edge higher -> rolled LEFT
          accelY: 8.5,
          accelZ: -3.2, // forward (-Z) raised -> pitched UP
          hasAccel: true,
          dtSeconds: 0.02,
        );
      }
      final flatSnap = fusion.snapshot();
      expect(flatSnap.rightHand.yawRad, lessThan(0.0));
      expect(flatSnap.rightHand.pitchRad, greaterThan(0.0));
      expect(flatSnap.rightHand.rollRad, lessThan(0.0));
      final aimNormal = fusion.computeLaserOffset(
        hand: VrControllerHand.right,
        sensitivity: 1.0,
        rangeX: 0.8,
        rangeY: 0.65,
      );
      expect(aimNormal.laserX, lessThan(0.0)); // aims LEFT
      expect(aimNormal.laserY, greaterThan(0.0)); // aims UP

      // invertX flips only horizontal laserX
      final aimInvertedX = fusion.computeLaserOffset(
        hand: VrControllerHand.right,
        sensitivity: 1.0,
        rangeX: 0.8,
        rangeY: 0.65,
        invertX: true,
      );
      expect(aimInvertedX.laserX, greaterThan(0.0));
      expect(aimInvertedX.laserY, greaterThan(0.0));

      // 2. Upright vertical Switch grip (accel along -Z_vr = world UP):
      //    turning wrist LEFT gives gyroZ < 0 -> gravity-projected world yaw < 0 (LEFT)!
      final upright = VrDualHandImuFusion();
      for (var i = 0; i < 15; i++) {
        upright.ingestSample(
          hand: VrControllerHand.left,
          gyroX: 0.0,
          gyroY: 0.0,
          gyroZ: -1.2, // CCW around -Z_vr (world up) = LEFT
          accelX: 0.0,
          accelY: 0.0,
          accelZ: -9.81,
          hasAccel: true,
          dtSeconds: 0.02,
        );
      }
      expect(upright.snapshot().leftHand.yawRad, lessThan(-0.25));
    });

    test('Dual-IMU supports full 360° longitudinal barrel roll past ±90° to upside-down (±180°)', () {
      final fusion = VrDualHandImuFusion();

      // 1. Start face-up (buttons UP -> accel = (0, +9.81, 0) -> roll ~ 0°)
      fusion.ingestSample(
        hand: VrControllerHand.right,
        gyroX: 0.0,
        gyroY: 0.0,
        gyroZ: 0.0,
        accelX: 0.0,
        accelY: 9.81,
        accelZ: 0.0,
        hasAccel: true,
        dtSeconds: 0.02,
      );
      expect(fusion.snapshot().rightHand.rollDeg.abs(), lessThan(2.0));

      // 2. Barrel-roll clockwise past +90° to +135° (buttons tilted down-right)
      for (var i = 0; i < 40; i++) {
        fusion.ingestSample(
          hand: VrControllerHand.right,
          gyroX: 0.0,
          gyroY: 0.0,
          gyroZ: -2.0, // CW barrel roll
          accelX: -6.94,
          accelY: -6.94,
          accelZ: 0.0,
          hasAccel: true,
          dtSeconds: 0.02,
        );
      }
      expect(fusion.snapshot().rightHand.rollDeg, greaterThan(110.0));

      // 3. Complete flip to 180° upside-down (buttons facing floor -> accel = (0, -9.81, 0))
      for (var i = 0; i < 60; i++) {
        fusion.ingestSample(
          hand: VrControllerHand.right,
          gyroX: 0.0,
          gyroY: 0.0,
          gyroZ: 0.0,
          accelX: 0.0,
          accelY: -9.81,
          accelZ: 0.0,
          hasAccel: true,
          dtSeconds: 0.02,
        );
      }
      // Must stay upside-down (~±180°), NEVER snapped back to 0°!
      expect(fusion.snapshot().rightHand.rollDeg.abs(), greaterThan(165.0));
    });

    test('Releasing Right stick while Left stick is held never copies Left stick into Look (zero stuck spinning)', () {
      final arbiter = VrInputArbiter();
      addTearDown(arbiter.dispose);
      final driver = VrGamepadDriver();
      arbiter.attachDriver(driver);
      final spatial = VrSpatialInputState();
      arbiter.addListener(spatial.handleEvent);

      final mapper = VrMiniControllerMapper();
      mapper.handleNativeEvent(
        VrRawHardwareControllerEvent.tryParse({
          'type': 'device',
          'connected': true,
          'deviceId': 22,
          'deviceName': 'Joy-Con (R)',
          'vendorId': 0x057E,
          'productId': 0x2007,
          'isSplitPair': true,
          'leftHandConnected': true,
          'rightHandConnected': true,
          'hasLeftStick': true,
          'hasRightStick': true,
          'hasGyroscope': true,
        })!,
        driver: driver,
      );

      // 1. Move BOTH Left and Right sticks simultaneously.
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.motion(
          deviceId: 21,
          deviceName: 'Joy-Con (L)',
          hand: VrControllerHand.left,
          axisX: 0.90,
          axisY: 0.85,
          hasRightStick: false,
        ),
        driver: driver,
      );
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.motion(
          deviceId: 22,
          deviceName: 'Joy-Con (R)',
          hand: VrControllerHand.right,
          axisX: 0.90, // even if an older packet carried Left's axisX
          axisY: 0.85,
          rightX: -0.75,
          rightY: 0.30,
          hasRightStick: true,
        ),
        driver: driver,
      );
      expect(spatial.moveX, closeTo(0.90, 1e-4));
      expect(spatial.lookX, closeTo(-0.75, 1e-4));

      // 2. Release Right stick to (0, 0) while Left stick is STILL held!
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.motion(
          deviceId: 22,
          deviceName: 'Joy-Con (R)',
          hand: VrControllerHand.right,
          axisX: 0.90,
          axisY: 0.85,
          rightX: 0.0,
          rightY: 0.0,
          hasRightStick: true,
        ),
        driver: driver,
      );
      // Right look MUST stop immediately at 0.0 while Left keeps walking cleanly!
      expect(mapper.lookX, 0.0);
      expect(mapper.lookY, 0.0);
      expect(spatial.lookX, 0.0);
      expect(spatial.lookY, 0.0);
      expect(spatial.moveX, closeTo(0.90, 1e-4));
      expect(spatial.moveY, closeTo(0.85, 1e-4));

      // 3. Release Left stick to (0, 0) -> EVERYTHING is cleanly at zero!
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.motion(
          deviceId: 21,
          deviceName: 'Joy-Con (L)',
          hand: VrControllerHand.left,
          axisX: 0.0,
          axisY: 0.0,
          hasRightStick: false,
        ),
        driver: driver,
      );
      expect(mapper.stickX, 0.0);
      expect(mapper.stickY, 0.0);
      expect(mapper.lookX, 0.0);
      expect(mapper.lookY, 0.0);
      expect(spatial.moveX, 0.0);
      expect(spatial.moveY, 0.0);
      expect(spatial.lookX, 0.0);
      expect(spatial.lookY, 0.0);
    });

    test('Activating 3D laser via ZR always starts dead-center (0, 0) and tracks fresh wrist motion from center', () {
      var now = DateTime(2026, 12, 18, 15, 0, 0);
      final arbiter = VrInputArbiter();
      addTearDown(arbiter.dispose);
      final driver = VrGamepadDriver();
      arbiter.attachDriver(driver);

      final mapper = VrMiniControllerMapper(clock: () => now);
      mapper.handleNativeEvent(
        VrRawHardwareControllerEvent.tryParse({
          'type': 'device',
          'connected': true,
          'deviceId': 19,
          'deviceName': 'Joy-Con (R)',
          'vendorId': 0x057E,
          'productId': 0x2007,
          'isSplitPair': true,
          'leftHandConnected': true,
          'rightHandConnected': true,
          'hasGyroscope': true,
          'hasDualImu': true,
        })!,
        driver: driver,
      );

      // Wave right hand far off to the side & up BEFORE pressing ZR.
      for (var i = 0; i < 20; i++) {
        mapper.handleNativeEvent(
          const VrRawHardwareControllerEvent.gyro(
            deviceId: 20,
            deviceName: 'Joy-Con (R) IMU',
            vendorId: 0x057E,
            productId: 0x2007,
            hand: VrControllerHand.right,
            gyroX: 1.5,
            gyroY: -2.0,
            gyroZ: 0.0,
            accelX: 0.0,
            accelY: 9.81,
            accelZ: 0.0,
            hasAccel: true,
            dtSeconds: 0.03,
          ),
          driver: driver,
        );
      }

      // Press ZR -> 3D laser MUST start dead-center (0.0, 0.0)!
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 19,
          hand: VrControllerHand.right,
          vendorId: 0x057E,
          productId: 0x2007,
          keyCode: 105,
          pressed: true,
        ),
        driver: driver,
      );
      expect(mapper.isPointerActive, isTrue);
      expect(mapper.laserX, 0.0);
      expect(mapper.laserY, 0.0);

      // Move right wrist right (-gyroY) while holding ZR -> moves smoothly right from center.
      for (var i = 0; i < 8; i++) {
        mapper.handleNativeEvent(
          const VrRawHardwareControllerEvent.gyro(
            deviceId: 20,
            deviceName: 'Joy-Con (R) IMU',
            vendorId: 0x057E,
            productId: 0x2007,
            hand: VrControllerHand.right,
            gyroX: 0.0,
            gyroY: -1.5,
            gyroZ: 0.0,
            accelX: 0.0,
            accelY: 9.81,
            accelZ: 0.0,
            hasAccel: true,
            dtSeconds: 0.03,
          ),
          driver: driver,
        );
      }
      expect(mapper.laserX, greaterThan(0.15));

      // Release ZR after 500 ms, wave hand again, press ZR again -> starts dead-center (0, 0) again!
      now = now.add(const Duration(milliseconds: 500));
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 19,
          hand: VrControllerHand.right,
          vendorId: 0x057E,
          productId: 0x2007,
          keyCode: 105,
          pressed: false,
        ),
        driver: driver,
      );
      expect(mapper.isPointerActive, isFalse);
      expect(mapper.laserX, 0.0);
      expect(mapper.laserY, 0.0);

      now = now.add(const Duration(milliseconds: 500));
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 19,
          hand: VrControllerHand.right,
          vendorId: 0x057E,
          productId: 0x2007,
          keyCode: 105,
          pressed: true,
        ),
        driver: driver,
      );
      expect(mapper.isPointerActive, isTrue);
      expect(mapper.laserX, 0.0);
      expect(mapper.laserY, 0.0);
    });

    test('VrHardwareControllerChannel routes KS31-04 ZL/O to Itzli voice, + to quickMenu, and - to settings', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final channel = VrHardwareControllerChannel.instance;
      final actions = <VrHardwareMenuAction>[];
      final rawKeys = <int?>[];
      final menuSub = channel.menuActions.listen(actions.add);
      final rawSub = channel.events.listen((e) {
        if (e.kind == VrRawHardwareEventKind.key) rawKeys.add(e.keyCode);
      });
      addTearDown(() async {
        await menuSub.cancel();
        await rawSub.cancel();
      });

      // Left ZL (104) down + repeat + up -> single voiceStart + single voiceStop,
      // and key event still flows to mapper for telemetry/L2 compatibility.
      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 41,
          hand: VrControllerHand.left,
          vendorId: 0x057E,
          productId: 0x2006,
          keyCode: 104,
          pressed: true,
        ),
      );
      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 41,
          hand: VrControllerHand.left,
          vendorId: 0x057E,
          productId: 0x2006,
          keyCode: 104,
          pressed: true,
          repeatCount: 1,
        ),
      );
      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 41,
          hand: VrControllerHand.left,
          vendorId: 0x057E,
          productId: 0x2006,
          keyCode: 104,
          pressed: false,
        ),
      );

      // Left Capture O (110) secondary mic trigger
      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 41,
          hand: VrControllerHand.left,
          vendorId: 0x057E,
          productId: 0x2006,
          keyCode: 110,
          pressed: true,
        ),
      );
      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 41,
          hand: VrControllerHand.left,
          vendorId: 0x057E,
          productId: 0x2006,
          keyCode: 110,
          pressed: false,
        ),
      );

      // Right + (108) -> quickMenu; Left - (109) -> settings
      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 42,
          hand: VrControllerHand.right,
          vendorId: 0x057E,
          productId: 0x2007,
          keyCode: 108,
          pressed: true,
        ),
      );
      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 42,
          hand: VrControllerHand.right,
          vendorId: 0x057E,
          productId: 0x2007,
          keyCode: 108,
          pressed: false,
        ),
      );
      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 41,
          hand: VrControllerHand.left,
          vendorId: 0x057E,
          productId: 0x2006,
          keyCode: 109,
          pressed: true,
        ),
      );
      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 41,
          hand: VrControllerHand.left,
          vendorId: 0x057E,
          productId: 0x2006,
          keyCode: 109,
          pressed: false,
        ),
      );

      await Future<void>.delayed(Duration.zero);
      expect(actions, <VrHardwareMenuAction>[
        VrHardwareMenuAction.voiceStart,
        VrHardwareMenuAction.voiceStop,
        VrHardwareMenuAction.voiceStart,
        VrHardwareMenuAction.voiceStop,
        VrHardwareMenuAction.quickMenu,
        VrHardwareMenuAction.settings,
      ]);
      // ZL (when not in 2-hand action game), O, +, and - are consumed cleanly with zero gameplay leak!
      expect(rawKeys, isNot(contains(104)));
      expect(rawKeys, isNot(contains(110)));
      expect(rawKeys, isNot(contains(108)));
      expect(rawKeys, isNot(contains(109)));

      // Hybrid Meta Quest mode: in 2-hand action games, ZL passes through to the game
      // while Capture O stays dedicated to Itzli IA!
      actions.clear();
      rawKeys.clear();
      channel.setTwoHandActionGameMode(true);
      addTearDown(() => channel.setTwoHandActionGameMode(false));

      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 41,
          hand: VrControllerHand.left,
          vendorId: 0x057E,
          productId: 0x2006,
          keyCode: 104,
          pressed: true,
        ),
      );
      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 41,
          hand: VrControllerHand.left,
          vendorId: 0x057E,
          productId: 0x2006,
          keyCode: 110,
          pressed: true,
        ),
      );
      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 41,
          hand: VrControllerHand.left,
          vendorId: 0x057E,
          productId: 0x2006,
          keyCode: 110,
          pressed: false,
        ),
      );

      await Future<void>.delayed(Duration.zero);
      expect(rawKeys, contains(104));
      expect(rawKeys, isNot(contains(110)));
      expect(actions, <VrHardwareMenuAction>[
        VrHardwareMenuAction.voiceStart,
        VrHardwareMenuAction.voiceStop,
      ]);
    });

    test('VrKs31GestureDetector detects wristWatchPeek, raiseGuard, shake, swing, and twoHandScale', () {
      var now = DateTime(2026, 12, 18, 12, 0, 0);
      final detector = VrKs31GestureDetector(clock: () => now);
      addTearDown(detector.dispose);

      // 1) Wrist-watch peek: twist Left controller ~135° roll and hold >= 180 ms
      final peekSpatial = VrDualHandSpatialState(
        leftHand: VrHandPose6Dof(
          hand: VrControllerHand.left,
          imuActive: true,
          rollRad: 2.35, // ~135 deg
          pitchRad: 0.15,
        ),
        rightHand: VrHandPose6Dof(hand: VrControllerHand.right, imuActive: true),
      );
      expect(
        detector.ingestSample(
          hand: VrControllerHand.left,
          gyroX: 0,
          gyroY: 0,
          gyroZ: 0,
          spatial: peekSpatial,
        ),
        isEmpty,
      );
      now = now.add(const Duration(milliseconds: 220));
      final peekEvents = detector.ingestSample(
        hand: VrControllerHand.left,
        gyroX: 0,
        gyroY: 0,
        gyroZ: 0,
        spatial: peekSpatial,
      );
      expect(
        peekEvents.any((e) => e.type == VrKs31GestureType.wristWatchPeek && e.active),
        isTrue,
      );
      expect(detector.isWristWatchPeekActive, isTrue);

      // 2) Sword swing on Right hand (> 5.8 rad/s)
      now = now.add(const Duration(milliseconds: 400));
      final swingEvents = detector.ingestSample(
        hand: VrControllerHand.right,
        gyroX: 1.5,
        gyroY: 7.2,
        gyroZ: 0.5,
        spatial: peekSpatial,
      );
      expect(
        swingEvents.any((e) => e.type == VrKs31GestureType.swing && e.hand == VrControllerHand.right),
        isTrue,
      );

      // 3) Shake on Right hand (opposing spike within 360 ms)
      now = now.add(const Duration(milliseconds: 120));
      final shakeEvents = detector.ingestSample(
        hand: VrControllerHand.right,
        gyroX: 0.2,
        gyroY: -8.0,
        gyroZ: 0.0,
        spatial: peekSpatial,
      );
      expect(
        shakeEvents.any((e) => e.type == VrKs31GestureType.shake && e.hand == VrControllerHand.right),
        isTrue,
      );

      // 4) Two-hand spread scale ratio
      final baseSpatial = VrDualHandSpatialState(
        leftHand: VrHandPose6Dof(hand: VrControllerHand.left, imuActive: true),
        rightHand: VrHandPose6Dof(hand: VrControllerHand.right, imuActive: true),
        interControllerDistanceMeters: 0.30,
      );
      detector.ingestSample(
        hand: VrControllerHand.right,
        gyroX: 0,
        gyroY: 0,
        gyroZ: 0,
        spatial: baseSpatial,
        twoHandScaleArmed: true,
      );
      final wideSpatial = VrDualHandSpatialState(
        leftHand: VrHandPose6Dof(hand: VrControllerHand.left, imuActive: true),
        rightHand: VrHandPose6Dof(hand: VrControllerHand.right, imuActive: true),
        interControllerDistanceMeters: 0.45,
      );
      final scaleEvents = detector.ingestSample(
        hand: VrControllerHand.right,
        gyroX: 0,
        gyroY: 0,
        gyroZ: 0,
        spatial: wideSpatial,
        twoHandScaleArmed: true,
      );
      expect(
        scaleEvents.any((e) => e.type == VrKs31GestureType.twoHandScale && e.scaleRatio > 1.4),
        isTrue,
      );
    });

    test('Joy-Con / KS31 L + R chord emits musicToggle once without disrupting single presses', () {
      final channel = VrHardwareControllerChannel.instance;
      final actions = <VrHardwareMenuAction>[];
      final sub = channel.menuActions.listen(actions.add);
      addTearDown(sub.cancel);

      // Reset channel chord state cleanly.
      channel.debugEmitEvent(const VrRawHardwareControllerEvent.reset());

      // Single L press + release -> no musicToggle.
      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 101,
          vendorId: 0x057E,
          productId: 0x2006,
          hand: VrControllerHand.left,
          keyCode: 102,
          pressed: true,
        ),
      );
      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 101,
          vendorId: 0x057E,
          productId: 0x2006,
          hand: VrControllerHand.left,
          keyCode: 102,
          pressed: false,
        ),
      );
      expect(actions, isEmpty);

      // Hold Left L (102) + press Right R (103) -> emits musicToggle once!
      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 101,
          vendorId: 0x057E,
          productId: 0x2006,
          hand: VrControllerHand.left,
          keyCode: 102,
          pressed: true,
        ),
      );
      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 102,
          vendorId: 0x057E,
          productId: 0x2007,
          hand: VrControllerHand.right,
          keyCode: 103,
          pressed: true,
        ),
      );
      expect(actions, [VrHardwareMenuAction.musicToggle]);

      // Repeat key-down while held must not re-fire.
      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 102,
          vendorId: 0x057E,
          productId: 0x2007,
          hand: VrControllerHand.right,
          keyCode: 103,
          pressed: true,
          repeatCount: 1,
        ),
      );
      expect(actions, [VrHardwareMenuAction.musicToggle]);

      // Release both -> re-arms for next chord.
      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 101,
          vendorId: 0x057E,
          productId: 0x2006,
          hand: VrControllerHand.left,
          keyCode: 102,
          pressed: false,
        ),
      );
      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 102,
          vendorId: 0x057E,
          productId: 0x2007,
          hand: VrControllerHand.right,
          keyCode: 103,
          pressed: false,
        ),
      );
      // Reverse order: Right R first, then Left L -> fires again!
      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 102,
          vendorId: 0x057E,
          productId: 0x2007,
          hand: VrControllerHand.right,
          keyCode: 103,
          pressed: true,
        ),
      );
      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 101,
          vendorId: 0x057E,
          productId: 0x2006,
          hand: VrControllerHand.left,
          keyCode: 102,
          pressed: true,
        ),
      );
      expect(actions, [
        VrHardwareMenuAction.musicToggle,
        VrHardwareMenuAction.musicToggle,
      ]);
      channel.debugEmitEvent(const VrRawHardwareControllerEvent.reset());
    });
  });
}
