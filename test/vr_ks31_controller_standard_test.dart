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

    test('Hold R activates 3DoF laser at 0 ms, release hides it, double-tap R latches ON/OFF, ZR fires', () {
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

      // Moving right IMU without holding R updates 6-axis pose but keeps laser OFF.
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
          accelY: 0.0,
          accelZ: 9.81,
          hasAccel: true,
          dtSeconds: 0.05,
        ),
        driver: driver,
      );
      expect(mapper.dualHandState.rightHand.imuActive, isTrue);
      expect(mapper.isPointerActive, isFalse);
      expect(spatial.pointerActive, isFalse);

      // Press & hold R (keyCode 103 on Right) -> laser turns ON immediately.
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
      expect(mapper.isLaserHeld, isTrue);
      expect(mapper.isPointerActive, isTrue);
      expect(spatial.pointerActive, isTrue);

      // Pull ZR (keyCode 105 on Right) -> fires primary laser trigger (R2).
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
      expect(triggers.last, (VrGamepadButton.r2, true));

      // Release R after >320 ms -> laser turns OFF immediately!
      now = now.add(const Duration(milliseconds: 500));
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 19,
          hand: VrControllerHand.right,
          vendorId: 0x057E,
          productId: 0x2007,
          keyCode: 103,
          pressed: false,
        ),
        driver: driver,
      );
      expect(mapper.isLaserHeld, isFalse);
      expect(mapper.isLaserLatched, isFalse);
      expect(mapper.isPointerActive, isFalse);
      expect(spatial.pointerActive, isFalse);

      // Quick double-tap R within 200 ms -> latches laser ON even after releasing R!
      now = now.add(const Duration(milliseconds: 400));
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 19,
          hand: VrControllerHand.right,
          keyCode: 103,
          pressed: true,
        ),
        driver: driver,
      );
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 19,
          hand: VrControllerHand.right,
          keyCode: 103,
          pressed: false,
        ),
        driver: driver,
      );
      now = now.add(const Duration(milliseconds: 180));
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 19,
          hand: VrControllerHand.right,
          keyCode: 103,
          pressed: true,
        ),
        driver: driver,
      );
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 19,
          hand: VrControllerHand.right,
          keyCode: 103,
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

      // Left L (102) -> nav_back; Right SL (102) -> grip_right (same keycode, different hand!)
      press(VrControllerHand.left, 102);
      expect(mapper.lastKs31Button, VrKs31Button.l);
      expect(semanticActions.last, ('nav_back', true));

      press(VrControllerHand.right, 102);
      expect(mapper.lastKs31Button, VrKs31Button.slRight);
      expect(mapper.isRightGripHeld, isTrue);
      expect(semanticActions.last, ('grip_right', true));

      // Left SL (103) -> passthrough toggle; Left SR (105) -> nav_forward
      press(VrControllerHand.left, 103);
      expect(mapper.lastKs31Button, VrKs31Button.slLeft);
      expect(mapper.isPassthroughToggled, isTrue);
      expect(semanticActions.last, ('passthrough', true));

      press(VrControllerHand.left, 105);
      expect(mapper.lastKs31Button, VrKs31Button.srLeft);
      expect(semanticActions.last, ('nav_forward', true));

      // Right SR (104) -> nav_forward; Left ZL (104) -> grip_left
      press(VrControllerHand.right, 104);
      expect(mapper.lastKs31Button, VrKs31Button.srRight);
      expect(semanticActions.last, ('nav_forward', true));

      press(VrControllerHand.left, 104);
      expect(mapper.lastKs31Button, VrKs31Button.zl);
      expect(mapper.isLeftGripHeld, isTrue);
      expect(semanticActions.last, ('grip_left', true));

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
      for (var i = 0; i < 20; i++) {
        fusion.ingestSample(
          hand: VrControllerHand.left,
          gyroX: 0.0,
          gyroY: 1.5, // CCW -> outward left
          gyroZ: 0.0,
          accelX: 0.0,
          accelY: 0.0,
          accelZ: 9.81,
          hasAccel: true,
          dtSeconds: 0.02,
        );
        fusion.ingestSample(
          hand: VrControllerHand.right,
          gyroX: 0.0,
          gyroY: -1.5, // CW -> outward right
          gyroZ: 0.0,
          accelX: 0.0,
          accelY: 0.0,
          accelZ: 9.81,
          hasAccel: true,
          dtSeconds: 0.02,
        );
      }
      final spreadDist = fusion.interControllerDistanceMeters;
      expect(fusion.hasDualImu, isTrue);
      expect(fusion.distanceSource, VrControllerDistanceSource.biomechanical);
      expect(spreadDist, greaterThan(0.42));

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
        accelY: 0.0,
        accelZ: 9.81,
        hasAccel: true,
        dtSeconds: 0.02,
      );
      expect(fusion.distanceSource, VrControllerDistanceSource.biomechanical);
    });
  });
}
